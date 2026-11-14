import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart' show HostOs;
import '../state/ports_controller.dart';
import 'glass.dart';
import 'theme.dart';

/// Opens the settings over the deck. Each change is saved as it is made, so
/// there is nothing to confirm: closing the panel keeps what was chosen.
Future<void> showSettings(BuildContext context, PortsController controller) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Neon.abyss.withValues(alpha: 0.72),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (context, animation, _) =>
        _SettingsDialog(controller: controller, animation: animation),
    // The panel brings itself in. The stock fade would put its glass inside
    // an opacity layer, where there is nothing behind it to blur.
    transitionBuilder: (context, animation, _, child) => child,
  );
}

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog({required this.controller, required this.animation});

  final PortsController controller;

  /// The route's own animation: 0 while closed, 1 once open.
  final Animation<double> animation;

  static const _radius = 20.0;

  void _change(AppSettings settings) => controller.settings = settings;

  List<Widget> _settings(BuildContext context, AppSettings settings) {
    final systemStillsMotion = MediaQuery.disableAnimationsOf(context);
    const gap = SizedBox(height: 20);
    return [
      _Setting(
        title: 'Open on',
        detail: 'Which ports the list shows when Port Why starts.',
        child: _Choices<ScopeFilter>(
          values: ScopeFilter.values,
          selected: settings.defaultScope,
          labelOf: (scope) => scope.label,
          onSelected: (scope) => _change(settings.copyWith(defaultScope: scope)),
        ),
      ),
      gap,
      _Setting(
        title: 'Sorted by',
        detail: 'The order the list opens in. Last used keeps whatever it '
            'was sorted by when Port Why closed.',
        child: _Choices<LaunchSort>(
          values: LaunchSort.values,
          selected: settings.launchSort,
          labelOf: (sort) => sort.label,
          onSelected: (sort) => _change(settings.copyWith(launchSort: sort)),
        ),
      ),
      gap,
      _Setting(
        title: 'UDP on launch',
        detail: 'Whether UDP ports are listed from the start, as well as TCP.',
        child: _OnOff(
          value: settings.udpOnLaunch,
          onChanged: (on) => _change(settings.copyWith(udpOnLaunch: on)),
        ),
      ),
      gap,
      _Setting(
        title: 'Refresh every',
        detail: 'How often the list rescans while it is live. Longer is '
            'lighter on the CPU and the battery.',
        child: _Choices<RefreshInterval>(
          values: RefreshInterval.values,
          selected: settings.refresh,
          labelOf: (interval) => interval.label,
          onSelected: (interval) => _change(settings.copyWith(refresh: interval)),
        ),
      ),
      gap,
      _Setting(
        title: 'Background motion',
        detail: systemStillsMotion
            ? 'Your system asks for reduced motion, so nothing moves '
                  'whatever is chosen here.'
            : 'Reduced redraws the drifting lights a third as often. Off '
                  'stills them and skips entrances too.',
        child: _Choices<Motion>(
          values: Motion.values,
          selected: settings.motion,
          labelOf: (motion) => motion.label,
          onSelected: (motion) => _change(settings.copyWith(motion: motion)),
        ),
      ),
      gap,
      if (controller.os == HostOs.windows) ...[
        _Setting(
          title: 'Look inside WSL',
          detail: 'Follow ports held by the WSL relay to the Linux process '
              'behind them. Off, they show as wslrelay.exe.',
          child: _OnOff(
            value: settings.traceWsl,
            onChanged: (on) => _change(settings.copyWith(traceWsl: on)),
          ),
        ),
        gap,
      ],
      _Setting(
        title: 'Look inside Docker',
        detail: 'Follow ports held by Docker to the container that publishes '
            'them. Off, they show as Docker\'s own forwarder.',
        child: _OnOff(
          value: settings.traceDocker,
          onChanged: (on) => _change(settings.copyWith(traceDocker: on)),
        ),
      ),
      gap,
      _Setting(
        title: 'Favourites',
        detail: 'Ports watched in the bar whether or not anything holds them.',
        child: _Favorites(controller: controller),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final settings = controller.settings;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.tune_rounded,
                    color: Neon.cyan,
                    size: 24,
                    shadows: neonGlow(Neon.cyan, spread: 14),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Settings',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    color: scheme.onSurfaceVariant,
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // Taller than a short window: the settings scroll beneath the
              // heading.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _settings(context, settings),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: 'Settings',
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, content) => Transform.scale(
                  scale:
                      0.9 + 0.1 * Curves.easeOutBack.transform(animation.value),
                  child: Glass(
                    accent: Neon.cyan,
                    radius: _radius,
                    cut: 22,
                    blur: 28,
                    tint: 0.68,
                    strength: Curves.easeOutCubic.transform(animation.value),
                    emphasis: 0.4,
                    child: content!,
                  ),
                ),
                child: FadeTransition(opacity: animation, child: content),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One setting: what it is called, what it does, and its control beneath.
class _Setting extends StatelessWidget {
  const _Setting({
    required this.title,
    required this.detail,
    required this.child,
  });

  final String title;
  final String detail;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: caption.copyWith(
            fontFamily: displayFont,
            color: Neon.cyan,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          detail,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        child,
      ],
    );
  }
}

