import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/parsers/share_link_parser.dart';
import 'package:fl_clash/features/workspace/workspace_controller.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/latency_test_url.dart';
import 'package:fl_clash/views/nodes/local_import_sheet.dart';
import 'package:fl_clash/views/nodes/mesh_tab.dart';
import 'package:fl_clash/views/nodes/node_card.dart';
import 'package:fl_clash/views/nodes/node_edit_fields.dart';
import 'package:fl_clash/views/nodes/node_edit_sheet.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/views/nodes/subscription_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _manualTabKey = '__manual__';
const _meshTabKey = '__mesh__';

class NodesView extends ConsumerStatefulWidget {
  const NodesView({super.key});

  @override
  ConsumerState<NodesView> createState() => _NodesViewState();
}

class _NodesViewState extends ConsumerState<NodesView> {
  String _activeTab = _manualTabKey;
  String _query = '';
  bool _multiSelect = false;
  final Set<String> _checkedIds = {};
  final Set<String> _refreshingSubs = {};

  List<ManagedNode> _visibleNodes(
    WorkspaceState ws,
    Map<String, int?> latencies,
  ) {
    List<ManagedNode> list;
    if (_activeTab == _manualTabKey) {
      list = ws.manualNodes;
    } else if (_activeTab == _meshTabKey) {
      list = ws.meshNodes;
    } else {
      list = ws.nodesForSubscription(_activeTab);
    }

    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where(
            (n) =>
                n.name.toLowerCase().contains(q) ||
                n.protocol.contains(q) ||
                n.server.toLowerCase().contains(q),
          )
          .toList();
    }

    switch (ws.nodeSortMode) {
      case NodeSortMode.defaultOrder:
        return list;
      case NodeSortMode.name:
        return [
          ...list,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case NodeSortMode.latency:
        return [...list]..sort((a, b) {
          final da = latencies[a.id];
          final db = latencies[b.id];
          final ra = (da == null || da < 0) ? 999999 : da;
          final rb = (db == null || db < 0) ? 999999 : db;
          return ra.compareTo(rb);
        });
    }
  }

