import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models.dart';

/// Which kind of port the deck shows: everything, or one category.
enum ScopeFilter {
  all('All'),
  projects('Projects'),
  apps('Apps'),
  system('System');

  const ScopeFilter(this.label);
  final String label;

  bool admits(PortEntry entry) => switch (this) {
    all => true,
    projects => entry.category == PortCategory.project,
    apps => entry.category == PortCategory.app,
    system => entry.category == PortCategory.system,
  };
}

/// The user's preferences. Each one has a default, so a settings file from
/// an older or newer version still loads: what it lacks takes the default and
/// what it has that this version does not know is ignored.
class AppSettings {
  const AppSettings({this.defaultScope = ScopeFilter.all});

  /// The scope the deck opens on.
  final ScopeFilter defaultScope;

  AppSettings copyWith({ScopeFilter? defaultScope}) =>
      AppSettings(defaultScope: defaultScope ?? this.defaultScope);

  Map<String, Object?> toJson() => {'defaultScope': defaultScope.name};

  factory AppSettings.fromJson(Map<String, Object?> json) => AppSettings(
    defaultScope: _byName(ScopeFilter.values, json['defaultScope']) ??
        ScopeFilter.all,
  );

  static T? _byName<T extends Enum>(List<T> values, Object? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings && other.defaultScope == defaultScope;

  @override
  int get hashCode => defaultScope.hashCode;
}

/// Where the settings are kept between runs.
abstract interface class SettingsStore {
  /// The saved settings, or the defaults if none were ever saved.
  AppSettings load();

  void save(AppSettings settings);
}

SettingsStore createSettingsStore() {
  final folder = settingsFolder(Platform.environment);
  return folder == null
      ? MemorySettingsStore()
      : FileSettingsStore(p.join(folder, 'settings.json'));
}

/// Where each system expects an app to keep its settings.
String? settingsFolder(Map<String, String> environment) {
  final home = environment['HOME'];
  if (Platform.isWindows) {
    final appData = environment['APPDATA'];
    return appData == null ? null : p.join(appData, 'Port Why');
  }
  if (Platform.isMacOS) {
    return home == null
        ? null
        : p.join(home, 'Library', 'Application Support', 'Port Why');
  }
  final config =
      environment['XDG_CONFIG_HOME'] ?? (home == null ? null : p.join(home, '.config'));
  return config == null ? null : p.join(config, 'port-why');
}

/// Forgets everything when the app closes.
class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([this._settings = const AppSettings()]);

  AppSettings _settings;

  @override
  AppSettings load() => _settings;

  @override
  void save(AppSettings settings) => _settings = settings;
}

/// A JSON object of named settings in a file.
class FileSettingsStore implements SettingsStore {
  const FileSettingsStore(this.path);

  final String path;

  @override
  AppSettings load() {
    try {
      final saved = jsonDecode(File(path).readAsStringSync());
      return saved is Map<String, Object?>
          ? AppSettings.fromJson(saved)
          : const AppSettings();
    } on Exception {
      // Missing or mangled: start again from the defaults.
      return const AppSettings();
    }
  }

  @override
  void save(AppSettings settings) {
    try {
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(settings.toJson()),
        );
    } on FileSystemException {
      // The settings still hold for this run; they just will not survive it.
    }
  }
}
