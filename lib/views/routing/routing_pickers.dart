import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/services/process_enumerator.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

const followGlobalNodeSentinel = '__follow_global__';

String conditionTypeLabel(AppLocalizations l, FlowConditionType type) {
  return switch (type) {
    FlowConditionType.domain => l.wsCondDomain,
    FlowConditionType.domainSuffix => l.wsCondDomainSuffix,
    FlowConditionType.domainKeyword => l.wsCondDomainKeyword,
    FlowConditionType.domainRegex => l.wsCondDomainRegex,
    FlowConditionType.ipCidr => l.wsCondIpCidr,
    FlowConditionType.sourceIpCidr => l.wsCondSourceIpCidr,
    FlowConditionType.port => l.wsCondPort,
    FlowConditionType.sourcePort => l.wsCondSourcePort,
    FlowConditionType.processName => l.wsCondProcessName,
    FlowConditionType.processPath => l.wsCondProcessPath,
    FlowConditionType.geosite => l.wsCondGeosite,
    FlowConditionType.geoip => l.wsCondGeoip,
    FlowConditionType.ruleSet => l.wsCondRuleSet,
  };
}

String flowActionLabel(AppLocalizations l, FlowRuleAction action) {
  return switch (action) {
    FlowRuleAction.proxy => l.wsActionProxy,
    FlowRuleAction.direct => l.wsActionDirect,
    FlowRuleAction.block => l.wsActionBlock,
  };
}

String targetNodeDisplayName(
  AppLocalizations l,
  WorkspaceState ws,
  String? targetNodeId,
) {
  if (targetNodeId == null || targetNodeId.isEmpty) return l.wsFollowGlobal;
  if (targetNodeId == tailscaleExitNodeId) return l.tailscale;
  return ws.findNodeById(targetNodeId)?.name ?? l.wsFollowGlobal;
}

Future<String?> showNodePickerSheet(
  BuildContext context, {
  required WorkspaceState state,
  String? currentNodeId,
  bool tailscaleEnabled = false,
}) {
  return showSheet<String>(
    context: context,
    builder: (_) => _NodePickerSheet(
      state: state,
      currentNodeId: currentNodeId,
      tailscaleEnabled: tailscaleEnabled,
    ),
  );
}

class _NodePickerSheet extends StatefulWidget {
  const _NodePickerSheet({
    required this.state,
    required this.currentNodeId,
    required this.tailscaleEnabled,
  });

  final WorkspaceState state;
  final String? currentNodeId;
  final bool tailscaleEnabled;

  @override
  State<_NodePickerSheet> createState() => _NodePickerSheetState();
}

class _NodePickerSheetState extends State<_NodePickerSheet> {
  String _query = '';

  List<ManagedNode> _filter(List<ManagedNode> items) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items
        .where(
          (n) =>
              n.name.toLowerCase().contains(q) ||
              n.protocol.contains(q) ||
              n.server.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final ws = widget.state;
    final manual = _filter(ws.manualNodes);
    final mesh = _filter(ws.meshNodes);

    return Scaffold(
      title: l.wsTargetNode,
      searchState: AppBarSearchState(
        onSearch: (v) => setState(() => _query = v),
      ),
      body: Builder(
        builder: (context) => ListView(
          padding: context.listInsets.page().copyWith(
            top: context.sectionsTopPadding,
            bottom: 20 + context.bottomInset,
          ),
          children: [
            generateSection(
              items: [
                DecorationListItem(
                  isSelected: widget.currentNodeId == null,
                  leading: const GlyphIcon(AppGlyphs.proxies),
                  title: Text(l.wsFollowGlobal),
                  trailing: widget.currentNodeId == null
                      ? const SelectionCheck()
                      : null,
                  onPressed: () =>
                      Navigator.of(context).pop(followGlobalNodeSentinel),
                ),
                if (widget.tailscaleEnabled)
                  DecorationListItem(
                    isSelected: widget.currentNodeId == tailscaleExitNodeId,
                    leading: const GlyphIcon(AppGlyphs.computer),
                    title: Text(l.tailscale),
                    trailing: widget.currentNodeId == tailscaleExitNodeId
                        ? const SelectionCheck()
                        : null,
                    onPressed: () =>
                        Navigator.of(context).pop(tailscaleExitNodeId),
                  ),
              ],
            ),
            if (manual.isNotEmpty)
              generateSection(
                title: l.wsNodesManual,
                items: [for (final n in manual) _nodeTile(context, n)],
              ),
            if (mesh.isNotEmpty)
              generateSection(
                title: l.wsNodesMesh,
                items: [for (final n in mesh) _nodeTile(context, n)],
              ),
            for (final sub in ws.subscriptions)
              if (_filter(ws.nodesForSubscription(sub.id)) case final subNodes
                  when subNodes.isNotEmpty)
                generateSection(
                  title: sub.name,
                  items: [for (final n in subNodes) _nodeTile(context, n)],
                ),
          ],
        ),
      ),
    );
  }

