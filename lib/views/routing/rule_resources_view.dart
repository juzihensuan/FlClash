import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/data/rule_resource_catalog.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/services/rule_resource_service.dart';
import 'package:fl_clash/features/workspace/workspace_controller.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/views/routing/routing_section.dart';
import 'package:fl_clash/views/routing/routing_table.dart';
import 'package:fl_clash/views/routing/rule_resource_sheets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _ResourceTab { all, builtin, external }

class RuleResourcesView extends ConsumerStatefulWidget {
  const RuleResourcesView({super.key});

  @override
  ConsumerState<RuleResourcesView> createState() => _RuleResourcesViewState();
}

class _RuleResourcesViewState extends ConsumerState<RuleResourcesView> {
  _ResourceTab _tab = _ResourceTab.all;
  String _query = '';
  String _dirPath = '';
  bool _updatingAll = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDirPath());
  }

  Future<void> _loadDirPath() async {
    final path = await ref
        .read(workspaceStorageProvider)
        .ruleResourcesDirPath();
    if (mounted) setState(() => _dirPath = path);
  }

  Future<void> _downloadOne(RuleResource resource) async {
    try {
      await ref
          .read(workspaceControllerProvider)
          .downloadRuleResource(resource);
      if (!mounted) return;
      dialogs.showBanner(
        '${resource.name}: ${context.appLocalizations.wsDownloadedStatus}',
        level: BannerLevel.info,
      );
    } catch (error) {
      if (!mounted) return;
      dialogs.showBanner(error.toString(), level: BannerLevel.error);
    }
  }

  Future<void> _updateAll(List<RuleResource> items) async {
    setState(() => _updatingAll = true);
    try {
      final ctrl = ref.read(workspaceControllerProvider);
      for (final item in items) {
        try {
          await ctrl.downloadRuleResource(item);
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _updatingAll = false);
    }
  }

  Future<void> _confirmDelete(
    RuleResource resource,
    List<RuleResourceRef> refs,
  ) async {
    final l = context.appLocalizations;
    final msg = refs.isEmpty
        ? resource.name
        : '${l.wsDeleteResourceInUse}\n${refs.map((r) => '• ${r.label}').join('\n')}';
    final ok = await dialogs.showMessage(
      title: l.delete,
      message: TextSpan(text: msg),
      confirmText: l.delete,
      destructive: true,
    );
    if (ok == true) {
      await ref
          .read(workspaceControllerProvider)
          .deleteExternalRuleResource(resource);
    }
  }

  List<RoutingTableColumn> _columns(BuildContext context, bool wide) {
    final l = context.appLocalizations;
    if (!wide) {
      return [
        RoutingTableColumn(label: l.name),
        RoutingTableColumn(label: l.wsColCategory, width: 96),
        RoutingTableColumn(
          label: l.wsColActions,
          width: 72,
          alignment: AlignmentDirectional.centerEnd,
        ),
      ];
    }
    return [
      RoutingTableColumn(label: l.name),
      RoutingTableColumn(label: l.wsColCategory, width: 104),
      RoutingTableColumn(
        label: l.wsColSize,
        width: 76,
        alignment: AlignmentDirectional.centerEnd,
      ),
      RoutingTableColumn(label: l.wsColUpdatedAt, width: 120),
      RoutingTableColumn(
        label: l.wsColReferences,
        width: 112,
        alignment: AlignmentDirectional.centerEnd,
      ),
      RoutingTableColumn(
        label: l.wsColActions,
        width: 72,
        alignment: AlignmentDirectional.centerEnd,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final ws = ref.watch(workspaceProvider);
    final progressMap = ref.watch(workspaceResourceProgressProvider);

    final q = _query.trim().toLowerCase();
    final filtered = ws.ruleResources.where((r) {
      if (_tab == _ResourceTab.builtin && !r.isBuiltin) return false;
      if (_tab == _ResourceTab.external && r.isBuiltin) return false;
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.normalizedTag.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      title: l.wsRuleResources,
      searchState: AppBarSearchState(
        onSearch: (v) => setState(() => _query = v),
      ),
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.sync,
          tooltip: l.wsUpdateAll,
          isLoading: _updatingAll,
          onPressed: _updatingAll || filtered.isEmpty
              ? null
              : () => unawaited(_updateAll(filtered)),
        ),
      ],
      actions: [_buildAddMenu(context)],
      header: _buildFilterTabs(context, ws),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 660;
          return ListView(
            padding: context.listInsets.page(
              top: 8,
              bottom: 16 + context.bottomInset,
            ),
            children: [
              _buildSettingsSection(context, ws),
              ..._buildResourceSections(
                context,
                ws,
                filtered,
                progressMap,
                wide: wide,
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildResourceSections(
    BuildContext context,
    WorkspaceState ws,
    List<RuleResource> filtered,
    Map<String, RuleResourceDownloadProgress> progressMap, {
    required bool wide,
  }) {
    final l = context.appLocalizations;
    if (filtered.isEmpty) {
      return [
        RoutingSection(
          title: l.wsRuleResources,
          last: true,
          items: [ListItem(title: Text(l.nullTip(l.wsRuleResources)))],
        ),
      ];
    }
    final cols = _columns(context, wide);
    Widget buildGroup(String title, List<RuleResource> list, bool last) {
      return RoutingTableSection(
        title: title,
        last: last,
        columns: cols,
        rows: [
          for (final res in list)
            _buildResourceRow(
              context,
              ws,
              res,
              progressMap[res.id],
              columns: cols,
              wide: wide,
            ),
        ],
      );
    }

    if (_tab == _ResourceTab.all) {
      final builtin = filtered.where((r) => r.isBuiltin).toList();
      final external = filtered.where((r) => !r.isBuiltin).toList();
      return [
        if (builtin.isNotEmpty)
          buildGroup(
            '${l.wsTabBuiltin} (${builtin.length})',
            builtin,
            external.isEmpty,
          ),
        if (external.isNotEmpty)
          buildGroup('${l.wsTabExternal} (${external.length})', external, true),
      ];
    }
    final sectionTitle = _tab == _ResourceTab.builtin
        ? '${l.wsTabBuiltin} (${filtered.length})'
        : '${l.wsTabExternal} (${filtered.length})';
    return [buildGroup(sectionTitle, filtered, true)];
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
            glyph: AppGlyphs.resources,
            label: l.wsAddFromCatalog,
            onPressed: () {
              unawaited(
                showSheet<void>(
                  context: context,
                  builder: (_) => const RuleResourceCatalogSheet(),
                ),
              );
            },
          ),
          PopupMenuItem(
            glyph: AppGlyphs.link,
            label: l.wsAddCustomUrl,
            onPressed: () {
              unawaited(
                showFormSheet<void>(
                  context: context,
                  builder: (_) => const AddCustomRuleResourceSheet(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTabs(BuildContext context, WorkspaceState ws) {
    final l = context.appLocalizations;
    final margin = context.listInsets.margin;
    final builtinCount = ws.ruleResources.where((r) => r.isBuiltin).length;
    final externalCount = ws.ruleResources.length - builtinCount;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: margin, vertical: 4),
        children: [
          Chip(
            label: '${l.wsTabAll} (${ws.ruleResources.length})',
            selected: _tab == _ResourceTab.all,
            onPressed: () => setState(() => _tab = _ResourceTab.all),
          ),
          const SizedBox(width: 8),
          Chip(
            label: '${l.wsTabBuiltin} ($builtinCount)',
            selected: _tab == _ResourceTab.builtin,
            onPressed: () => setState(() => _tab = _ResourceTab.builtin),
          ),
          const SizedBox(width: 8),
          Chip(
            label: '${l.wsTabExternal} ($externalCount)',
            selected: _tab == _ResourceTab.external,
            onPressed: () => setState(() => _tab = _ResourceTab.external),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsSection(BuildContext context, WorkspaceState ws) {
    final l = context.appLocalizations;
    final mirrorOptions = <String>[
      '',
      ...githubMirrorPresets,
      if (ws.githubMirror.isNotEmpty &&
          !githubMirrorPresets.contains(ws.githubMirror))
        ws.githubMirror,
    ];

    String mirrorLabel(String value) {
      if (value.isEmpty) return l.wsGithubMirrorDirect;
      final host = Uri.tryParse(value)?.host;
      return (host != null && host.isNotEmpty) ? host : value;
    }

    return RoutingSection(
      atTop: true,
      title: l.wsResourceSettings,
      items: [
        ListItem<String>.options(
          title: Text(l.wsGithubMirror),
          options: mirrorOptions,
          value: ws.githubMirror,
          textBuilder: mirrorLabel,
          onChanged: (v) =>
              ref.read(workspaceProvider.notifier).setGithubMirror(v),
        ),
        ListItem.input(
          title: Text(l.wsGithubMirrorCustom),
          subtitle: Text(
            ws.githubMirror.isEmpty ? l.wsGithubMirrorDirect : ws.githubMirror,
          ),
          dialogTitle: l.wsGithubMirror,
          value: ws.githubMirror,
          hintText: 'https://gh-proxy.org/',
          resetValue: '',
          keyboardType: TextInputType.url,
          onChanged: (value) {
            if (value == null) return;
            ref.read(workspaceProvider.notifier).setGithubMirror(value);
          },
        ),
        ListItem<int>.options(
          title: Text(l.wsAutoUpdateSchedule),
          options: ruleResourceAutoUpdateHourOptions,
          value: ws.ruleResourceAutoUpdateHours,
          textBuilder: (h) => h == 0 ? l.wsAutoUpdateOff : l.wsEveryHours(h),
          onChanged: (h) => ref
              .read(workspaceProvider.notifier)
              .setRuleResourceAutoUpdateHours(h),
        ),
      ],
    );
  }

  Widget _buildResourceRow(
    BuildContext context,
    WorkspaceState ws,
    RuleResource res,
    RuleResourceDownloadProgress? progress, {
    required List<RoutingTableColumn> columns,
    required bool wide,
  }) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final refs = enumerateResourceRefs(res.id, ws);
    final hasFile =
        _dirPath.isNotEmpty &&
        ruleResourceService.hasDownloadedFile(res, _dirPath);
    final downloading = progress != null && !progress.done;

    final sizeLabel = hasFile && res.size > 0 ? formatByteSize(res.size) : '—';
    final updatedLabel = res.downloadedAt != null
        ? formatIsoShort(res.downloadedAt)
        : res.isBuiltin
        ? l.wsBuiltinOfflineReady
        : l.wsNotDownloadedStatus;
    final refLabel = refs.isNotEmpty
        ? l.wsReferencedByCount(refs.length)
        : res.isBuiltin
        ? l.wsRefBuiltin
        : l.wsRefNone;

    final (catLabel, catBg, catFg) = switch (res.category) {
      RuleResourceCategory.geosite => (
        'GeoSite',
        cs.primaryContainer,
        cs.onPrimaryContainer,
      ),
      RuleResourceCategory.geositeLite => (
        'GeoSite Lite',
        cs.primaryContainer,
        cs.onPrimaryContainer,
      ),
      RuleResourceCategory.geoip => (
        'GeoIP',
        cs.success.withValues(alpha: 0.16),
        cs.success,
      ),
      RuleResourceCategory.geoipLite => (
        'GeoIP Lite',
        cs.success.withValues(alpha: 0.16),
        cs.success,
      ),
      RuleResourceCategory.custom => (
        l.wsCategoryCustom,
        cs.secondaryContainer,
        cs.onSecondaryContainer,
      ),
    };

    final nameCell = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 6,
          children: [
            Flexible(
              child: Text(
                res.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
            ),
            if (res.isBuiltin)
              TonalChip(
                label: l.wsTabBuiltin,
                color: cs.surfaceContainerHighest,
                foregroundColor: cs.onSurfaceVariant,
              ),
          ],
        ),
        if (!wide)
          Text(
            '$sizeLabel · $updatedLabel · $refLabel',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        if (downloading) LinearProgressIndicator(value: progress.fraction),
        if (res.lastError != null && res.lastError!.isNotEmpty)
          Text(
            res.lastError!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.error),
          ),
      ],
    );

    final categoryCell = TonalChip(
      label: catLabel,
      color: catBg,
      foregroundColor: catFg,
    );

    final actionsCell = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 4,
      children: [
        if (downloading)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: ActivityIndicator(size: 16),
          )
        else
          RoutingTableActionButton(
            glyph: AppGlyphs.refresh,
            tooltip: l.wsDownloadNow,
            onPressed: () => unawaited(_downloadOne(res)),
          ),
        if (res.isBuiltin && hasFile)
          RoutingTableActionButton(
            glyph: AppGlyphs.reset,
            tooltip: l.wsResetToBuiltin,
            onPressed: downloading
                ? null
                : () => unawaited(
                    ref
                        .read(workspaceControllerProvider)
                        .resetBuiltinRuleResource(res),
                  ),
          )
        else if (!res.isBuiltin)
          RoutingTableActionButton(
            glyph: AppGlyphs.delete,
            tooltip: l.delete,
            onPressed: downloading
                ? null
                : () => unawaited(_confirmDelete(res, refs)),
          ),
      ],
    );

    final cells = <Widget>[
      nameCell,
      categoryCell,
      if (wide) ...[
        Text(
          sizeLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.footnote
              .of(context)
              .toTabular
              .copyWith(color: cs.onSurfaceVariant),
        ),
        Text(
          updatedLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: cs.onSurfaceVariant),
        ),
        refs.isNotEmpty
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(
                  showResourceRefsAlert(context, resource: res, refs: refs),
                ),
                child: Text(
                  refLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: cs.primary),
                ),
              )
            : Text(
                refLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
      ],
      actionsCell,
    ];

    return ContextMenuRegion(
      menuItems: [
        PopupMenuItem(
          glyph: AppGlyphs.cloudDownload,
          label: l.wsDownloadNow,
          onPressed: downloading ? null : () => unawaited(_downloadOne(res)),
        ),
        if (refs.isNotEmpty)
          PopupMenuItem(
            glyph: AppGlyphs.info,
            label: l.wsReferencedByCount(refs.length),
            onPressed: () => unawaited(
              showResourceRefsAlert(context, resource: res, refs: refs),
            ),
          ),
        if (res.isBuiltin && hasFile)
          PopupMenuItem(
            glyph: AppGlyphs.reset,
            label: l.wsResetToBuiltin,
            section: const PopupMenuSection(),
            onPressed: downloading
                ? null
                : () => unawaited(
                    ref
                        .read(workspaceControllerProvider)
                        .resetBuiltinRuleResource(res),
                  ),
          ),
        if (!res.isBuiltin)
          PopupMenuItem(
            danger: true,
            glyph: AppGlyphs.delete,
            label: l.delete,
            section: const PopupMenuSection(),
            onPressed: downloading
                ? null
                : () => unawaited(_confirmDelete(res, refs)),
          ),
      ],
      child: RoutingTableRow(
        columns: columns,
        cells: cells,
        onPressed: refs.isNotEmpty
            ? () => unawaited(
                showResourceRefsAlert(context, resource: res, refs: refs),
              )
            : null,
      ),
    );
  }
}
