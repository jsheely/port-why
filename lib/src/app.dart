import 'dart:io' show pid;

import 'package:flutter/material.dart';

import 'data/favorites_store.dart';
import 'data/port_repository.dart';
import 'data/settings_store.dart';
import 'state/ports_controller.dart';
import 'ui/ambient.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';
import 'ui/title_bar.dart';

class PortWhyApp extends StatefulWidget {
  const PortWhyApp({
    super.key,
    required this.repository,
    this.favorites,
    this.settings,
    this.drawsWindowButtons,
  });

  final PortRepository repository;

  /// Where favourite ports are kept. Left out, they last only for this run.
  final FavoritesStore? favorites;

  /// Where the user's preferences are kept. Left out, they last only for
  /// this run.
  final SettingsStore? settings;

  /// Whether the window's buttons are the app's to draw. Left out, they are
  /// on Windows alone; macOS and Linux keep their own title bar.
  final bool? drawsWindowButtons;

  @override
  State<PortWhyApp> createState() => _PortWhyAppState();
}

class _PortWhyAppState extends State<PortWhyApp> {
  // Here rather than in the page, because the backdrop above the navigator
  // follows the settings too.
  late final PortsController _controller = PortsController(
    widget.repository,
    ownPid: pid,
    favorites: widget.favorites,
    settings: widget.settings,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Port Why',
      debugShowCheckedModeBanner: false,
      // Neon needs the dark: there is no light theme.
      theme: buildTheme(),
      // Above the navigator, so dialogs keep time with the page beneath them.
      builder: (context, child) => ListenableBuilder(
        listenable: _controller,
        builder: (context, frame) =>
            Ambient(motion: _controller.settings.motion, child: frame!),
        child: WindowFrame(
          drawsButtons: widget.drawsWindowButtons,
          child: child!,
        ),
      ),
      home: HomePage(controller: _controller),
    );
  }
}
