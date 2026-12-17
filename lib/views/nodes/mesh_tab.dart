import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/services/warp_service.dart';
import 'package:fl_clash/features/workspace/workspace_controller.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/views/nodes/node_edit_sheet.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class MeshTabView extends ConsumerStatefulWidget {
  const MeshTabView({super.key});

  @override
  ConsumerState<MeshTabView> createState() => _MeshTabViewState();
}

class _MeshTabViewState extends ConsumerState<MeshTabView> {
  bool _warpBusy = false;

  Future<String?> _promptLicenseKey() async {
    final l = context.appLocalizations;
    final key = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: l.wsWarpLicenseKey,
        value: '',
        hintText: l.wsWarpLicenseKey,
        validator: (value) {
          if ((value?.trim() ?? '').isEmpty) {
            return l.emptyTip(l.wsWarpLicenseKey);
          }
          return null;
        },
      ),
    );
    final trimmed = key?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  Future<void> _registerWarp({String? license}) async {
    setState(() => _warpBusy = true);
    try {
      await ref
          .read(workspaceControllerProvider)
          .registerWarp(licenseKey: license);
      if (!mounted) return;
      dialogs.showBanner(
        context.appLocalizations.wsWarpRegistered,
        level: BannerLevel.info,
      );
    } catch (error) {
      if (!mounted) return;
      dialogs.showBanner(error.toString(), level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _warpBusy = false);
    }
  }

  Future<void> _registerWarpWithLicense() async {
    final key = await _promptLicenseKey();
    if (key == null || !mounted) return;
    await _registerWarp(license: key);
  }

  Future<void> _upgradeWarp(ManagedNode warpNode) async {
    final key = await _promptLicenseKey();
    if (key == null || !mounted) return;
    setState(() => _warpBusy = true);
    try {
      await ref
          .read(workspaceControllerProvider)
          .upgradeWarpLicense(warpNode, key);
      if (!mounted) return;
      dialogs.showBanner(
        context.appLocalizations.wsWarpPlusActive,
        level: BannerLevel.info,
      );
    } catch (error) {
      if (!mounted) return;
      dialogs.showBanner(error.toString(), level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _warpBusy = false);
    }
  }

  Future<void> _reregisterWarp(ManagedNode oldNode) async {
    setState(() => _warpBusy = true);
    try {
      await ref.read(workspaceControllerProvider).deleteWarpNode(oldNode);
      await ref.read(workspaceControllerProvider).registerWarp();
      if (!mounted) return;
      dialogs.showBanner(
        context.appLocalizations.wsWarpRegistered,
        level: BannerLevel.info,
      );
    } catch (error) {
      if (!mounted) return;
      dialogs.showBanner(error.toString(), level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _warpBusy = false);
    }
  }

  Future<void> _deleteWarp(ManagedNode warpNode) async {
    setState(() => _warpBusy = true);
    try {
      await ref.read(workspaceControllerProvider).deleteWarpNode(warpNode);
    } finally {
      if (mounted) setState(() => _warpBusy = false);
    }
  }

  void _openWireGuardEditor([ManagedNode? existing]) {
    unawaited(
      showFormSheet<void>(
        context: context,
        builder: (_) => NodeEditSheet(
          existing: existing,
          initialProtocol: 'wireguard',
          asMeshWireGuard: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider);
    final latencies = ref.watch(workspaceLatenciesProvider);
    final testing = ref.watch(workspaceTestingNodesProvider);
    final tailscale = ref.watch(tailscaleSettingProvider);
    final tailscalePhase = ref.watch(tailnetPhaseProvider);
    final warpNode = ws.meshNodes.where(isWarpNode).firstOrNull;
    final wgNodes = ws.meshNodes.where((n) => !isWarpNode(n)).toList();

    return ListView(
      padding: context.listInsets.page(
        top: 8,
        bottom: 16 + context.bottomInset,
      ),
      children: [
        _buildTailscaleSection(
          context,
          enabled: tailscale.enable,
          phaseLabel: tailscalePhase.label,
          isActiveExit: ws.selectedNodeId == tailscaleExitNodeId,
        ),
        _buildWarpSection(
          context,
          warpNode: warpNode,
          isActiveExit: warpNode != null && ws.selectedNodeId == warpNode.id,
          delayMs: warpNode != null ? latencies[warpNode.id] : null,
          isTesting: warpNode != null && testing.contains(warpNode.id),
        ),
        _buildWireGuardSection(
          context,
          wgNodes: wgNodes,
          selectedNodeId: ws.selectedNodeId,
          latencies: latencies,
          testing: testing,
        ),
      ],
    );
  }

  Widget _buildTailscaleSection(
    BuildContext context, {
    required bool enabled,
    required String phaseLabel,
    required bool isActiveExit,
  }) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    return generateSection(
      atTop: true,
      title: l.tailscale,
      footer: l.wsMeshTailscaleDesc,
      items: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.computer),
          title: Text(l.tailscale),
          trailing: TonalChip(
            label: phaseLabel,
            color: enabled ? cs.primaryContainer : cs.surfaceContainerHighest,
            foregroundColor: enabled
                ? cs.onPrimaryContainer
                : cs.onSurfaceVariant,
          ),
        ),
        ListItem.open(
          leading: const GlyphIcon(AppGlyphs.settings),
          title: Text(l.tailnetSettings),
          widget: const TailscaleView(),
        ),
        if (enabled)
          DecorationListItem(
            isSelected: isActiveExit,
            leading: const GlyphIcon(AppGlyphs.target),
            title: Text(isActiveExit ? l.wsActiveExit : l.wsUseAsExit),
            trailing: isActiveExit ? const SelectionCheck() : null,
            onPressed: isActiveExit
                ? null
                : () => unawaited(
                    ref
                        .read(workspaceControllerProvider)
                        .selectNodeAndSwitch(tailscaleExitNodeId),
                  ),
          ),
      ],
    );
  }

  Widget _buildWarpSection(
    BuildContext context, {
    required ManagedNode? warpNode,
    required bool isActiveExit,
    required int? delayMs,
    required bool isTesting,
  }) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final meta = warpNode?.warpMeta;

    return generateSection(
      title: l.wsMeshWarpTitle,
      footer: l.wsMeshWarpDesc,
      items: [
        if (warpNode == null) ...[
          ListItem(
            leading: const GlyphIcon(AppGlyphs.bolt),
            title: Text(l.wsWarpRegister),
            trailing: _warpBusy
                ? const ActivityIndicator(size: 16)
                : TonalButton(
                    label: l.wsWarpRegister,
                    onPressed: () => unawaited(_registerWarp()),
                  ),
          ),
          ListItem(
            leading: const GlyphIcon(AppGlyphs.vpn),
            title: Text('${l.wsWarpRegister} (${l.wsWarpLicenseKey})'),
            trailing: const GlyphIcon(AppGlyphs.chevronForward),
            onTap: _warpBusy
                ? null
                : () => unawaited(_registerWarpWithLicense()),
          ),
        ] else ...[
          DecorationListItem(
            isSelected: isActiveExit,
            leading: const GlyphIcon(AppGlyphs.vpn),
            title: Text(
              meta?.isPlus == true ? l.wsWarpPlusActive : l.wsWarpFreeActive,
            ),
            subtitle: Text(
              '${warpNode.endpointDisplay}'
              '${meta?.ipv4 != null ? ' · ${meta!.ipv4}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 8,
              children: [
                LatencyPill(
                  delayMs: delayMs,
                  testing: isTesting,
                  onTap: () => unawaited(
                    ref
                        .read(workspaceControllerProvider)
                        .testNodeLatency(warpNode.id),
                  ),
                ),
                if (isActiveExit) const SelectionCheck(),
              ],
            ),
            onPressed: isActiveExit
                ? null
                : () => unawaited(
                    ref
                        .read(workspaceControllerProvider)
                        .selectNodeAndSwitch(warpNode.id),
                  ),
          ),
          if (meta != null && !meta.isPlus)
            ListItem(
              leading: const GlyphIcon(AppGlyphs.edit),
              title: Text(l.wsWarpUpgrade),
              trailing: const GlyphIcon(AppGlyphs.chevronForward),
              onTap: _warpBusy ? null : () => unawaited(_upgradeWarp(warpNode)),
            ),
          ListItem(
            leading: const GlyphIcon(AppGlyphs.refresh),
            title: Text(l.wsWarpReregister),
            trailing: _warpBusy ? const ActivityIndicator(size: 16) : null,
            onTap: _warpBusy
                ? null
                : () => unawaited(_reregisterWarp(warpNode)),
          ),
          ListItem(
            leading: GlyphIcon(AppGlyphs.delete, color: cs.error),
            title: Text(l.wsWarpDeregister, style: TextStyle(color: cs.error)),
            onTap: _warpBusy ? null : () => unawaited(_deleteWarp(warpNode)),
          ),
        ],
      ],
    );
  }

  Widget _buildWireGuardSection(
    BuildContext context, {
    required List<ManagedNode> wgNodes,
    required String? selectedNodeId,
    required Map<String, int?> latencies,
    required Set<String> testing,
  }) {
    final l = context.appLocalizations;
    return generateSection(
      title: l.wsMeshWireGuardTitle,
      footer: l.wsMeshWireGuardDesc,
      last: true,
      actions: [
        IconButtonData(
          glyph: AppGlyphs.add,
          tooltip: l.wsAddWireGuard,
          onPressed: _openWireGuardEditor,
        ),
      ],
      items: [
        if (wgNodes.isEmpty)
          ListItem(
            leading: const GlyphIcon(AppGlyphs.addCircle),
            title: Text(l.wsAddWireGuard),
            onTap: _openWireGuardEditor,
          )
        else
          for (final node in wgNodes)
            ContextMenuRegion(
              menuItems: [
                PopupMenuItem(
                  glyph: AppGlyphs.bolt,
                  label: l.wsTestLatency,
                  onPressed: () => unawaited(
                    ref
                        .read(workspaceControllerProvider)
                        .testNodeLatency(node.id),
                  ),
                ),
                PopupMenuItem(
                  glyph: AppGlyphs.edit,
                  label: l.edit,
                  onPressed: () => _openWireGuardEditor(node),
                ),
                PopupMenuItem(
                  danger: true,
                  glyph: AppGlyphs.delete,
                  label: l.delete,
                  onPressed: () => ref
                      .read(workspaceProvider.notifier)
                      .deleteNodes({node.id}),
                ),
              ],
              child: DecorationListItem(
                isSelected: selectedNodeId == node.id,
                onPressed: () => unawaited(
                  ref
                      .read(workspaceControllerProvider)
                      .selectNodeAndSwitch(node.id),
                ),
                leading: hasFlagEmoji(node.name)
                    ? null
                    : NodeFlagBadge(name: node.name, size: 24),
                title: EmojiText(
                  node.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  node.endpointDisplay,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: 8,
                  children: [
                    LatencyPill(
                      delayMs: latencies[node.id],
                      testing: testing.contains(node.id),
                      onTap: () => unawaited(
                        ref
                            .read(workspaceControllerProvider)
                            .testNodeLatency(node.id),
                      ),
                    ),
                    if (selectedNodeId == node.id) const SelectionCheck(),
                    DetailButton(
                      glyph: AppGlyphs.edit,
                      tooltip: l.edit,
                      onPressed: () => _openWireGuardEditor(node),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
