import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../state/ports_controller.dart';
import 'ambient.dart';
import 'format.dart';
import 'glass.dart';
import 'glitch.dart';
import 'tech_icon.dart';
import 'theme.dart';

const _gap = 12.0;

/// The ports as a deck of glass cards, as many abreast as fit, scrolling
/// beneath [header]. A card's details open in a drawer under its row.
class PortDeck extends StatefulWidget {
  const PortDeck({
    super.key,
    required this.controller,
    required this.header,
    required this.expanded,
    required this.onToggle,
    required this.onKill,
    required this.onOpenFolder,
    required this.onOpenBrowser,
    required this.onFavorite,
    required this.placeholder,
    this.footerClearance = 0,
  });

  final PortsController controller;

  /// Stays at the top while the cards slide under it.
  final Widget header;

  /// Ids of the cards whose details are open.
  final Set<String> expanded;
  final ValueChanged<PortEntry> onToggle;
  final ValueChanged<PortEntry> onKill;
  final ValueChanged<PortEntry> onOpenFolder;

  /// Opens the card's port in the default browser.
  final ValueChanged<PortEntry> onOpenBrowser;

  /// Adds the card's port to the favourites, or takes it out.
  final ValueChanged<PortEntry> onFavorite;

  /// Shown instead of the cards when there are none.
  final Widget placeholder;

  /// Room to leave under the last row for whatever floats over the deck.
  final double footerClearance;

  /// The space between the deck and the edge of the window.
  static const margin = 14.0;

  @override
  State<PortDeck> createState() => _PortDeckState();
}

/// How a card that has just appeared should make its entrance.
class _Arrival {
  const _Arrival({
    required this.at,
    required this.order,
    required this.announced,
  });

  /// When it appeared, on the deck's stopwatch.
  final Duration at;

  /// Its place in the cascade when many arrive together.
  final int order;

  /// True for a port that opened while the list was already up, which is
  /// worth drawing the eye to.
  final bool announced;

  /// A card first built later than this (scrolled to, say) just appears.
  static const window = Duration(milliseconds: 900);
}

/// A card whose port has closed, kept on the deck where it was just long
/// enough to glitch out.
class _Ghost {
  const _Ghost(this.entry, this.index, this.departure);

  final PortEntry entry;

  /// Its place in the deck when it went.
  final int index;
  final _Departure departure;
}

class _Departure {
  const _Departure(this.at, this._clock);

  /// When the port closed, on the deck's stopwatch.
  final Duration at;
  final Stopwatch _clock;

  static const length = Duration(milliseconds: 560);

  /// How far through its exit the card is, from 0 to 1. A card built partway
  /// (moved to another row, say) picks up from here rather than starting over.
  double get progress =>
      ((_clock.elapsed - at).inMicroseconds / length.inMicroseconds).clamp(
        0.0,
        1.0,
      );
}

class _PortDeckState extends State<PortDeck> {
  static const _minCardWidth = 340.0;
  static const _maxColumns = 4;

  /// More new ports than this at once is the list filling up (the first scan,
  /// UDP switched on) rather than news.
  static const _crowd = 6;

  final _stopwatch = Stopwatch()..start();
  Set<String> _known = const {};
  bool _loaded = false;
  Map<String, _Arrival> _arrivals = {};
  bool _allowsMotion = true;

