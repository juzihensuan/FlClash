import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/services/rule_resource_service.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/views/routing/routing_pickers.dart';
import 'package:fl_clash/views/routing/routing_section.dart';
import 'package:fl_clash/views/routing/routing_table.dart';
import 'package:fl_clash/views/routing/rule_edit_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RulesView extends ConsumerStatefulWidget {
  const RulesView({super.key});

  @override
  ConsumerState<RulesView> createState() => _RulesViewState();
}

class _RulesViewState extends ConsumerState<RulesView> {
  FlowRuleAction? _filterAction;
  String _query = '';
  bool _reordering = false;
  List<FlowRule> _draftOrder = [];
  String _ruleResourcesDir = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadResourcesDir());
  }

  Future<void> _loadResourcesDir() async {
    final dir = await ref.read(workspaceStorageProvider).ruleResourcesDirPath();
    if (mounted) setState(() => _ruleResourcesDir = dir);
  }

  void _enterReorderMode(List<FlowRule> current) {
    setState(() {
      _reordering = true;
      _draftOrder = List<FlowRule>.from(current);
    });
  }

  void _saveOrder() {
    ref.read(workspaceProvider.notifier).reorderRules(_draftOrder);
    setState(() {
      _reordering = false;
      _draftOrder = [];
    });
  }

  void _moveDraft(int from, int to) {
    if (to < 0 || to >= _draftOrder.length || from == to) return;
    setState(() {
      final item = _draftOrder.removeAt(from);
      _draftOrder.insert(to, item);
    });
  }

  void _openRuleSheet([FlowRule? existing]) {
    unawaited(
      showFormSheet<void>(
        context: context,
        builder: (_) => RuleEditSheet(existing: existing),
      ),
    );
  }

  String _regionLabel(AppLocalizations l, RegionId region) {
    return switch (region) {
      RegionId.cn => l.wsRegionCn,
      RegionId.ir => l.wsRegionIr,
      RegionId.ru => l.wsRegionRu,
    };
  }

  List<RoutingTableColumn> _columns(BuildContext context, bool wide) {
    final l = context.appLocalizations;
    if (!wide) {
      return [
        RoutingTableColumn(label: l.enabled, width: 52),
        RoutingTableColumn(label: l.name),
        RoutingTableColumn(
          label: _reordering ? l.wsColActions : l.wsAppPolicy,
          width: _reordering ? 140 : 96,
          alignment: AlignmentDirectional.centerEnd,
        ),
      ];
    }
    return [
      RoutingTableColumn(label: l.enabled, width: 56),
      RoutingTableColumn(label: l.name),
      RoutingTableColumn(label: l.wsColCategory, width: 112),
      RoutingTableColumn(label: l.wsAppPolicy, width: 152),
      RoutingTableColumn(
        label: l.wsColActions,
        width: _reordering ? 140 : 72,
        alignment: AlignmentDirectional.centerEnd,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final ws = ref.watch(workspaceProvider);
    final q = _query.trim().toLowerCase();
    final displayed = _reordering
        ? _draftOrder
        : ws.rules.where((r) {
            if (_filterAction != null && r.action != _filterAction) {
              return false;
            }
            if (q.isEmpty) return true;
            return r.remarks.toLowerCase().contains(q) ||
                r.conditions.any(
                  (c) => c.values.any((v) => v.toLowerCase().contains(q)),
                );
          }).toList();

    final sectionTitle = _filterAction == null
        ? '${l.wsRules} (${displayed.length})'
        : '${flowActionLabel(l, _filterAction!)} (${displayed.length})';

    return Scaffold(
      title: l.wsRules,
      searchState: _reordering
          ? null
          : AppBarSearchState(onSearch: (v) => setState(() => _query = v)),
      iconActions: [
        if (!_reordering && ws.rules.length > 1)
          IconButtonData(
            glyph: AppGlyphs.sort,
            tooltip: l.wsEditOrder,
            onPressed: () => _enterReorderMode(ws.rules),
          ),
      ],
      actions: [
        if (_reordering)
          TonalButton(
            label: l.cancel,
            onPressed: () => setState(() {
              _reordering = false;
              _draftOrder = [];
            }),
          )
        else
          IconButton(
            tooltip: l.wsAddRule,
            onPressed: _openRuleSheet,
            icon: const GlyphIcon(AppGlyphs.addCircle),
          ),
      ],
      confirmationAction: _reordering
          ? IconButtonData(
              glyph: AppGlyphs.check,
              tooltip: l.wsSaveOrder,
              onPressed: _saveOrder,
            )
          : null,
      header: _buildCategoryTabs(context, ws),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 600;
          final cols = _columns(context, wide);
          return ListView(
            padding: context.listInsets.page(
              top: 8,
              bottom: 16 + context.bottomInset,
            ),
            children: [
              _buildRegionSection(context, ws),
              if (displayed.isEmpty)
                RoutingSection(
                  title: sectionTitle,
                  footer: l.wsPriorityChain,
                  last: true,
                  items: [
                    ListItem(
                      leading: const GlyphIcon(AppGlyphs.addCircle),
                      title: Text(
                        l.wsAddRule,
                        style: AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      subtitle: Text(
                        l.nullTip(l.wsRules),
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                      ),
                      trailing: const GlyphIcon(AppGlyphs.chevronForward),
                      onTap: _openRuleSheet,
                    ),
                  ],
                )
              else
                RoutingTableSection(
                  title: sectionTitle,
                  footer: l.wsPriorityChain,
                  last: true,
                  columns: cols,
                  rows: [
                    for (var i = 0; i < displayed.length; i++)
                      _buildRuleRow(
                        context,
                        ws,
                        displayed[i],
                        i,
                        displayed.length,
                        columns: cols,
                        wide: wide,
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCategoryTabs(BuildContext context, WorkspaceState ws) {
    final l = context.appLocalizations;
    final margin = context.listInsets.margin;
    int countFor(FlowRuleAction action) =>
        ws.rules.where((r) => r.action == action).length;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: margin, vertical: 4),
        children: [
          Chip(
            label: '${l.wsTabAll} (${ws.rules.length})',
            selected: _reordering || _filterAction == null,
            onPressed: _reordering
                ? null
                : () => setState(() => _filterAction = null),
          ),
          for (final action in FlowRuleAction.values) ...[
            const SizedBox(width: 8),
            Chip(
              label: '${flowActionLabel(l, action)} (${countFor(action)})',
              selected: !_reordering && _filterAction == action,
              onPressed: _reordering
                  ? null
                  : () => setState(() => _filterAction = action),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRegionSection(BuildContext context, WorkspaceState ws) {
    final l = context.appLocalizations;
    final rr = ws.regionRouting;
    return RoutingSection(
      atTop: true,
      footer: l.wsRegionRoutingDesc,
      items: [
        ListItem.toggle(
          title: Text(l.wsRegionRouting),
          value: rr.enabled,
          onChanged: (v) => ref
              .read(workspaceProvider.notifier)
              .setRegionRouting(rr.copyWith(enabled: v)),
        ),
        if (rr.enabled) ...[
          ListItem<RegionId>.options(
            title: Text(l.country),
            options: RegionId.values,
            value: rr.region,
            textBuilder: (r) => _regionLabel(l, r),
            onChanged: (r) => ref
                .read(workspaceProvider.notifier)
                .setRegionRouting(rr.copyWith(region: r)),
          ),
          ListItem.toggle(
            title: Text(l.wsReverseMode),
            subtitle: Text(l.wsReverseModeDesc),
            value: rr.reverse,
            onChanged: (v) => ref
                .read(workspaceProvider.notifier)
                .setRegionRouting(rr.copyWith(reverse: v)),
          ),
        ],
        ListItem.toggle(
          title: Text(l.wsBypassLan),
          value: ws.bypassLan,
          onChanged: (v) =>
              ref.read(workspaceProvider.notifier).setBypassLan(v),
        ),
      ],
    );
  }

  Widget _buildRuleRow(
    BuildContext context,
    WorkspaceState ws,
    FlowRule rule,
    int index,
    int total, {
    required List<RoutingTableColumn> columns,
    required bool wide,
  }) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final missingRes =
        _ruleResourcesDir.isNotEmpty &&
        ruleHasMissingExternalResource(rule, ws, _ruleResourcesDir);
    final invalidTarget =
        rule.action == FlowRuleAction.proxy &&
        rule.targetNodeId != null &&
        rule.targetNodeId != tailscaleExitNodeId &&
        ws.findNodeById(rule.targetNodeId) == null;

    final (chipBg, chipFg) = switch (rule.action) {
      FlowRuleAction.proxy => (cs.primaryContainer, cs.onPrimaryContainer),
      FlowRuleAction.direct => (cs.success.withValues(alpha: 0.16), cs.success),
      FlowRuleAction.block => (cs.errorContainer, cs.onErrorContainer),
    };

    final condValues = rule.conditions
        .expand((c) => c.values)
        .take(3)
        .join(', ');
    final extraCount =
        rule.conditions.fold<int>(0, (sum, c) => sum + c.values.length) - 3;
    final valueSummary = extraCount > 0
        ? '$condValues +$extraCount'
        : condValues;

    final primaryTypeLabel = rule.conditions.isNotEmpty
        ? conditionTypeLabel(l, rule.conditions.first.type)
        : '';
    final typeCount = rule.conditions.map((c) => c.type).toSet().length;
    final categoryLabel = typeCount > 1
        ? '$primaryTypeLabel +${typeCount - 1}'
        : primaryTypeLabel;

    final subtitleLine = missingRes
        ? l.wsMissingResourceWarn
        : invalidTarget
        ? l.wsInvalidTargetWarn
        : rule.bypassFakeIp
        ? '$valueSummary · ${l.wsBypassFakeIp}'
        : valueSummary;

    final targetNode =
        rule.action == FlowRuleAction.proxy && rule.targetNodeId != null
        ? ws.findNodeById(rule.targetNodeId)
        : null;
    final targetDisplay =
        rule.action == FlowRuleAction.proxy && rule.targetNodeId != null
        ? targetNodeDisplayName(l, ws, rule.targetNodeId)
        : null;

    final enableCell = _reordering
        ? Text(
            '#${index + 1}',
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .toTabular
                .copyWith(color: cs.onSurfaceVariant),
          )
        : Switch(
            value: rule.enabled,
            onChanged: (v) => ref
                .read(workspaceProvider.notifier)
                .upsertRule(rule.copyWith(enabled: v)),
          );

    final nameCell = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 6,
          children: [
            Flexible(
              child: Text(
                rule.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
            ),
            if (rule.conditions.length > 1)
              TonalChip(
                label: rule.logic.name.toUpperCase(),
                color: cs.secondaryContainer,
                foregroundColor: cs.onSecondaryContainer,
              ),
          ],
        ),
        if (subtitleLine.isNotEmpty)
          Text(
            wide || categoryLabel.isEmpty
                ? subtitleLine
                : '$categoryLabel · $subtitleLine',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: (missingRes || invalidTarget)
                      ? cs.error
                      : cs.onSurfaceVariant,
                ),
          ),
      ],
    );

    final policyCell = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 6,
      children: [
        TonalChip(
          label: flowActionLabel(l, rule.action),
          color: chipBg,
          foregroundColor: chipFg,
        ),
        if (wide && targetDisplay != null) ...[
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
      ],
    );

    final reorderControls = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 2,
      children: [
        RoutingTableActionButton(
          glyph: AppGlyphs.arrowUp,
          tooltip: l.wsMoveTop,
          onPressed: index == 0 ? null : () => _moveDraft(index, 0),
        ),
        RoutingTableActionButton(
          glyph: AppGlyphs.chevronUp,
          tooltip: l.wsMoveUp,
          onPressed: index == 0 ? null : () => _moveDraft(index, index - 1),
        ),
        RoutingTableActionButton(
          glyph: AppGlyphs.chevronDown,
          tooltip: l.wsMoveDown,
          onPressed: index == total - 1
              ? null
              : () => _moveDraft(index, index + 1),
        ),
        RoutingTableActionButton(
          glyph: AppGlyphs.arrowDown,
          tooltip: l.wsMoveBottom,
          onPressed: index == total - 1
              ? null
              : () => _moveDraft(index, total - 1),
        ),
      ],
    );

    final opsCell = _reordering
        ? reorderControls
        : Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 4,
            children: [
              RoutingTableActionButton(
                glyph: AppGlyphs.edit,
                tooltip: l.edit,
                onPressed: () => _openRuleSheet(rule),
              ),
              RoutingTableActionButton(
                glyph: AppGlyphs.delete,
                tooltip: l.delete,
                onPressed: () =>
                    ref.read(workspaceProvider.notifier).deleteRule(rule.id),
              ),
            ],
          );

    final cells = <Widget>[
      enableCell,
      nameCell,
      if (wide) ...[
        TonalChip(
          label: categoryLabel,
          color: cs.surfaceContainerHighest,
          foregroundColor: cs.onSurfaceVariant,
        ),
        policyCell,
        opsCell,
      ] else
        _reordering ? reorderControls : policyCell,
    ];

    return ContextMenuRegion(
      menuItems: _reordering
          ? const []
          : [
              PopupMenuItem(
                glyph: AppGlyphs.edit,
                label: l.edit,
                onPressed: () => _openRuleSheet(rule),
              ),
              PopupMenuItem(
                danger: true,
                glyph: AppGlyphs.delete,
                label: l.delete,
                onPressed: () =>
                    ref.read(workspaceProvider.notifier).deleteRule(rule.id),
              ),
            ],
      child: RoutingTableRow(
        columns: columns,
        cells: cells,
        dimmed: !_reordering && !rule.enabled,
        onPressed: _reordering ? null : () => _openRuleSheet(rule),
      ),
    );
  }
}
