import 'dart:io';

import 'package:path/path.dart' as p;

import '../../detect/project_detector.dart';
import '../../detect/tech_detector.dart';
import '../../models.dart';
import '../docker.dart';
import '../scan.dart';
import 'win32.dart' as win32;
import 'wsl.dart' as wsl;

/// Windows processes that hold ports on behalf of something else: the WSL
/// localhost relay, and Docker Desktop's port forwarder.
const _wslRelays = {'wslrelay.exe', 'wslhost.exe'};
const _dockerRelays = {'com.docker.backend.exe'};

/// Everything [scanWindows] finds, with ports that Windows attributes to a
/// relay traced to the WSL process or Docker container really behind them.
///
/// Top-level and free of shared state so it can run on a background isolate.
Future<List<ScannedPort>> scanMachine(ScanRequest request) async {
  final ports = scanWindows(request);

  // A relay is one process fronting many unrelated ports, so each of its
  // ports is keyed by its own socket. WSL re-creates that socket whenever the
  // Linux listener behind it restarts, which makes the key change exactly
  // when the answer might.
  final unknown = <int>[];
  for (final (index, port) in ports.indexed) {
    final relay = port.process;
    final name = relay.details.name.toLowerCase();
    final traced =
        (request.traceWsl && _wslRelays.contains(name)) ||
        (request.traceDocker && _dockerRelays.contains(name));
    if (port.protocol != Protocol.tcp || !traced) continue;
    final key =
        'relay:${relay.details.pid}:${port.port}:'
        '${port.openedAt?.microsecondsSinceEpoch}';
    final isKnown = request.knownProcesses.contains(key);
    ports[index] = port.withProcess(
      ScannedProcess(
        key: key,
        details: relay.details,
        insight: isKnown ? null : relay.insight,
      ),
    );
    if (!isKnown) unknown.add(index);
  }
  if (unknown.isEmpty) return ports;

  final inspection = await wsl.inspectWsl(
    listeners: request.traceWsl,
    containers: request.traceDocker,
  );
  final insights = _RelayedInsights();
  for (final index in unknown) {
    final port = ports[index];
    final owner = wsl.ownerOf(port.port, inspection.reports);
    if (owner == null) {
      // Still the relay as far as we can tell. If WSL did not fully answer,
      // do not let that stick.
      ports[index] = port.withProcess(
        ScannedProcess(
          key: port.process.key,
          details: port.process.details,
          insight: port.process.insight,
          remember: inspection.complete,
        ),
      );
      continue;
    }
    final details = owner.toProcessDetails();
    ports[index] = port.withProcess(
      ScannedProcess(
        key: port.process.key,
        details: details,
        insight: insights.of(owner, details),
        keepDetails: true,
      ),
    );
  }
  return ports;
}

/// Works out project and tech for what was found behind a relay.
class _RelayedInsights {
  final _projects = ProjectDetector();
  static const _techs = TechDetector();

  ProcessInsight of(wsl.WslOwner owner, ProcessDetails details) {
    final container = details.container;
    if (container != null) return _forContainer(owner, details, container);

    final project = _projects.detect(
      cwd: details.hostCwd,
      allowFolderName: TechDetector.isRuntime(details.name),
    );
    final tech = _techs.detect(
      pid: details.pid,
      processName: details.name,
      commandLine: details.commandLine,
      project: project,
    );
    return ProcessInsight(
      tech: withFallbackIcon(tech, 'linux'),
      project: project?.info,
      category: project == null ? PortCategory.app : PortCategory.project,
    );
  }

  ProcessInsight _forContainer(
    wsl.WslOwner owner,
    ProcessDetails details,
    ContainerInfo container,
  ) => containerInsight(
    container,
    // The process says nothing when it is Docker's port forwarder or was
    // never visible.
    fromProcess: owner.process != null && !owner.isDockerProxy
        ? _techs.detect(
            pid: details.pid,
            processName: details.name,
            commandLine: details.commandLine,
          )
        : null,
  );
}

/// Reads every open port and everything Windows knows about its owner.
///
/// Top-level and free of shared state so it can run on a background isolate.
List<ScannedPort> scanWindows(ScanRequest request) {
  final endpoints = [
    ...win32.tcpListeners(),
    if (request.includeUdp) ...win32.udpEndpoints(),
  ];

  // A process listening on both 0.0.0.0 and :: is one row, not two.
  final rows = <(Protocol, int, int), List<win32.Endpoint>>{};
  for (final endpoint in endpoints) {
    rows
        .putIfAbsent((endpoint.protocol, endpoint.port, endpoint.pid), () => [])
        .add(endpoint);
  }

  final inspector = _ProcessInspector(request.knownProcesses);
  return [
    for (final MapEntry(key: (protocol, port, pid), value: bound) in rows.entries)
      ScannedPort(
        protocol: protocol,
        port: port,
        addresses: sortedAddresses(bound.map((endpoint) => endpoint.address)),
        openedAt: _earliest(bound),
        process: inspector.inspect(pid),
      ),
  ];
}

DateTime? _earliest(List<win32.Endpoint> bound) {
  DateTime? earliest;
  for (final endpoint in bound) {
    final created = endpoint.createdAt;
    if (created != null && (earliest == null || created.isBefore(earliest))) {
      earliest = created;
    }
  }
  return earliest;
}

class _ProcessInspector {
  _ProcessInspector(this._known);