/// A row of options of which exactly one is chosen.
class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final dim = Theme.of(context).colorScheme.onSurfaceVariant;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          Semantics(
            selected: value == selected,
            button: true,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => onSelected(value),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: well(
                  radius: 18,
                  edge: value == selected
                      ? Neon.cyan.withValues(alpha: 0.75)
                      : null,
                  glow: [
                    BoxShadow(
                      color: Neon.cyan.withValues(
                        alpha: value == selected ? 0.28 : 0,
                      ),
                      blurRadius: 12,
                    ),
                  ],
                ),
                // As wide as its label: the pills sit side by side.
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    labelOf(value),
                    style: caption.copyWith(
                      fontFamily: displayFont,
                      color: value == selected ? Neon.cyan : dim,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A yes-or-no setting, as the same pills as the others.
class _OnOff extends StatelessWidget {
  const _OnOff({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _Choices<bool>(
    values: const [true, false],
    selected: value,
    labelOf: (on) => on ? 'On' : 'Off',
    onSelected: onChanged,
  );
}

/// The favourite ports, each with a way to drop it, a box to add another,
/// and a way back to the ports Port Why starts with.
class _Favorites extends StatefulWidget {
  const _Favorites({required this.controller});

  final PortsController controller;

  @override
  State<_Favorites> createState() => _FavoritesState();
}

class _FavoritesState extends State<_Favorites> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(String value) {
    final port = int.tryParse(value);
    if (port != null) widget.controller.setFavorite(port, true);
    _text.clear();
    // Ready for the next one.
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = scheme.onSurfaceVariant;
    final controller = widget.controller;
    final favorites = controller.favorites;
    final isDefault =
        favorites.length == PortsController.defaultFavorites.length &&
        PortsController.defaultFavorites.every(favorites.contains);
    final style = mono.copyWith(fontSize: 12.5, color: scheme.onSurface);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final port in favorites)
              Container(
                height: 32,
                padding: const EdgeInsets.only(left: 12, right: 2),
                decoration: well(radius: 18),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(':$port', style: style),
                    IconButton(
                      tooltip: 'Stop watching $port',
                      icon: const Icon(Icons.close_rounded, size: 15),
                      color: dim,
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => controller.setFavorite(port, false),
                    ),
                  ],
                ),
              ),
            Container(
              width: 96,
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: well(radius: 18, edge: Neon.cyan.withValues(alpha: 0.4)),
              child: TextField(
                controller: _text,
                focusNode: _focus,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(5),
                ],
                onSubmitted: _add,
                style: style,
                cursorColor: Neon.cyan.withValues(alpha: 0.75),
                decoration: InputDecoration.collapsed(
                  hintText: 'add port',
                  hintStyle: style.copyWith(color: dim.withValues(alpha: 0.75)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: isDefault ? null : controller.resetFavorites,
          icon: const Icon(Icons.restart_alt_rounded, size: 16),
          label: Text(
            'Reset to ${PortsController.defaultFavorites.join(', ')}',
          ),
          style: TextButton.styleFrom(foregroundColor: Neon.cyan),
        ),
      ],
    );
  }
}
