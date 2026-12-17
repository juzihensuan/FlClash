import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/views/routing/custom_app_sheet.dart';
import 'package:fl_clash/views/routing/routing_pickers.dart';
import 'package:fl_clash/views/routing/routing_section.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AppRoutingView extends ConsumerStatefulWidget {
  const AppRoutingView({super.key});

  @override
  ConsumerState<AppRoutingView> createState() => _AppRoutingViewState();
}

class _AppRoutingViewState extends ConsumerState<AppRoutingView> {
  AppCategory? _selectedCategory;
  String _query = '';
  bool _compact = false;

  Future<void> _pickNodeFor(AppRoutingEntry app) async {
    final ws = ref.read(workspaceProvider);
    final tailscaleOn = ref.read(tailscaleSettingProvider).enable;
    final picked = await showNodePickerSheet(
      context,
      state: ws,
      currentNodeId: app.targetNodeId,
      tailscaleEnabled: tailscaleOn,
    );
    if (picked == null || !mounted) return;
    ref
        .read(workspaceProvider.notifier)
        .upsertAppEntry(
          app.copyWith(
            action: FlowRuleAction.proxy,
            targetNodeId: picked == followGlobalNodeSentinel ? null : picked,
            clearTargetNodeId: picked == followGlobalNodeSentinel,
          ),
        );
  }