  final Set<String> _known;
  final _snapshot = win32.snapshotProcesses();
  final _services = win32.servicesByPid();
  final _probes = <int, win32.ProcessProbe>{};
  final _inspected = <int, ScannedProcess>{};
  final _projects = ProjectDetector();
  static const _techs = TechDetector();

  late final String? _windowsDirectory = Platform.environment['SystemRoot']
      ?.toLowerCase();

  ScannedProcess inspect(int pid) => _inspected[pid] ??= _inspect(pid);

  // The kernel and idle "processes" are not real processes to open.
  win32.ProcessProbe _probe(int pid) => _probes[pid] ??= pid <= 4
      ? win32.ProcessProbe.denied
      : win32.probeProcess(pid);

  ScannedProcess _inspect(int pid) {
    final probe = _probe(pid);
    final summary = _snapshot[pid];
    final name = switch (pid) {
      0 => 'System Idle Process',
      4 => 'System',
      _ =>
        summary?.name ??
            (probe.exePath == null
                ? 'PID $pid'
                : p.windows.basename(probe.exePath!)),
    };
    final parent = _parentOf(pid, probe);

    final details = ProcessDetails(
      pid: pid,
      name: name,
      exePath: probe.exePath,
      commandLine: probe.commandLine,
      cwd: _tidy(probe.cwd),
      startStamp: probe.startStamp,
      startedAt: probe.startStamp == null
          ? null
          : win32.fileTimeToDateTime(probe.startStamp!),
      parentPid: parent?.pid,
      parentName: parent?.name,
      parentCommandLine: parent?.commandLine,
      services: _services[pid] ?? const [],
      restricted: probe.restricted,
    );

    final key = '$pid:${details.startStamp}:$name:${details.cwd ?? ''}';
    return ScannedProcess(
      key: key,
      details: details,
      insight: _known.contains(key) ? null : _insightFor(details),
    );
  }

  ({int pid, String name, String? commandLine})? _parentOf(
    int pid,
    win32.ProcessProbe probe,
  ) {
    final summary = _snapshot[pid];
    if (summary == null || summary.parentPid == 0) return null;
    final parentSummary = _snapshot[summary.parentPid];
    if (parentSummary == null) return null;
    final parentProbe = _probe(summary.parentPid);

    // Windows records the creator's pid and never updates it, so once the real
    // parent exits that pid can be handed to an unrelated, younger process.
    final childStart = probe.startStamp;
    final parentStart = parentProbe.startStamp;
    if (childStart != null && parentStart != null && parentStart > childStart) {
      return null;
    }
    return (
      pid: summary.parentPid,
      name: parentSummary.name,
      commandLine: parentProbe.commandLine,
    );
  }

  ProcessInsight _insightFor(ProcessDetails details) {
    final exePath = details.exePath;
    final isWindowsOwn =
        details.pid <= 4 || exePath == null || _isWindowsComponent(details);

    final project = isWindowsOwn
        ? null
        : _projects.detect(
            cwd: details.cwd,
            commandLine: details.commandLine,
            exePath: exePath,
            // With no manifest, the working directory's name only means
            // something if the process was pointed at that folder. A program
            // sitting in its own install folder (a game launcher in
            // C:\Games\Launcher) was not; an interpreter always was.
            allowFolderName:
                TechDetector.isRuntime(details.name) ||
                !_runsFromOwnFolder(exePath, details.cwd),
          );

    // A child of the same runtime (a reloader's worker, a cluster worker)
    // inherits its meaning from the parent's command line.
    final sameRuntimeParent =
        details.parentName?.toLowerCase() == details.name.toLowerCase();

    final tech = _techs.detect(
      pid: details.pid,
      processName: details.name,
      exePath: exePath,
      commandLine: details.commandLine,
      parentCommandLine: sameRuntimeParent ? details.parentCommandLine : null,
      cwd: details.cwd,
      project: project,
      services: details.services,
      description: exePath == null ? null : win32.fileDescription(exePath),
    );

    return ProcessInsight(
      tech: tech,
      project: project?.info,
      category: isWindowsOwn
          ? PortCategory.system
          : project != null
          ? PortCategory.project
          : PortCategory.app,
    );
  }

  /// True for the parts of Windows that run on their own: service hosts and
  /// the like. Living under C:\Windows is not enough, because so do
  /// powershell.exe, cmd.exe and ssh.exe, which a developer may well have
  /// started in a project folder. Those are told apart by where they run.
  bool _isWindowsComponent(ProcessDetails details) {
    final windows = _windowsDirectory;
    final exePath = details.exePath;
    if (windows == null || exePath == null) return false;
    if (!p.windows.isWithin(windows, exePath.toLowerCase())) return false;
    if (details.services.isNotEmpty) return true;
    final cwd = details.cwd?.toLowerCase();
    return cwd == null || cwd == windows || p.windows.isWithin(windows, cwd);
  }

  static bool _runsFromOwnFolder(String exePath, String? cwd) {
    if (cwd == null) return false;
    final exe = exePath.toLowerCase();
    final directory = cwd.toLowerCase();
    return p.windows.dirname(exe) == directory || p.windows.isWithin(directory, exe);
  }

  /// `C:\work\app\` becomes `C:\work\app`; a drive root keeps its separator.
  static String? _tidy(String? directory) {
    if (directory == null || directory.isEmpty) return null;
    return directory.length > 3 && directory.endsWith(r'\')
        ? directory.substring(0, directory.length - 1)
        : directory;
  }
}
