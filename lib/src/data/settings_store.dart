import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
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

/// What the deck can be ordered by.
enum SortColumn {
  opened('Opened'),
  port('Port'),
  project('Project'),
  tech('Opened by'),
  folder('Folder'),
  pid('PID');

  const SortColumn(this.label);
  final String label;

  /// Times read best newest first, ports lowest first and names A to Z.
  bool get startsAscending => this != opened;
}

/// How often the ports are scanned while the list is live.
enum RefreshInterval {
  oneSecond(1),
  twoSeconds(2),
  fiveSeconds(5),
  tenSeconds(10);

  const RefreshInterval(this.seconds);
  final int seconds;

  Duration get duration => Duration(seconds: seconds);
  String get label => '$seconds s';
}

/// How much of the backdrop moves.
enum Motion {
  /// Drifting lights, grid and scan beam at full pace.
  full('Full'),

  /// The same scene redrawn a third as often, for a third of the work.
  reduced('Reduced'),

  /// Nothing moves, and entrances and other flourishes are skipped.
  off('Off');

  const Motion(this.label);
  final String label;
}

/// The order the deck opens in: one column, or whatever it was left in.
enum LaunchSort {
  lastUsed('Last used', null),
  opened('Opened', SortColumn.opened),
  port('Port', SortColumn.port),
  project('Project', SortColumn.project),
  tech('Opened by', SortColumn.tech);

  const LaunchSort(this.label, this.column);
  final String label;

  /// Null for [lastUsed].
  final SortColumn? column;
}

/// The user's preferences. Each one has a default, so a settings file from
/// an older or newer version still loads: what it lacks takes the default and
/// what it has that this version does not know is ignored.
class AppSettings {
  const AppSettings({
    this.defaultScope = ScopeFilter.all,
    this.refresh = RefreshInterval.twoSeconds,
    this.udpOnLaunch = false,
    this.motion = Motion.full,
    this.launchSort = LaunchSort.lastUsed,
    this.lastSort = SortColumn.opened,
    this.lastSortAscending = false,
    this.traceWsl = true,
    this.traceDocker = true,
  });

  /// The scope the deck opens on.
  final ScopeFilter defaultScope;

  /// How often the list rescans while it is live.
  final RefreshInterval refresh;

  /// Whether UDP ports are listed from the start.
  final bool udpOnLaunch;

  /// How much of the backdrop moves.
  final Motion motion;

  /// The order the deck opens in.
  final LaunchSort launchSort;

  /// The order the deck was last left in, for [LaunchSort.lastUsed].
  final SortColumn lastSort;
  final bool lastSortAscending;

  /// Whether a port Windows credits to WSL's relay is traced to the Linux
  /// process behind it. Only Windows has such a relay.
  final bool traceWsl;

  /// Whether a port held by Docker's forwarder is traced to the container
  /// that publishes it.
  final bool traceDocker;

  /// The column and direction the deck opens sorted by.
  (SortColumn, bool) get initialSort => switch (launchSort.column) {
    null => (lastSort, lastSortAscending),
    final column => (column, column.startsAscending),
  };

  AppSettings copyWith({
    ScopeFilter? defaultScope,
    RefreshInterval? refresh,
    bool? udpOnLaunch,
    Motion? motion,
    LaunchSort? launchSort,
    SortColumn? lastSort,
    bool? lastSortAscending,
    bool? traceWsl,
    bool? traceDocker,
  }) => AppSettings(
    defaultScope: defaultScope ?? this.defaultScope,
    refresh: refresh ?? this.refresh,
    udpOnLaunch: udpOnLaunch ?? this.udpOnLaunch,
    motion: motion ?? this.motion,
    launchSort: launchSort ?? this.launchSort,
    lastSort: lastSort ?? this.lastSort,
    lastSortAscending: lastSortAscending ?? this.lastSortAscending,
    traceWsl: traceWsl ?? this.traceWsl,
    traceDocker: traceDocker ?? this.traceDocker,
  );

  Map<String, Object?> toJson() => {
    'defaultScope': defaultScope.name,
    'refreshSeconds': refresh.seconds,
    'udpOnLaunch': udpOnLaunch,
    'motion': motion.name,
    'launchSort': launchSort.name,
    'lastSort': lastSort.name,
    'lastSortAscending': lastSortAscending,
    'traceWsl': traceWsl,
    'traceDocker': traceDocker,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    const defaults = AppSettings();
    bool flag(String key, bool fallback) =>
        json[key] is bool ? json[key]! as bool : fallback;
    return AppSettings(
      defaultScope:
          _byName(ScopeFilter.values, json['defaultScope']) ??
          defaults.defaultScope,
      refresh:
          RefreshInterval.values
              .where((interval) => interval.seconds == json['refreshSeconds'])
              .firstOrNull ??
          defaults.refresh,
      udpOnLaunch: flag('udpOnLaunch', defaults.udpOnLaunch),
      motion: _byName(Motion.values, json['motion']) ?? defaults.motion,
      launchSort:
          _byName(LaunchSort.values, json['launchSort']) ?? defaults.launchSort,
      lastSort: _byName(SortColumn.values, json['lastSort']) ?? defaults.lastSort,
      lastSortAscending: flag('lastSortAscending', defaults.lastSortAscending),
      traceWsl: flag('traceWsl', defaults.traceWsl),
      traceDocker: flag('traceDocker', defaults.traceDocker),
    );
  }

  static T? _byName<T extends Enum>(List<T> values, Object? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  List<Object> get _fields => [
    defaultScope,
    refresh,
    udpOnLaunch,
    motion,
    launchSort,
    lastSort,
    lastSortAscending,
    traceWsl,
    traceDocker,
  ];

  @override
  bool operator ==(Object other) =>
      other is AppSettings && listEquals(other._fields, _fields);

  @override
  int get hashCode => Object.hashAll(_fields);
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