  void _openAppDetails(AppRoutingEntry app) {
    unawaited(
      showFormSheet<void>(
        context: context,
        builder: (_) => _AppPolicySheet(appId: app.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final ws = ref.watch(workspaceProvider);

    var proxyCount = 0;
    var directCount = 0;
    var blockCount = 0;
    for (final e in ws.appEntries) {
      if (!e.enabled) continue;
      switch (e.action) {
        case FlowRuleAction.proxy:
          proxyCount++;
        case FlowRuleAction.direct:
          directCount++;
        case FlowRuleAction.block:
          blockCount++;
      }
    }

    final q = _query.trim().toLowerCase();
    final filtered = ws.appEntries.where((entry) {
      if (_selectedCategory != null && entry.category != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return entry.name.toLowerCase().contains(q) ||
          entry.processNames.any((p) => p.toLowerCase().contains(q)) ||
          entry.geositeTags.any((t) => t.toLowerCase().contains(q));
    }).toList();

    return Scaffold(
      title: l.wsAppRouting,
      searchState: AppBarSearchState(
        onSearch: (v) => setState(() => _query = v),
      ),
      iconActions: [
        IconButtonData(
          glyph: _compact ? AppGlyphs.dashboard : AppGlyphs.appsList,
          tooltip: _compact ? l.wsDensityComfortable : l.wsDensityCompact,
          onPressed: () => setState(() => _compact = !_compact),
        ),
      ],
      actions: [
        IconButton(
          tooltip: l.wsAddCustomApp,
          onPressed: () {
            unawaited(
              showFormSheet<void>(
                context: context,
                builder: (_) => const CustomAppSheet(),
              ),
            );
          },
          icon: const GlyphIcon(AppGlyphs.addCircle),
        ),
      ],
      header: _buildCategoryStrip(context, ws),
      body: Builder(
        builder: (context) => ListView(
          padding: context.listInsets.page(
            top: 8,
            bottom: 16 + context.bottomInset,
          ),
          children: [
            RoutingSection(
              atTop: true,
              items: [
                ListItem.toggle(
                  title: Text(l.wsAppRoutingMaster),
                  subtitle: Text(
                    l.wsPolicySummary(proxyCount, directCount, blockCount),
                  ),
                  value: ws.appRoutingEnabled,
                  onChanged: (v) => ref
                      .read(workspaceProvider.notifier)
                      .setAppRoutingEnabled(v),
                ),
              ],
            ),
            ..._buildCategorySections(context, ws, filtered),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildCategorySections(
    BuildContext context,
    WorkspaceState ws,
    List<AppRoutingEntry> filtered,
  ) {
    final l = context.appLocalizations;
    if (filtered.isEmpty) {
      return [
        RoutingSection(
          title: _selectedCategory == null
              ? l.wsCategoryAll
              : appCategoryLabel(l, _selectedCategory!),
          last: true,
          items: [ListItem(title: Text(l.nullTip(l.wsAppRouting)))],
        ),
      ];
    }
    if (_selectedCategory != null) {
      return [
        RoutingSection(
          title:
              '${appCategoryLabel(l, _selectedCategory!)} (${filtered.length})',
          last: true,
          items: [for (final app in filtered) _buildAppRow(context, ws, app)],
        ),
      ];
    }
    final groups = <({AppCategory category, List<AppRoutingEntry> items})>[];
    for (final cat in AppCategory.values) {
      final list = filtered.where((e) => e.category == cat).toList();
      if (list.isNotEmpty) {
        groups.add((category: cat, items: list));
      }
    }
    return [
      for (var i = 0; i < groups.length; i++)
        RoutingSection(
          title:
              '${appCategoryLabel(l, groups[i].category)} (${groups[i].items.length})',
          last: i == groups.length - 1,
          items: [
            for (final app in groups[i].items) _buildAppRow(context, ws, app),
          ],
        ),
    ];
  }

  Widget _buildCategoryStrip(BuildContext context, WorkspaceState ws) {
    final l = context.appLocalizations;
    final margin = context.listInsets.margin;
    int countFor(AppCategory cat) =>
        ws.appEntries.where((e) => e.category == cat).length;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: margin, vertical: 4),
        children: [
          Chip(
            label: '${l.wsCategoryAll} (${ws.appEntries.length})',
            selected: _selectedCategory == null,
            onPressed: () => setState(() => _selectedCategory = null),
          ),
          for (final cat in AppCategory.values) ...[
            const SizedBox(width: 8),
            Chip(
              label: '${appCategoryLabel(l, cat)} (${countFor(cat)})',
              selected: _selectedCategory == cat,
              onPressed: () => setState(() => _selectedCategory = cat),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAppRow(
    BuildContext context,
    WorkspaceState ws,
    AppRoutingEntry app,
  ) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final (chipBg, chipFg) = switch (app.action) {
      FlowRuleAction.proxy => (cs.primaryContainer, cs.onPrimaryContainer),
      FlowRuleAction.direct => (cs.success.withValues(alpha: 0.16), cs.success),
      FlowRuleAction.block => (cs.errorContainer, cs.onErrorContainer),
    };

    final targetNode =
        app.action == FlowRuleAction.proxy && app.targetNodeId != null
        ? ws.findNodeById(app.targetNodeId)
        : null;
    final targetDisplay =
        app.action == FlowRuleAction.proxy && app.targetNodeId != null
        ? targetNodeDisplayName(l, ws, app.targetNodeId)
        : null;

    final subtitleParts = <String>[
      appCategoryLabel(l, app.category),
      if (app.processNames.isNotEmpty)
        '${app.processNames.length} ${l.wsAppProcesses}',
    ];

    return ContextMenuRegion(
      menuItems: [
        for (final act in FlowRuleAction.values)
          PopupMenuItem(
            label: flowActionLabel(l, act),
            checked: app.action == act,
            onPressed: () => ref
                .read(workspaceProvider.notifier)
                .upsertAppEntry(app.copyWith(action: act, enabled: true)),
          ),
        PopupMenuItem(
          glyph: AppGlyphs.target,
          label: l.wsTargetNode,
          section: const PopupMenuSection(),
          onPressed: () => unawaited(_pickNodeFor(app)),
        ),
        if (!app.isBuiltin) ...[
          PopupMenuItem(
            glyph: AppGlyphs.edit,
            label: l.edit,
            section: const PopupMenuSection(),
            onPressed: () => unawaited(
              showFormSheet<void>(
                context: context,
                builder: (_) => CustomAppSheet(existing: app),
              ),
            ),
          ),
          PopupMenuItem(
            danger: true,
            glyph: AppGlyphs.delete,
            label: l.delete,
            onPressed: () =>
                ref.read(workspaceProvider.notifier).deleteAppEntry(app.id),
          ),
        ],
      ],
      child: DecorationListItem(
        onPressed: () => _openAppDetails(app),
        leading: SizedBox(
          width: 28,
          height: 28,
          child: Center(
            child: Text(app.emoji, style: AppTextStyle.title3.of(context)),
          ),
        ),
        title: Text(
          app.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.subheadline.of(context, emphasized: true),
        ),
        subtitle: _compact
            ? null
            : Text(
                subtitleParts.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 8,
          children: [
            if (app.enabled) ...[
              if (targetDisplay != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    spacing: 4,
                    children: [
                      if (targetNode != null && !hasFlagEmoji(targetNode.name))
                        NodeFlagBadge(name: targetNode.name, size: 15),
                      Flexible(
                        child: EmojiText(
                          targetDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              TonalChip(
                label: flowActionLabel(l, app.action),
                color: chipBg,
                foregroundColor: chipFg,
                onPressed: () => _openAppDetails(app),
              ),
            ],
            Switch(
              value: app.enabled,
              onChanged: (v) => ref
                  .read(workspaceProvider.notifier)
                  .upsertAppEntry(app.copyWith(enabled: v)),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppPolicySheet extends ConsumerWidget {
  const _AppPolicySheet({required this.appId});

  final String appId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final ws = ref.watch(workspaceProvider);
    final app = ws.appEntries.where((e) => e.id == appId).firstOrNull;
    if (app == null) {
      return Scaffold(title: l.wsAppRouting, body: const SizedBox.shrink());
    }

    return Scaffold(
      title: '${app.emoji} ${app.name}',
      actions: [
        if (!app.isBuiltin)
          IconButton(
            tooltip: l.edit,
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(
                showFormSheet<void>(
                  context: context,
                  builder: (_) => CustomAppSheet(existing: app),
                ),
              );
            },
            icon: const GlyphIcon(AppGlyphs.edit),
          ),
      ],
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          generateSection(
            title: l.wsAppPolicy,
            items: [
              ListItem.toggle(
                title: Text(l.enabled),
                value: app.enabled,
                onChanged: (v) => ref
                    .read(workspaceProvider.notifier)
                    .upsertAppEntry(app.copyWith(enabled: v)),
              ),
              ListItem<FlowRuleAction>.options(
                title: Text(l.wsAppPolicy),
                options: FlowRuleAction.values,
                value: app.action,
                textBuilder: (act) => flowActionLabel(l, act),
                onChanged: (act) => ref
                    .read(workspaceProvider.notifier)
                    .upsertAppEntry(app.copyWith(action: act)),
              ),
              if (app.action == FlowRuleAction.proxy)
                ListItem(
                  title: Text(l.wsTargetNode),
                  subtitle: () {
                    final label = targetNodeDisplayName(
                      l,
                      ws,
                      app.targetNodeId,
                    );
                    final node = app.targetNodeId == null
                        ? null
                        : ws.findNodeById(app.targetNodeId);
                    if (node == null) return Text(label);
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      spacing: 6,
                      children: [
                        if (!hasFlagEmoji(node.name))
                          NodeFlagBadge(name: node.name, size: 16),
                        Flexible(
                          child: EmojiText(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    );
                  }(),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward),
                  onTap: () async {
                    final tailscaleOn = ref
                        .read(tailscaleSettingProvider)
                        .enable;
                    final picked = await showNodePickerSheet(
                      context,
                      state: ws,
                      currentNodeId: app.targetNodeId,
                      tailscaleEnabled: tailscaleOn,
                    );
                    if (picked == null) return;
                    ref
                        .read(workspaceProvider.notifier)
                        .upsertAppEntry(
                          app.copyWith(
                            action: FlowRuleAction.proxy,
                            targetNodeId: picked == followGlobalNodeSentinel
                                ? null
                                : picked,
                            clearTargetNodeId:
                                picked == followGlobalNodeSentinel,
                          ),
                        );
                  },
                ),
            ],
          ),
          if (app.processNames.isNotEmpty ||
              app.geositeTags.isNotEmpty ||
              app.geoipTags.isNotEmpty)
            generateSection(
              title: l.wsAppDetails,
              last: app.isBuiltin,
              items: [
                if (app.processNames.isNotEmpty)
                  ListItem(
                    title: Text(l.wsAppProcesses),
                    subtitle: Text(app.processNames.join(', ')),
                  ),
                if (app.geositeTags.isNotEmpty)
                  ListItem(
                    title: Text(l.wsAppGeosite),
                    subtitle: Text(app.geositeTags.join(', ')),
                  ),
                if (app.geoipTags.isNotEmpty)
                  ListItem(
                    title: Text(l.wsAppGeoip),
                    subtitle: Text(app.geoipTags.join(', ')),
                  ),
              ],
            ),
          if (!app.isBuiltin)
            generateSection(
              last: true,
              items: [
                ListItem(
                  leading: GlyphIcon(AppGlyphs.delete, color: cs.error),
                  title: Text(l.delete, style: TextStyle(color: cs.error)),
                  onTap: () {
                    ref.read(workspaceProvider.notifier).deleteAppEntry(app.id);
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}