  Widget _nodeTile(BuildContext context, ManagedNode node) {
    final selected = widget.currentNodeId == node.id;
    return DecorationListItem(
      isSelected: selected,
      onPressed: () => Navigator.of(context).pop(node.id),
      leading: hasFlagEmoji(node.name)
          ? null
          : NodeFlagBadge(name: node.name, size: 22),
      title: EmojiText(node.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${customProxyTypeLabel(node.protocol)} · ${node.endpointDisplay}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: selected ? const SelectionCheck() : null,
    );
  }
}

Future<SystemProcessInfo?> showProcessPickerSheet(BuildContext context) {
  return showSheet<SystemProcessInfo>(
    context: context,
    builder: (_) => const _ProcessPickerSheet(),
  );
}

class _ProcessPickerSheet extends StatefulWidget {
  const _ProcessPickerSheet();

  @override
  State<_ProcessPickerSheet> createState() => _ProcessPickerSheetState();
}

class _ProcessPickerSheetState extends State<_ProcessPickerSheet> {
  List<SystemProcessInfo> _items = const [];
  bool _loading = true;
  bool _hideSystem = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await listRunningProcesses();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final q = _query.trim().toLowerCase();
    final filtered = _items.where((p) {
      if (_hideSystem && p.isSystem) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          (p.path?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Scaffold(
      title: l.wsPickProcess,
      searchState: AppBarSearchState(
        onSearch: (v) => setState(() => _query = v),
      ),
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: l.update,
          isLoading: _loading,
          onPressed: _loading ? null : _load,
        ),
      ],
      body: _loading
          ? const Center(child: ActivityIndicator())
          : Builder(
              builder: (context) => CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: context.listInsets.page().copyWith(
                      top: context.sectionsTopPadding,
                      bottom: 8,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: generateSection(
                        items: [
                          ListItem.toggle(
                            title: Text(l.wsHideSystemProcesses),
                            value: _hideSystem,
                            onChanged: (v) => setState(() => _hideSystem = v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: context.listInsets.page(
                      top: 0,
                      bottom: 20 + context.bottomInset,
                    ),
                    sliver: generateSliverSection<SystemProcessInfo>(
                      atTop: true,
                      items: filtered,
                      itemBuilder: (proc) => DecorationListItem(
                        onPressed: () => Navigator.of(context).pop(proc),
                        title: Text(
                          proc.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: proc.path != null && proc.path!.isNotEmpty
                            ? Text(
                                proc.path!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: proc.count > 1
                            ? TonalChip(
                                label: '×${proc.count}',
                                color: cs.surfaceContainerHighest,
                                foregroundColor: cs.onSurfaceVariant,
                              )
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

Future<RuleResource?> showRuleResourcePickerSheet(
  BuildContext context,
  WorkspaceState state,
) {
  return showSheet<RuleResource>(
    context: context,
    builder: (_) => _RuleResourcePickerSheet(resources: state.ruleResources),
  );
}

class _RuleResourcePickerSheet extends StatefulWidget {
  const _RuleResourcePickerSheet({required this.resources});

  final List<RuleResource> resources;

  @override
  State<_RuleResourcePickerSheet> createState() =>
      _RuleResourcePickerSheetState();
}

class _RuleResourcePickerSheetState extends State<_RuleResourcePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final q = _query.trim().toLowerCase();
    final filtered = widget.resources.where((r) {
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) || r.id.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      title: l.wsPickResource,
      searchState: AppBarSearchState(
        onSearch: (v) => setState(() => _query = v),
      ),
      body: Builder(
        builder: (context) => CustomScrollView(
          slivers: [
            SliverPadding(
              padding: context.listInsets.page().copyWith(
                top: context.sectionsTopPadding,
                bottom: 20 + context.bottomInset,
              ),
              sliver: generateSliverSection<RuleResource>(
                items: filtered,
                itemBuilder: (res) => DecorationListItem(
                  onPressed: () => Navigator.of(context).pop(res),
                  title: Text(
                    res.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    res.normalizedTag,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: TonalChip(
                    label: res.category.name,
                    color: cs.secondaryContainer,
                    foregroundColor: cs.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