  /// The cards as last shown, which is where a closed port's card lingers.
  List<PortEntry> _shown = const [];
  final _ghosts = <String, _Ghost>{};
  final _burials = <Timer>[];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
    _track();
  }

  @override
  void didUpdateWidget(PortDeck old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onChange);
      widget.controller.addListener(_onChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    for (final burial in _burials) {
      burial.cancel();
    }
    super.dispose();
  }

  void _onChange() {
    if (_track()) setState(() {});
  }

  /// Notes which ports are new since the last scan, and which have closed.
  /// True when a card has started to leave.
  bool _track() {
    final controller = widget.controller;
    if (controller.isLoading) return false;
    final ids = {for (final entry in controller.entries) entry.id};
    final fresh = ids.difference(_known);
    final gone = _known.difference(ids);
    final announced = _loaded && fresh.length <= _crowd;
    final departs =
        _loaded && _allowsMotion && gone.isNotEmpty && gone.length <= _crowd;
    _known = ids;
    _loaded = true;

    // A port that came straight back is simply there again.
    _ghosts.removeWhere((id, _) => ids.contains(id));
    if (departs) {
      final departure = _Departure(_stopwatch.elapsed, _stopwatch);
      for (final (index, entry) in _shown.indexed) {
        if (gone.contains(entry.id)) {
          _ghosts[entry.id] = _Ghost(entry, index, departure);
        }
      }
      _bury(departure);
    }
    _shown = controller.visible;
    if (fresh.isEmpty) return departs;

    var order = 0;
    _arrivals = {
      for (final entry in controller.visible)
        if (fresh.contains(entry.id))
          entry.id: _Arrival(
            at: _stopwatch.elapsed,
            order: announced ? 0 : order++,
            announced: announced,
          ),
    };
    return departs;
  }

  /// Takes the cards that left together off the deck once they are gone.
  void _bury(_Departure departure) {
    _burials.add(
      Timer(_Departure.length + const Duration(milliseconds: 40), () {
        if (!mounted) return;
        setState(
          () => _ghosts.removeWhere((_, ghost) => ghost.departure == departure),
        );
      }),
    );
  }

  /// The cards to lay out: the live ones, and the closed ones still leaving
  /// put back where they were.
  List<PortEntry> _withGhosts(List<PortEntry> visible) {
    if (_ghosts.isEmpty) return visible;
    final cards = [...visible];
    final ghosts = _ghosts.values.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final ghost in ghosts) {
      cards.insert(math.min(ghost.index, cards.length), ghost.entry);
    }
    return cards;
  }

  /// Hands a card its entrance, once: a card rebuilt elsewhere in the deck
  /// (a re-sort moves most of them) does not make it again.
  _Arrival? _takeArrival(PortEntry entry) {
    final arrival = _arrivals.remove(entry.id);
    final isRecent =
        arrival != null && _stopwatch.elapsed - arrival.at < _Arrival.window;
    return _allowsMotion && isRecent ? arrival : null;
  }

  @override
  Widget build(BuildContext context) {
    _allowsMotion = Ambient.allowsMotion(context);
    if (!_allowsMotion) _ghosts.clear();
    final entries = _withGhosts(widget.controller.visible);
    final now = DateTime.now();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * PortDeck.margin;
        final columns = ((width + _gap) / (_minCardWidth + _gap))
            .floor()
            .clamp(1, _maxColumns);
        return CustomScrollView(
          slivers: [
            PinnedHeaderSliver(child: widget.header),
            if (entries.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: widget.placeholder,
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  PortDeck.margin,
                  _gap,
                  PortDeck.margin,
                  widget.footerClearance,
                ),
                sliver: SliverList.builder(
                  itemCount: (entries.length / columns).ceil(),
                  itemBuilder: (context, row) {
                    final first = row * columns;
                    final last = math.min(first + columns, entries.length);
                    return _DeckRow(
                      deck: widget,
                      entries: entries.sublist(first, last),
                      columns: columns,
                      now: now,
                      takeArrival: _takeArrival,
                      departureOf: (entry) => _ghosts[entry.id]?.departure,
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One row of cards, and under it the drawers of whichever of them are open.
class _DeckRow extends StatelessWidget {
  const _DeckRow({
    required this.deck,
    required this.entries,
    required this.columns,
    required this.now,
    required this.takeArrival,
    required this.departureOf,
  });

  final PortDeck deck;
  final List<PortEntry> entries;
  final int columns;
  final DateTime now;
  final _Arrival? Function(PortEntry entry) takeArrival;

  /// Null for a card whose port is open.
  final _Departure? Function(PortEntry entry) departureOf;

  @override
  Widget build(BuildContext context) {
    final controller = deck.controller;
    return Padding(
      padding: const EdgeInsets.only(bottom: _gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var slot = 0; slot < columns; slot++) ...[
                if (slot > 0) const SizedBox(width: _gap),
                Expanded(
                  child: slot >= entries.length
                      ? const SizedBox.shrink()
                      : _PortCard(
                          key: ValueKey(entries[slot].id),
                          departure: departureOf(entries[slot]),
                          entry: entries[slot],
                          os: controller.os,
                          now: now,
                          showProtocol: controller.includeUdp,
                          isExpanded: deck.expanded.contains(entries[slot].id),
                          isFavorite: controller.isFavorite(entries[slot].port),
                          killBlockedReason: controller.killBlockedReason(
                            entries[slot],
                          ),
                          takeArrival: () => takeArrival(entries[slot]),
                          onToggle: () => deck.onToggle(entries[slot]),
                          onKill: () => deck.onKill(entries[slot]),
                          onOpenFolder: () => deck.onOpenFolder(entries[slot]),
                          onOpenBrowser: () =>
                              deck.onOpenBrowser(entries[slot]),
                          onFavorite: () => deck.onFavorite(entries[slot]),
                        ),
                ),
              ],
            ],
          ),
          for (final (slot, entry) in entries.indexed)
            _Drawer(
              key: ValueKey('details:${entry.id}'),
              entry: entry,
              os: controller.os,
              isOpen:
                  deck.expanded.contains(entry.id) &&
                  departureOf(entry) == null,
              // Where along the row its card sits, as a fraction.
              anchor: (slot + 0.5) / columns,
              onClose: () => deck.onToggle(entry),
            ),
        ],
      ),
    );
  }
}

class _PortCard extends StatefulWidget {
  const _PortCard({
    super.key,
    required this.entry,
    required this.os,
    required this.now,
    required this.showProtocol,
    required this.isExpanded,
    required this.isFavorite,
    required this.killBlockedReason,
    required this.takeArrival,
    this.departure,
    required this.onToggle,
    required this.onKill,
    required this.onOpenFolder,
    required this.onOpenBrowser,
    required this.onFavorite,
  });

  final PortEntry entry;
  final HostOs os;
  final DateTime now;
  final bool showProtocol;
  final bool isExpanded;
  final bool isFavorite;
  final String? killBlockedReason;

  /// Asked once, as the card is created: how to make an entrance, or null to
  /// simply be there.
  final _Arrival? Function() takeArrival;

  /// Set once the card's port has closed and the card is on its way out.
  final _Departure? departure;
  final VoidCallback onToggle;
  final VoidCallback onKill;
  final VoidCallback onOpenFolder;
  final VoidCallback onOpenBrowser;
  final VoidCallback onFavorite;

  @override
  State<_PortCard> createState() => _PortCardState();
}

class _PortCardState extends State<_PortCard> with TickerProviderStateMixin {
  static const _forming = Duration(milliseconds: 460);

  /// The cascade: each card starts this long after the one before, up to a
  /// point, so the last of a long list is not kept waiting.
  static const _stagger = Duration(milliseconds: 38);
  static const _longestWait = 12;

  /// How long a newly opened port keeps glowing.
  static const _flaring = Duration(milliseconds: 2800);

  /// How long a newly opened port's card takes to glitch in.
  static const _tuningIn = Duration(milliseconds: 620);

  /// How much of the card's corner is sliced off.
  static const _cut = 14.0;

  late final AnimationController _entrance;

  /// From 0 to 1 as the card takes shape.
  late final Animation<double> _form;

  /// From 0 to 1 as a newly opened port's card glitches in.
  Animation<double> _signal = kAlwaysCompleteAnimation;

  /// From 0 to 1 as a closed port's card glitches out.
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: _Departure.length,
  );

  /// The light a newly opened port gives off: up fast, then slowly away.
  late final Animation<double> _flare;

  /// How brightly the card is lit by being hovered or open.
  late final AnimationController _lit;

  final _pointer = ValueNotifier<Offset?>(null);
  bool _hovered = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    final arrival = widget.takeArrival();
    if (arrival == null) {
      _entrance = AnimationController(vsync: this, value: 1);
      _form = kAlwaysCompleteAnimation;
      _flare = kAlwaysDismissedAnimation;
    } else if (arrival.announced) {
      _entrance = AnimationController(vsync: this, duration: _flaring);
      // It glitches in rather than rising: there from the start, in pieces.
      _form = kAlwaysCompleteAnimation;
      _signal = _entrance.drive(
        CurveTween(
          curve: Interval(
            0,
            _tuningIn.inMicroseconds / _flaring.inMicroseconds,
          ),
        ),
      );
      _flare = _entrance.drive(
        TweenSequence([
          TweenSequenceItem(
            tween: Tween(begin: 0.0, end: 1.0),
            weight: 12,
          ),
          TweenSequenceItem(
            tween: Tween(
              begin: 1.0,
              end: 0.0,
            ).chain(CurveTween(curve: Curves.easeInOutSine)),
            weight: 88,
          ),
        ]),
      );
    } else {
      final wait = _stagger * math.min(arrival.order, _longestWait);
      _entrance = AnimationController(vsync: this, duration: wait + _forming);
      _form = _entrance.drive(_formingWithin(wait + _forming, after: wait));
      _flare = kAlwaysDismissedAnimation;
    }
    if (arrival != null) _entrance.forward();
    _lit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: _brightness,
    );
    _leave();
  }

  void _leave() {
    if (widget.departure case final departure? when !_exit.isAnimating) {
      _exit.forward(from: departure.progress);
    }
  }

  /// The card's forming, as a stretch of a longer animation.
  static CurveTween _formingWithin(
    Duration whole, {
    Duration after = Duration.zero,
  }) => CurveTween(
    curve: Interval(
      after.inMicroseconds / whole.inMicroseconds,
      (after + _forming).inMicroseconds / whole.inMicroseconds,
      curve: Curves.easeOutCubic,
    ),
  );

  /// How many frames of the flicker [animation] has been through.
  /// A card that simply appeared has no length to its entrance, and no
  /// flicker to count.
  static int _ticks(AnimationController animation) =>
      (animation.value * (animation.duration?.inMicroseconds ?? 0)) ~/
      Glitch.frame.inMicroseconds;

  double get _brightness => widget.isExpanded
      ? 1
      : _hovered
      ? 0.7
      : 0;

  @override
  void didUpdateWidget(_PortCard old) {
    super.didUpdateWidget(old);
    if (old.isExpanded != widget.isExpanded) _lit.animateTo(_brightness);
    if (old.departure == null) _leave();
  }

  void _setHovered(bool hovered) {
    _hovered = hovered;
    if (!hovered) _pointer.value = null;
    _lit.animateTo(_brightness);
  }

  @override
  void dispose() {
    _entrance.dispose();
    _exit.dispose();
    _lit.dispose();
    _pointer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Neon.of(widget.entry.category);
    final leaving = widget.departure != null;
    return MouseRegion(
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      onHover: (event) => _pointer.value = event.localPosition,
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedBuilder(
          animation: Listenable.merge([_entrance, _lit, _exit]),
          builder: (context, content) {
            final form = _form.value;
            final lit = _lit.value;
            final gone = _exit.value;
            return Transform.translate(
              // Rises into place, and lifts a little towards the pointer.
              offset: Offset(0, 18 * (1 - form) - 2 * lit),
              child: Transform.scale(
                scale: 0.96 + 0.04 * form,
                child: Glitch(
                  // Out: torn apart, then squeezed into a line and gone.
                  progress: gone > 0
                      ? 1 - 0.7 * math.min(gone / 0.6, 1)
                      : _signal.value,
                  collapse: Curves.easeInCubic.transform(
                    ((gone - 0.55) / 0.45).clamp(0.0, 1.0),
                  ),
                  tick: gone > 0 ? _ticks(_exit) : _ticks(_entrance),
                  seed: widget.entry.id.hashCode,
                  shape: const GlassBorder(cut: _cut),
                  accent: accent,
                  child: Glass(
                    overBackdrop: true,
                    accent: accent,
                    cut: _cut,
                    strength: form,
                    emphasis: math.max(lit, _flare.value),
                    pointer: _pointer,
                    child: content!,
                  ),
                ),
              ),
            );
          },
          child: FadeTransition(
            opacity: _form,
            child: IgnorePointer(
              ignoring: leaving,
              child: InkWell(
                onTap: widget.onToggle,
                onHighlightChanged: (pressed) =>
                    setState(() => _pressed = pressed),
                // Nothing else keeps the splash inside the card's outline.
                customBorder: const GlassBorder(cut: _cut),
                splashColor: accent.withValues(alpha: 0.14),
                highlightColor: Colors.transparent,
                hoverColor: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: _CardFace(card: widget, accent: accent),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What is written on a card: the port and what opened it, then the project
/// and the folder it runs in.
class _CardFace extends StatelessWidget {
  const _CardFace({required this.card, required this.accent});

  final _PortCard card;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = scheme.onSurfaceVariant;
    final body = TextStyle(fontSize: 13, height: 1.25, color: scheme.onSurface);
    final faint = TextStyle(fontSize: 11.5, height: 1.25, color: dim);
    final readout = faint.merge(mono);

    final entry = card.entry;
    final process = entry.process;
    final project = entry.project;
    final folder = entry.folder;
    final blocked = card.killBlockedReason;

    // Leaf first: the end of a path is what tells two projects apart, and an
    // ellipsis would otherwise eat it.
    final leaf = folder == null ? '' : pathContextOf(folder).basename(folder);
    final parent = folder == null ? '' : pathContextOf(folder).dirname(folder);
    final isSplit = leaf.isNotEmpty && parent != folder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TechIcon(tech: entry.tech, category: entry.category, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${entry.port}',
                        style: mono.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                          color: accent,
                          shadows: neonGlow(accent),
                        ),
                      ),
                      if (card.showProtocol) ...[
                        const SizedBox(width: 8),
                        _Tag(entry.protocol.label, color: accent),
                      ],
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Clipped(
                          entry.addresses.join(', '),
                          style: readout,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  _Pair(
                    widest: 170,
                    name: _Clipped(
                      entry.tech.name,
                      style: body.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    note: _Clipped(_techSubtitle(entry), style: faint),
                  ),
                ],
              ),
            ),
            _CardAction(
              tooltip: card.isFavorite
                  ? 'Stop watching port ${entry.port}'
                  : 'Watch port ${entry.port}',
              icon: card.isFavorite
                  ? Icons.star_rounded
                  : Icons.star_outline_rounded,
              color: card.isFavorite ? Neon.yellow : dim,
              onPressed: card.onFavorite,
            ),
            _CardAction(
              tooltip: switch (entry.browserUrl) {
                final url? => 'Open $url',
                null => 'Browsers do not speak UDP',
              },
              icon: Icons.open_in_browser_rounded,
              color: Neon.green,
              onPressed: entry.browserUrl == null ? null : card.onOpenBrowser,
            ),
            _CardAction(
              tooltip: folder == null ? 'No folder known' : 'Open folder',
              icon: Icons.folder_open_rounded,
              color: Neon.cyan,
              onPressed: folder == null ? null : card.onOpenFolder,
            ),
            _CardAction(
              tooltip:
                  blocked ??
                  (process.container == null
                      ? 'Kill process'
                      : 'Stop container'),
              icon: Icons.stop_circle_outlined,
              color: scheme.error,
              onPressed: blocked == null ? card.onKill : null,
            ),
          ],
        ),
        const SizedBox(height: 9),
        _Line(
          icon: Icons.inventory_2_outlined,
          primary: project?.name,
          primaryStyle: body.copyWith(fontWeight: FontWeight.w600),
          secondary: project == null
              ? null
              : project.isDeclared
              ? project.marker
              : 'folder name',
          secondaryStyle: faint,
          missingStyle: body.copyWith(color: dim),
          trailing: Tooltip(
            message: process.isInWsl
                ? 'Process id inside WSL (${process.distro})'
                : 'Process id',
            // Zero: a container whose process we cannot see.
            child: Text(
              process.pid == 0 ? '—' : 'PID ${process.pid}',
              style: readout,
            ),
          ),
        ),
        const SizedBox(height: 4),
        _Line(
          icon: Icons.folder_outlined,
          primary: folder == null
              ? null
              : isSplit
              ? leaf
              : folder,
          primaryStyle: isSplit ? body : body.merge(mono),
          secondary: isSplit ? parent : null,
          secondaryStyle: readout,
          missingStyle: body.copyWith(color: dim),
          tooltip: folder == null
              ? (!process.restricted
                    ? 'Unknown'
                    : card.os == HostOs.windows
                    ? 'Windows hides this from non-administrators'
                    : '${card.os.label} only shows this to root')
              : entry.folderIsExeDirectory
              ? '$folder\n(where the executable lives)'
              : folder,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (entry.openedAt case final openedAt?)
                Tooltip(
                  message: 'Port opened ${timestamp(openedAt)}',
                  child: Text(relativeTime(openedAt, card.now), style: readout),
                ),
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: card.isExpanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                child: Icon(
                  Icons.expand_more_rounded,
                  size: 18,
                  color: card.isExpanded ? accent : dim,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The line under the "opened by" name: what it runs on, and where.
String _techSubtitle(PortEntry entry) {
  final process = entry.process;
  if (process.container case final container?) {
    return '${container.name} · Docker';
  }
  final stack = entry.tech.stack.isEmpty ? process.name : entry.tech.stack;
  return process.isInWsl ? '$stack · WSL' : stack;
}

/// One line of a card: an icon saying what it is, a name, a quieter note
/// beside it, and a readout pinned to the right.
class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.primary,
    required this.primaryStyle,
    required this.secondary,
    required this.secondaryStyle,
    required this.missingStyle,
    required this.trailing,
    this.tooltip,
  });

  final IconData icon;

  /// Null when there is nothing to say, which shows as a dash.
  final String? primary;
  final TextStyle primaryStyle;
  final String? secondary;
  final TextStyle secondaryStyle;
  final TextStyle missingStyle;
  final Widget trailing;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final primary = this.primary;
    final secondary = this.secondary;
    Widget label = primary == null
        ? Text('—', style: missingStyle)
        : secondary == null
        ? _Clipped(primary, style: primaryStyle)
        : _Pair(
            widest: 190,
            onBaseline: true,
            name: _Clipped(primary, style: primaryStyle),
            note: _Clipped(secondary, style: secondaryStyle),
          );
    if (tooltip case final tooltip?) {
      label = Tooltip(message: tooltip, child: label);
    }
    return SizedBox(
      height: 20,
      child: Row(
        children: [
          Icon(icon, size: 14, color: missingStyle.color),
          const SizedBox(width: 8),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: label),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );
  }
}

/// A name and, after it on the same line, a quieter note. The name has as
/// much of the line as it needs up to [widest], short of crowding the note
/// off a narrow card altogether.
class _Pair extends StatelessWidget {
  const _Pair({
    required this.name,
    required this.note,
    required this.widest,
    this.onBaseline = false,
  });

  final Widget name;
  final Widget note;
  final double widest;

  /// Whether the two sit on one baseline rather than about one middle.
  final bool onBaseline;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      crossAxisAlignment: onBaseline
          ? CrossAxisAlignment.baseline
          : CrossAxisAlignment.center,
      textBaseline: TextBaseline.alphabetic,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(widest, constraints.maxWidth * 0.6),
          ),
          child: name,
        ),
        const SizedBox(width: 8),
        Flexible(child: note),
      ],
    ),
  );
}