  Future<void> _copyShareLinks(List<ManagedNode> nodes) async {
    final links = nodes
        .map(encodeManagedNodeShareLink)
        .whereType<String>()
        .toList();
    if (links.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: links.join('\n')));
    if (!mounted) return;
    dialogs.showBanner(
      context.appLocalizations.wsCopiedShareLinks,
      level: BannerLevel.info,
    );
  }

  Future<void> _refreshSub(NodeSubscription sub) async {
    setState(() => _refreshingSubs.add(sub.id));
    try {
      final result = await ref
          .read(workspaceControllerProvider)
          .refreshSubscription(sub);
      if (!mounted) return;
      final l = context.appLocalizations;
      dialogs.showBanner(
        result.notModified
            ? l.wsSubscriptionNotModified
            : l.wsSubscriptionUpdated(result.nodes.length),
        level: BannerLevel.info,
      );
    } catch (error) {
      if (!mounted) return;
      dialogs.showBanner(error.toString(), level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _refreshingSubs.remove(sub.id));
    }
  }

  void _openAddNode() {
    unawaited(
      showFormSheet<void>(
        context: context,
        builder: (_) => const NodeEditSheet(),
      ),
    );
  }

  void _openAddSubscription() {
    unawaited(
      showFormSheet<void>(
        context: context,
        builder: (_) => const SubscriptionEditSheet(),
      ),
    );
  }

  void _openLocalImport([String? initialText]) {
    unawaited(
      showFormSheet<void>(
        context: context,
        builder: (_) => LocalImportSheet(initialText: initialText),
      ),
    );
  }

  Future<void> _openQrScan() async {
    final scanned = await BaseNavigator.push<String>(context, const ScanPage());
    if (scanned == null || scanned.trim().isEmpty || !mounted) return;
    final trimmed = scanned.trim();
    if (trimmed.isUrl) {
      try {
        final sub = await ref
            .read(workspaceControllerProvider)
            .addAndFetchSubscription(name: '', url: trimmed);
        if (!mounted) return;
        final count = ref
            .read(workspaceProvider)
            .nodesForSubscription(sub.id)
            .length;
        dialogs.showBanner(
          context.appLocalizations.wsSubscriptionUpdated(count),
          level: BannerLevel.info,
        );
      } catch (error) {
        if (!mounted) return;
        dialogs.showBanner(error.toString(), level: BannerLevel.error);
      }
      return;
    }
    _openLocalImport(trimmed);
  }

  List<PopupMenuItem> _buildMenuItems(
    BuildContext context,
    WorkspaceState ws, {
    required bool isMeshTab,
  }) {
    final l = context.appLocalizations;
    return [
      if (!isMeshTab) ...[
        PopupMenuItem(
          glyph: AppGlyphs.dashboard,
          label: l.style,
          subItems: [
            PopupMenuItem(
              label: l.wsViewCard,
              checked: ws.nodeViewMode == NodeViewMode.card,
              onPressed: () => ref
                  .read(workspaceProvider.notifier)
                  .setNodeViewMode(NodeViewMode.card),
            ),
            PopupMenuItem(
              label: l.wsViewList,
              checked: ws.nodeViewMode == NodeViewMode.list,
              onPressed: () => ref
                  .read(workspaceProvider.notifier)
                  .setNodeViewMode(NodeViewMode.list),
            ),
          ],
        ),
        PopupMenuItem(
          glyph: AppGlyphs.sort,
          label: l.sort,
          subItems: [
            PopupMenuItem(
              label: l.wsSortDefault,
              checked: ws.nodeSortMode == NodeSortMode.defaultOrder,
              onPressed: () => ref
                  .read(workspaceProvider.notifier)
                  .setNodeSortMode(NodeSortMode.defaultOrder),
            ),
            PopupMenuItem(
              label: l.wsSortLatency,
              checked: ws.nodeSortMode == NodeSortMode.latency,
              onPressed: () => ref
                  .read(workspaceProvider.notifier)
                  .setNodeSortMode(NodeSortMode.latency),
            ),
            PopupMenuItem(
              label: l.wsSortName,
              checked: ws.nodeSortMode == NodeSortMode.name,
              onPressed: () => ref
                  .read(workspaceProvider.notifier)
                  .setNodeSortMode(NodeSortMode.name),
            ),
          ],
        ),
      ],
      PopupMenuItem(
        glyph: AppGlyphs.speed,
        label: l.wsLatencyTestUrl,
        section: isMeshTab ? null : const PopupMenuSection(),
        onPressed: () => unawaited(
          showSheet<void>(
            context: context,
            builder: (_) => const LatencyTestUrlView(),
          ),
        ),
      ),
      if (!isMeshTab)
        PopupMenuItem(
          glyph: _multiSelect ? AppGlyphs.deselect : AppGlyphs.selectAll,
          label: l.wsMultiSelect,
          checked: _multiSelect,
          onPressed: () => setState(() {
            _multiSelect = !_multiSelect;
            _checkedIds.clear();
          }),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final ws = ref.watch(workspaceProvider);
    final pending = ref.watch(workspacePendingChangesProvider);
    final latencies = ref.watch(workspaceLatenciesProvider);
    final testing = ref.watch(workspaceTestingNodesProvider);

    if (_activeTab != _manualTabKey &&
        _activeTab != _meshTabKey &&
        ws.findSubscriptionById(_activeTab) == null) {
      _activeTab = _manualTabKey;
    }
    final activeSub = ws.findSubscriptionById(_activeTab);
    final isMeshTab = _activeTab == _meshTabKey;
    final visible = _visibleNodes(ws, latencies);
    final isAnyTesting =
        !isMeshTab && visible.any((n) => testing.contains(n.id));

    return Scaffold(
      title: l.nodes,
      searchState: isMeshTab
          ? null
          : AppBarSearchState(onSearch: (v) => setState(() => _query = v)),
      primaryAction: isMeshTab
          ? null
          : IconButtonData(
              glyph: AppGlyphs.bolt,
              tooltip: l.wsTestAllLatency,
              isLoading: isAnyTesting,
              onPressed: visible.isEmpty
                  ? null
                  : () => unawaited(
                      ref
                          .read(workspaceControllerProvider)
                          .testNodesLatency(visible.map((e) => e.id).toList()),
                    ),
            ),
      actions: [_buildAddMenu(context)],
      menuItems: _buildMenuItems(context, ws, isMeshTab: isMeshTab),
      header: _buildGroupTabs(context, ws),
      body: Builder(
        builder: (context) {
          final bottomInset = context.bottomInset;
          return Column(
            children: [
              if (pending)
                PendingChangesBanner(
                  onApply: () => unawaited(
                    ref.read(workspaceControllerProvider).applyPendingNow(),
                  ),
                ),
              if (_multiSelect && !isMeshTab)
                _buildMultiSelectBar(context, visible),
              Expanded(
                child: isMeshTab
                    ? const MeshTabView()
                    : _buildNodesBody(
                        context,
                        ws: ws,
                        activeSub: activeSub,
                        visible: visible,
                        latencies: latencies,
                        testing: testing,
                        bottomInset: bottomInset,
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAddMenu(BuildContext context) {
    final l = context.appLocalizations;
    return PopupAnchor(
      targetBuilder: (open) => IconButton(
        tooltip: l.add,
        onPressed: open,
        icon: const GlyphIcon(AppGlyphs.addCircle),
      ),
      popupBuilder: (_) => PopupMenu(
        items: [
          PopupMenuItem(
            glyph: AppGlyphs.add,
            label: l.wsAddNode,
            onPressed: _openAddNode,
          ),
          PopupMenuItem(
            glyph: AppGlyphs.cloudDownload,
            label: l.wsAddSubscription,
            onPressed: _openAddSubscription,
          ),
          PopupMenuItem(
            glyph: AppGlyphs.importFile,
            label: l.wsLocalImport,
            onPressed: _openLocalImport,
          ),
          if (system.isMobile)
            PopupMenuItem(
              glyph: AppGlyphs.qrCode,
              label: l.qrcode,
              onPressed: () => unawaited(_openQrScan()),
            ),
        ],
      ),
    );
  }

  Widget _buildGroupTabs(BuildContext context, WorkspaceState ws) {
    final l = context.appLocalizations;
    final margin = context.listInsets.margin;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: margin, vertical: 4),
        children: [
          Chip(
            label: '${l.wsNodesManual} (${ws.manualNodes.length})',
            selected: _activeTab == _manualTabKey,
            onPressed: () => setState(() {
              _activeTab = _manualTabKey;
              _checkedIds.clear();
            }),
          ),
          const SizedBox(width: 8),
          Chip(
            label: '${l.wsNodesMesh} (${ws.meshNodes.length})',
            selected: _activeTab == _meshTabKey,
            onPressed: () => setState(() {
              _activeTab = _meshTabKey;
              _checkedIds.clear();
            }),
          ),
          for (final sub in ws.subscriptions) ...[
            const SizedBox(width: 8),
            Chip(
              label: '${sub.name} (${ws.nodesForSubscription(sub.id).length})',
              selected: _activeTab == sub.id,
              onPressed: () => setState(() {
                _activeTab = sub.id;
                _checkedIds.clear();
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMultiSelectBar(BuildContext context, List<ManagedNode> visible) {
    final l = context.appLocalizations;
    final selectedNodes = visible
        .where((n) => _checkedIds.contains(n.id))
        .toList();
    final deletableIds = selectedNodes
        .where((n) => n.isManual || n.isMesh)
        .map((n) => n.id)
        .toSet();

    return Padding(
      padding: context.listInsets.page(top: 6, bottom: 4),
      child: generateSection(
        atTop: true,
        items: [
          ListItem(
            title: Text(l.wsSelectedCount(_checkedIds.length)),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  TonalButton(
                    label: l.selectAll,
                    onPressed: () {
                      setState(() {
                        if (_checkedIds.length == visible.length) {
                          _checkedIds.clear();
                        } else {
                          _checkedIds
                            ..clear()
                            ..addAll(visible.map((e) => e.id));
                        }
                      });
                    },
                  ),
                  TonalButton(
                    label: l.wsBatchCopyLinks,
                    onPressed: selectedNodes.isEmpty
                        ? null
                        : () => unawaited(_copyShareLinks(selectedNodes)),
                  ),
                  if (deletableIds.isNotEmpty)
                    TonalButton(
                      label: l.wsBatchDelete,
                      onPressed: () {
                        ref
                            .read(workspaceProvider.notifier)
                            .deleteNodes(deletableIds);
                        setState(() {
                          _checkedIds.clear();
                          _multiSelect = false;
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNodesBody(
    BuildContext context, {
    required WorkspaceState ws,
    required NodeSubscription? activeSub,
    required List<ManagedNode> visible,
    required Map<String, int?> latencies,
    required Set<String> testing,
    required double bottomInset,
  }) {
    final l = context.appLocalizations;
    final header = activeSub == null
        ? null
        : SubscriptionHeaderCard(
            subscription: activeSub,
            nodeCount: ws.nodesForSubscription(activeSub.id).length,
            refreshing: _refreshingSubs.contains(activeSub.id),
            onRefresh: () => unawaited(_refreshSub(activeSub)),
            onEdit: () {
              unawaited(
                showFormSheet<void>(
                  context: context,
                  builder: (_) => SubscriptionEditSheet(existing: activeSub),
                ),
              );
            },
            onDelete: () async {
              final ok = await dialogs.showMessage(
                title: l.delete,
                message: TextSpan(text: activeSub.name),
                confirmText: l.delete,
                destructive: true,
              );
              if (ok == true) {
                ref
                    .read(workspaceProvider.notifier)
                    .deleteSubscription(activeSub.id);
              }
            },
          );

    if (visible.isEmpty) {
      return ListView(
        padding: EdgeInsets.only(bottom: 16 + bottomInset),
        children: [
          ?header,
          Padding(
            padding: context.listInsets.page(top: 12, bottom: 16),
            child: generateSection(
              atTop: true,
              items: [
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.proxies),
                  title: Text(l.wsNoNodesYet),
                  subtitle: Text(l.wsNoNodesDesc),
                ),
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.add),
                  title: Text(l.wsAddNode),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward),
                  onTap: _openAddNode,
                ),
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.cloudDownload),
                  title: Text(l.wsAddSubscription),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward),
                  onTap: _openAddSubscription,
                ),
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.importFile),
                  title: Text(l.wsLocalImport),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward),
                  onTap: _openLocalImport,
                ),
              ],
            ),
          ),
        ],
      );
    }

    NodeActions actionsFor(ManagedNode node) {
      return NodeActions(
        onSelect: () => unawaited(
          ref.read(workspaceControllerProvider).selectNodeAndSwitch(node.id),
        ),
        onTestLatency: () => unawaited(
          ref.read(workspaceControllerProvider).testNodeLatency(node.id),
        ),
        onCopyShareLink: () => unawaited(_copyShareLinks([node])),
        onCloneToManual: () {
          ref.read(workspaceProvider.notifier).cloneNodeToManual(node);
        },
        onEdit: () {
          unawaited(
            showFormSheet<void>(
              context: context,
              builder: (_) => NodeEditSheet(existing: node),
            ),
          );
        },
        onDelete: () {
          ref.read(workspaceProvider.notifier).deleteNodes({node.id});
        },
        onToggleMultiSelect: () {
          setState(() {
            if (_checkedIds.contains(node.id)) {
              _checkedIds.remove(node.id);
            } else {
              _checkedIds.add(node.id);
            }
          });
        },
      );
    }

    if (ws.nodeViewMode == NodeViewMode.list) {
      return CustomScrollView(
        slivers: [
          if (header != null) SliverToBoxAdapter(child: header),
          SliverPadding(
            padding: context.listInsets.page(
              top: header == null ? 8 : 0,
              bottom: 16 + bottomInset,
            ),
            sliver: generateSliverSection<ManagedNode>(
              atTop: true,
              items: visible,
              itemBuilder: (node) => NodeRow(
                node: node,
                isActive: ws.selectedNodeId == node.id,
                delayMs: latencies[node.id],
                testing: testing.contains(node.id),
                multiSelectMode: _multiSelect,
                isChecked: _checkedIds.contains(node.id),
                detourName: describeDetourName(ws.nodes, node.detourId),
                actions: actionsFor(node),
              ),
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = (constraints.maxWidth / 260).floor().clamp(1, 4);
        final margin = context.listInsets.margin;
        return CustomScrollView(
          slivers: [
            if (header != null) SliverToBoxAdapter(child: header),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                margin,
                header == null ? 8 : 0,
                margin,
                16 + bottomInset,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  mainAxisExtent: 98,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final node = visible[index];
                  return NodeCard(
                    node: node,
                    isActive: ws.selectedNodeId == node.id,
                    delayMs: latencies[node.id],
                    testing: testing.contains(node.id),
                    multiSelectMode: _multiSelect,
                    isChecked: _checkedIds.contains(node.id),
                    detourName: describeDetourName(ws.nodes, node.detourId),
                    actions: actionsFor(node),
                  );
                }, childCount: visible.length),
              ),
            ),
          ],
        );
      },
    );
  }
}
