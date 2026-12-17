import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/file.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:path/path.dart' as p;

class WorkspaceStorage {
  const WorkspaceStorage({this.baseDirOverride});

  final String? baseDirOverride;

  Future<String> resolveBaseDir() async {
    return baseDirOverride ?? await appPath.homeDirPath;
  }

  Future<String> workspaceFilePath() async {
    return p.join(await resolveBaseDir(), 'workspace.json');
  }

  Future<String> ruleResourcesDirPath() async {
    return p.join(await resolveBaseDir(), 'rule_resources');
  }

  Future<WorkspaceState> load() async {
    try {
      final file = File(await workspaceFilePath());
      if (!await file.exists()) {
        return WorkspaceState.initial(loaded: true);
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return WorkspaceState.initial(loaded: true);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return WorkspaceState.initial(loaded: true);
      }
      return WorkspaceState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (error) {
      commonPrint.log(
        'Loading workspace state failed: $error',
        logLevel: LogLevel.warning,
      );
      return WorkspaceState.initial(loaded: true);
    }
  }

  Future<void> save(WorkspaceState state) async {
    final file = File(await workspaceFilePath());
    await file.writeAsStringAtomically(state.toJsonString());
  }
}

const workspaceStorage = WorkspaceStorage();
