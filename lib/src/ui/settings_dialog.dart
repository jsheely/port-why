import 'package:flutter/material.dart';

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
              _Setting(
                title: 'Open on',
                detail: 'Which ports the list shows when Port Why starts.',
                child: _Choices<ScopeFilter>(
                  values: ScopeFilter.values,
                  selected: settings.defaultScope,
                  labelOf: (scope) => scope.label,
                  onSelected: (scope) => controller.settings =
                      settings.copyWith(defaultScope: scope),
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
