import 'dart:convert';
import 'dart:io';

class SystemProcessInfo {
  const SystemProcessInfo({
    required this.name,
    this.path,
    this.count = 1,
    this.isSystem = false,
  });

  final String name;
  final String? path;
  final int count;
  final bool isSystem;
}

const _windowsSystemProcesses = {
  'system',
  'system idle process',
  'registry',
  'memory compression',
  'smss.exe',
  'csrss.exe',
  'wininit.exe',
  'winlogon.exe',
  'services.exe',
  'lsass.exe',
  'svchost.exe',
  'fontdrvhost.exe',
  'dwm.exe',
  'sihost.exe',
  'taskhostw.exe',
  'ctfmon.exe',
  'conhost.exe',
  'runtimebroker.exe',
  'searchhost.exe',
  'shellexperiencehost.exe',
  'startmenuexperiencehost.exe',
  'wmiprvse.exe',
  'spoolsv.exe',
  'audiodg.exe',
  'dashost.exe',
  'dllhost.exe',
  'lsaiso.exe',
  'msmpeng.exe',
  'nissrv.exe',
  'securityhealthservice.exe',
  'sgrmbroker.exe',
  'smartscreen.exe',
  'textinputhost.exe',
  'widgetservice.exe',
};

const _ignoredSelfProcesses = {
  'flclash.exe',
  'flclashcore.exe',
  'flclashhelper.exe',
  'concord.exe',
};

bool isSystemProcessName(String name) {
  return _windowsSystemProcesses.contains(name.trim().toLowerCase());
}

Future<List<SystemProcessInfo>> listRunningProcesses() async {
  if (!Platform.isWindows) return const [];
  final rawNames = await _listTasklistNames();
  if (rawNames.isEmpty) return const [];
  final pathByName = await _queryProcessPaths();
  return aggregateProcesses(
    rawNames
        .map((name) => (name: name, path: pathByName[name.toLowerCase()]))
        .toList(),
  );
}

List<SystemProcessInfo> aggregateProcesses(
  List<({String name, String? path})> items,
) {
  final map = <String, ({String name, String? path, int count})>{};
  for (final item in items) {
    final name = item.name.trim();
    if (name.isEmpty) continue;
    final lower = name.toLowerCase();
    if (_ignoredSelfProcesses.contains(lower)) continue;
    final existing = map[lower];
    if (existing != null) {
      map[lower] = (
        name: existing.name,
        path: existing.path ?? item.path,
        count: existing.count + 1,
      );
    } else {
      map[lower] = (name: name, path: item.path, count: 1);
    }
  }
  final out = map.values
      .map(
        (e) => SystemProcessInfo(
          name: e.name,
          path: e.path,
          count: e.count,
          isSystem: isSystemProcessName(e.name),
        ),
      )
      .toList();
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

Future<List<String>> _listTasklistNames() async {
  try {
    final result = await Process.run('tasklist.exe', const [
      '/fo',
      'csv',
      '/nh',
    ], runInShell: false).timeout(const Duration(seconds: 5));
    if (result.exitCode != 0) return const [];
    final out = result.stdout?.toString() ?? '';
    final names = <String>[];
    for (final line in out.split(RegExp(r'\r?\n'))) {
      final match = RegExp(r'^"([^"]+)"').firstMatch(line.trim());
      if (match != null && match.group(1)!.isNotEmpty) {
        names.add(match.group(1)!);
      }
    }
    return names;
  } catch (_) {
    return const [];
  }
}

Future<Map<String, String>> _queryProcessPaths() async {
  final paths = <String, String>{};
  try {
    final result = await Process.run('powershell.exe', const [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      'Get-CimInstance Win32_Process | Select-Object Name,ExecutablePath | ConvertTo-Json -Compress',
    ], runInShell: false).timeout(const Duration(seconds: 6));
    if (result.exitCode != 0) return paths;
    final stdoutText = result.stdout?.toString().trim() ?? '';
    if (stdoutText.isEmpty) return paths;
    final decoded = jsonDecode(stdoutText);
    final entries = decoded is List ? decoded : [decoded];
    for (final item in entries) {
      if (item is! Map) continue;
      final name = item['Name']?.toString().trim();
      final exePath = item['ExecutablePath']?.toString().trim();
      if (name != null &&
          name.isNotEmpty &&
          exePath != null &&
          exePath.isNotEmpty) {
        paths.putIfAbsent(name.toLowerCase(), () => exePath);
      }
    }
  } catch (_) {
    // Path enrichment is optional.
  }
  return paths;
}
