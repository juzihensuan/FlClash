import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/workspace/services/flowz_backup_service.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FlowZRestoreSheet extends ConsumerStatefulWidget {
  const FlowZRestoreSheet({super.key, required this.backup});

  final ParsedFlowZBackup backup;

  @override
  ConsumerState<FlowZRestoreSheet> createState() => _FlowZRestoreSheetState();
}

class _FlowZRestoreSheetState extends ConsumerState<FlowZRestoreSheet> {
  late Set<FlowZBackupCategory> _selected;
  bool _replaceMode = true;
  bool _restoring = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selected = Set<FlowZBackupCategory>.from(
      widget.backup.defaultSelectedCategories,
    );
  }

  void _toggle(FlowZBackupCategory cat, bool value) {
    setState(() {
      if (value) {
        _selected.add(cat);
      } else {
        _selected.remove(cat);
      }
      _error = null;
    });
  }

  Future<void> _restore() async {
    final l = context.appLocalizations;
    if (_selected.isEmpty) {
      setState(() => _error = l.wsSelectCategoriesRequired);
      return;
    }
    setState(() {
      _restoring = true;
      _error = null;
    });
    try {
      final current = ref.read(workspaceProvider);
      final merged = mergeFlowZBackup(
        current: current,
        backup: widget.backup,
        categories: _selected,
        replaceMode: _replaceMode,
      );
      ref.read(workspaceProvider.notifier).replaceState(merged.state);
      await ref.read(workspaceProvider.notifier).flush();

      if (merged.tailscaleConfig case final ts?) {
        ref
            .read(tailscaleSettingProvider.notifier)
            .update(
              (state) => state.copyWith(
                enable: ts.enable,
                hostname: ts.hostname.isNotEmpty ? ts.hostname : state.hostname,
                authKey: ts.authKey.isNotEmpty ? ts.authKey : state.authKey,
                controlUrl: ts.controlUrl,
                ephemeral: ts.ephemeral,
                acceptRoutes: ts.acceptRoutes,
                exitNode: ts.exitNode,
                exitNodeAllowLanAccess: ts.exitNodeAllowLanAccess,
              ),
            );
      }

      unawaited(
        ref.read(setupActionProvider.notifier).applyProfile(force: true),
      );
      if (!mounted) return;
      Navigator.of(context).pop(merged);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _error = error.toString();
      });
    }
  }

  String _platformLabel(String? platform) {
    return switch (platform) {
      'win32' => 'Windows',
      'darwin' => 'macOS',
      'linux' => 'Linux',
      _ => platform ?? '--',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final b = widget.backup;

    return FormPage(
      title: l.wsRestoreFromFlowZ,
      saveLabel: l.wsFlowZRestoreNow,
      saving: _restoring,
      error: _error,
      onSave: _restore,
      children: [
        generateSection(
          title: l.wsFlowZBackupInfo,
          items: [
            if (b.appVersion != null && b.appVersion!.isNotEmpty)
              ListItem(
                title: Text(l.wsFlowZBackupVersion),
                trailing: Text(b.appVersion!),
              ),
            if (b.platform != null && b.platform!.isNotEmpty)
              ListItem(
                title: Text(l.wsFlowZBackupPlatform),
                trailing: Text(_platformLabel(b.platform)),
              ),
            if (b.exportedAt != null && b.exportedAt!.isNotEmpty)
              ListItem(
                title: Text(l.wsFlowZBackupExportedAt),
                trailing: Text(formatIsoShort(b.exportedAt)),
              ),
            ListItem<bool>.options(
              title: Text(l.wsFlowZRestoreMode),
              options: const [true, false],
              value: _replaceMode,
              textBuilder: (replace) =>
                  replace ? l.wsFlowZModeReplace : l.wsFlowZModeMerge,
              onChanged: (v) => setState(() => _replaceMode = v),
            ),
          ],
        ),
        generateSection(
          title: l.wsFlowZBackupCategories,
          footer: b.disabledCrossPlatformRuleCount > 0
              ? l.wsFlowZCrossPlatformDisabled(b.disabledCrossPlatformRuleCount)
              : null,
          last: true,
          items: [
            ListItem.toggle(
              title: Text(l.wsFlowZCatManualNodes(b.manualNodes.length)),
              value: _selected.contains(FlowZBackupCategory.manualNodes),
              onChanged: b.hasCategoryData(FlowZBackupCategory.manualNodes)
                  ? (v) => _toggle(FlowZBackupCategory.manualNodes, v)
                  : null,
            ),
            ListItem.toggle(
              title: Text(l.wsFlowZCatMeshNodes(b.meshCount)),
              value: _selected.contains(FlowZBackupCategory.meshNodes),
              onChanged: b.hasCategoryData(FlowZBackupCategory.meshNodes)
                  ? (v) => _toggle(FlowZBackupCategory.meshNodes, v)
                  : null,
            ),
            ListItem.toggle(
              title: Text(
                l.wsFlowZCatSubscriptions(
                  b.subscriptions.length,
                  b.subscriptionNodes.length,
                ),
              ),
              value: _selected.contains(FlowZBackupCategory.subscriptions),
              onChanged: b.hasCategoryData(FlowZBackupCategory.subscriptions)
                  ? (v) => _toggle(FlowZBackupCategory.subscriptions, v)
                  : null,
            ),
            ListItem.toggle(
              title: Text(
                l.wsFlowZCatRules(b.rules.length, b.ruleResources.length),
              ),
              value: _selected.contains(FlowZBackupCategory.customRules),
              onChanged: b.hasCategoryData(FlowZBackupCategory.customRules)
                  ? (v) => _toggle(FlowZBackupCategory.customRules, v)
                  : null,
            ),
            ListItem.toggle(
              title: Text(l.wsFlowZCatAppRules(b.appEntries.length)),
              value: _selected.contains(FlowZBackupCategory.appRules),
              onChanged: b.hasCategoryData(FlowZBackupCategory.appRules)
                  ? (v) => _toggle(FlowZBackupCategory.appRules, v)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}