/// An icon button with a fixed footprint, so four always fit a card's corner
/// whatever tap-target padding the platform would otherwise add.
class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onPressed,
    this.size = _size,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;
  final double size;

  static const _size = 34.0;

  /// Small enough to sit at the end of a line of text.
  static const _compact = 24.0;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: size / 1.7),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        foregroundColor: color.withValues(alpha: 0.85),
        hoverColor: color.withValues(alpha: 0.16),
        highlightColor: color.withValues(alpha: 0.24),
        minimumSize: Size.square(size),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onPressed,
    ),
  );
}

/// A card's details, which slide open in a pane under its row.
class _Drawer extends StatefulWidget {
  const _Drawer({
    super.key,
    required this.entry,
    required this.os,
    required this.isOpen,
    required this.anchor,
    required this.onClose,
  });

  final PortEntry entry;
  final HostOs os;
  final bool isOpen;

  /// Where along the pane's top edge its card is, from 0 to 1.
  final double anchor;
  final VoidCallback onClose;

  @override
  State<_Drawer> createState() => _DrawerState();
}

class _DrawerState extends State<_Drawer> with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 200),
    value: widget.isOpen ? 1 : 0,
  );
  late final _unfold = CurvedAnimation(
    parent: _slide,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void didUpdateWidget(_Drawer old) {
    super.didUpdateWidget(old);
    if (old.isOpen == widget.isOpen) return;
    if (widget.isOpen) {
      _slide.forward();
    } else {
      _slide.reverse();
    }
  }

  @override
  void dispose() {
    _unfold.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Neon.of(widget.entry.category);
    return AnimatedBuilder(
      animation: _slide,
      builder: (context, details) {
        if (_slide.isDismissed) return const SizedBox.shrink();
        return SizeTransition(
          sizeFactor: _unfold,
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: _gap),
            child: Glass(
              overBackdrop: true,
              accent: accent,
              cut: 16,
              tint: 0.58,
              strength: _unfold.value,
              emphasis: 0.3,
              child: CustomPaint(
                foregroundPainter: _TetherPainter(widget.anchor, accent),
                child: FadeTransition(opacity: _unfold, child: details),
              ),
            ),
          ),
        );
      },
      child: _Details(
        entry: widget.entry,
        os: widget.os,
        accent: accent,
        onClose: widget.onClose,
      ),
    );
  }
}

