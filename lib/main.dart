import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/data/favorites_store.dart';
import 'src/data/port_repository.dart';
import 'src/data/settings_store.dart';

void main() {
  runApp(
    PortWhyApp(
      repository: createPortRepository(),
      favorites: createFavoritesStore(),
      settings: createSettingsStore(),
    ),
  );
}