/// A bar of light on a drawer's top edge, under the card it belongs to.
class _TetherPainter extends CustomPainter {
  const _TetherPainter(this.anchor, this.color);

  final double anchor;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width * anchor, 1.2);
    const reach = Offset(34, 0);
    final bar = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(
        centre - reach,
        centre + reach,
        Paint()
          ..color = color
          ..strokeWidth = 5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      )
      ..drawLine(centre - reach, centre + reach, bar);
  }

  @override
  bool shouldRepaint(_TetherPainter old) =>
      old.anchor != anchor || old.color != color;
}

class _Details extends StatelessWidget {
  const _Details({
    required this.entry,
    required this.os,
    required this.accent,
    required this.onClose,
  });

  final PortEntry entry;
  final HostOs os;
  final Color accent;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final process = entry.process;
    final project = entry.project;
    final tech = entry.tech;

    final reach = entry.isAllInterfaces
        ? 'reachable from other machines'
        : entry.isLocalOnly
        ? 'this machine only'
        : null;
    final bound = entry.addresses
        .map((a) => a.contains(':') ? '[$a]:${entry.port}' : '$a:${entry.port}')
        .join(', ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // With several cards abreast, the drawer has to say whose it is.
              Text(
                ':${entry.port}',
                style: mono.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: accent,
                  shadows: neonGlow(accent),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Clipped(
                  [tech.name, ?project?.name].join('  ·  '),
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              _CardAction(
                tooltip: 'Close details',
                icon: Icons.close_rounded,
                color: scheme.onSurfaceVariant,
                onPressed: onClose,
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (process.restricted)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded, size: 15, color: scheme.tertiary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      os == HostOs.windows
                          ? 'Windows only shows this process to administrators, so '
                                'its folder and command line are unknown. Run Port Why '
                                'as administrator to see them.'
                          : 'This port belongs to another user, and ${os.label} only '
                                'tells root which process holds it. Run Port Why '
                                'as root to see it.',
                      style: TextStyle(color: scheme.tertiary, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          if (process.isInWsl || process.container != null)
            _DetailLine(
              'Runs in',
              [
                if (process.distro case final distro?) 'WSL distribution $distro',
                if (process.container case final container?)
                  'Docker container ${container.name}  ·  image ${container.image}',
              ].join('  ·  '),
            ),
          _DetailLine.copyable('Command', process.commandLine),
          _DetailLine.copyable('Executable', process.exePath),
          _DetailLine.copyable('Working folder', process.cwd),
          if (project != null)
            _DetailLine('Project', switch (project.marker) {
              ProjectInfo.folderMarker =>
                '${project.name}  ·  named after its folder, no manifest found',
              ProjectInfo.composeMarker => [
                '${project.name}  ·  Docker Compose project',
                if (project.root.isNotEmpty) 'in ${project.root}',
              ].join(' '),
              _ => '${project.name}  ·  found ${project.marker} in ${project.root}',
            }),
          _DetailLine(
            'Opened by',
            [tech.name, if (tech.stack.isNotEmpty) tech.stack].join('  ·  '),
          ),
          _DetailLine(
            'Listening on',
            [
              '${entry.protocol.label} $bound',
              ?reach,
              if (entry.openedAt != null) 'since ${timestamp(entry.openedAt!)}',
            ].join('  ·  '),
          ),
          if (process.pid != 0)
            _DetailLine(
              'Process',
              [
                '${process.name}  ·  PID ${process.pid}',
                if (process.startedAt != null)
                  'started ${timestamp(process.startedAt!)}',
              ].join('  ·  '),
            ),
          if (process.parentName != null)
            _DetailLine(
              'Started by',
              '${process.parentName}  ·  PID ${process.parentPid}',
            ),
          if (process.services.isNotEmpty)
            _DetailLine('Services', process.services.join(', ')),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine(this.label, this.value)
    : isMono = false,
      isCopyable = false;

  /// A path or a command: set in the readout face, with a button at the end
  /// of the line that puts it on the clipboard.
  const _DetailLine.copyable(this.label, this.value)
    : isMono = true,
      isCopyable = true;

  final String label;
  final String? value;
  final bool isMono;
  final bool isCopyable;

  /// The narrowest line that still has room for the value beside its label.
  static const _besideLabel = 520.0;

  static const _lineHeight = 17.0;

  Future<void> _copy(BuildContext context, String value) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Copied the ${label.toLowerCase()}.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (value == null || value.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 12, height: 1.4, color: scheme.onSurface);
    final name = Text(
      label.toUpperCase(),
      style: caption.copyWith(color: scheme.onSurfaceVariant),
    );
    final text = SelectableText(
      value,
      style: isMono ? style.merge(mono) : style,
    );
    // No taller than a line of the value, so a line with a button is spaced
    // like one without; the button itself spills a little over and under.
    final copy = !isCopyable
        ? null
        : SizedBox(
            width: _CardAction._compact,
            height: _lineHeight,
            child: OverflowBox(
              maxHeight: _CardAction._compact,
              child: _CardAction(
                tooltip: 'Copy ${label.toLowerCase()}',
                icon: Icons.content_copy_rounded,
                color: scheme.onSurfaceVariant,
                size: _CardAction._compact,
                onPressed: () => _copy(context, value),
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Under a single column of cards, a column for the labels would
          // leave a command line a few words to the line.
          if (constraints.maxWidth < _besideLabel) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                name,
                const SizedBox(height: 1),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: text), ?copy],
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 128,
                child: Padding(
                  // Sits the small capitals on the value's first baseline.
                  padding: const EdgeInsets.only(top: 2.5),
                  child: name,
                ),
              ),
              Expanded(child: text),
              ?copy,
            ],
          );
        },
      ),
    );
  }
}

/// One line of text that ends in an ellipsis instead of wrapping.
class _Clipped extends StatelessWidget {
  const _Clipped(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: color.withValues(alpha: 0.55)),
    ),
    child: Text(
      label,
      style: mono.copyWith(
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: color,
      ),
    ),
  );
}
