import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/views/routing/routing_pickers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _EditableCondition {
  _EditableCondition({required this.type, required String initialText})
    : controller = TextEditingController(text: initialText);

  FlowConditionType type;
  final TextEditingController controller;

  List<String> parseValues() {
    return controller.text
        .split(RegExp(r'[\r\n,]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  void appendValue(String value) {
    final existing = parseValues();
    if (!existing.contains(value)) {
      existing.add(value);
      controller.text = existing.join('\n');
    }
  }

  void dispose() => controller.dispose();
}

class RuleEditSheet extends ConsumerStatefulWidget {
  const RuleEditSheet({super.key, this.existing});

  final FlowRule? existing;

  @override
  ConsumerState<RuleEditSheet> createState() => _RuleEditSheetState();
}

class _RuleEditSheetState extends ConsumerState<RuleEditSheet> {
  final List<_EditableCondition> _conditions = [];
  late final TextEditingController _remarksCtrl;
  late FlowRuleLogic _logic;
  late FlowRuleAction _action;
  String? _targetNodeId;
  late bool _bypassFakeIp;
  late bool _enabled;
  String? _error;

  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    _remarksCtrl = TextEditingController(text: r?.remarks ?? '');
    _logic = r?.logic ?? FlowRuleLogic.or;
    _action = r?.action ?? FlowRuleAction.proxy;
    _targetNodeId = r?.targetNodeId;
    _bypassFakeIp = r?.bypassFakeIp ?? false;
    _enabled = r?.enabled ?? true;
    if (r != null && r.conditions.isNotEmpty) {
      for (final cond in r.conditions) {
        _conditions.add(
          _EditableCondition(
            type: cond.type,
            initialText: cond.values.join('\n'),
          ),
        );
      }
    } else {
      _conditions.add(
        _EditableCondition(
          type: FlowConditionType.domainSuffix,
          initialText: '',
        ),
      );
    }
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    for (final c in _conditions) {
      c.dispose();
    }
    super.dispose();
  }

  void _addCondition() {
    setState(() {
      _conditions.add(
        _EditableCondition(
          type: FlowConditionType.domainSuffix,
          initialText: '',
        ),
      );
    });
  }

  void _removeCondition(int index) {
    if (_conditions.length <= 1) return;
    final removed = _conditions.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  Future<void> _pickProcessFor(_EditableCondition cond) async {
    final proc = await showProcessPickerSheet(context);
    if (proc == null || !mounted) return;
    final value =
        cond.type == FlowConditionType.processPath && proc.path != null
        ? proc.path!
        : proc.name;
    setState(() => cond.appendValue(value));
  }

  Future<void> _pickResourceFor(_EditableCondition cond) async {
    final ws = ref.read(workspaceProvider);
    final res = await showRuleResourcePickerSheet(context, ws);
    if (res == null || !mounted) return;
    setState(() => cond.appendValue('res:${res.id}'));
  }

  Future<void> _pickTargetNode() async {
    final ws = ref.read(workspaceProvider);
    final tailscaleOn = ref.read(tailscaleSettingProvider).enable;
    final picked = await showNodePickerSheet(
      context,
      state: ws,
      currentNodeId: _targetNodeId,
      tailscaleEnabled: tailscaleOn,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _targetNodeId = picked == followGlobalNodeSentinel ? null : picked;
    });
  }

  void _save() {
    final built = <FlowRuleCondition>[];
    for (final item in _conditions) {
      final values = item.parseValues();
      if (values.isNotEmpty) {
        built.add(FlowRuleCondition(type: item.type, values: values));
      }
    }
    if (built.isEmpty) {
      setState(() {
        _error = context.appLocalizations.emptyTip(
          context.appLocalizations.wsRules,
        );
      });
      return;
    }

    final rule = FlowRule(
      id: widget.existing?.id ?? '',
      conditions: built,
      logic: _logic,
      action: _action,
      targetNodeId: _action == FlowRuleAction.proxy ? _targetNodeId : null,
      enabled: _enabled,
      bypassFakeIp:
          _bypassFakeIp && built.any((c) => c.type.supportsFakeIpBypass),
      remarks: _remarksCtrl.text.trim(),
    );
    ref.read(workspaceProvider.notifier).upsertRule(rule);
    Navigator.of(context).pop(rule);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final ws = ref.watch(workspaceProvider);
    final hasDomainCond = _conditions.any((c) => c.type.supportsFakeIpBypass);

    return FormPage(
      title: widget.existing == null ? l.wsAddRule : l.wsEditRule,
      onSave: _save,
      error: _error,
      children: [
        if (_conditions.length > 1)
          generateSection(
            items: [
              ListItem<FlowRuleLogic>.options(
                title: Text(l.mode),
                options: FlowRuleLogic.values,
                value: _logic,
                textBuilder: (v) =>
                    v == FlowRuleLogic.or ? l.wsCombineOr : l.wsCombineAnd,
                onChanged: (v) => setState(() => _logic = v),
              ),
            ],
          ),
        for (var i = 0; i < _conditions.length; i++)
          _buildConditionSection(context, i),
        generateSection(
          items: [
            ListItem(
              leading: const GlyphIcon(AppGlyphs.addCircle),
              title: Text(l.wsAddCondition),
              onTap: _addCondition,
            ),
          ],
        ),
        generateSection(
          title: l.wsRuleAction,
          last: true,
          items: [
            ListItem<FlowRuleAction>.options(
              title: Text(l.wsAppPolicy),
              options: FlowRuleAction.values,
              value: _action,
              textBuilder: (act) => flowActionLabel(l, act),
              onChanged: (act) => setState(() => _action = act),
            ),
            if (_action == FlowRuleAction.proxy)
              ListItem(
                title: Text(l.wsTargetNode),
                subtitle: _buildTargetNodeSubtitle(context, ws),
                trailing: const GlyphIcon(AppGlyphs.chevronForward),
                onTap: () => unawaited(_pickTargetNode()),
              ),
            if (hasDomainCond)
              ListItem.toggle(
                title: Text(l.wsBypassFakeIp),
                value: _bypassFakeIp,
                onChanged: (v) => setState(() => _bypassFakeIp = v),
              ),
            FormRow(
              title: l.wsRemarks,
              trailing: FormRowTextField(
                controller: _remarksCtrl,
                hintText: l.optional,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTargetNodeSubtitle(BuildContext context, WorkspaceState ws) {
    final l = context.appLocalizations;
    final label = targetNodeDisplayName(l, ws, _targetNodeId);
    final node = _targetNodeId == null ? null : ws.findNodeById(_targetNodeId);
    if (node == null) return Text(label);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 6,
      children: [
        if (!hasFlagEmoji(node.name)) NodeFlagBadge(name: node.name, size: 16),
        Flexible(
          child: EmojiText(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  Widget _buildConditionSection(BuildContext context, int index) {
    final l = context.appLocalizations;
    final cond = _conditions[index];
    final isProcess =
        cond.type == FlowConditionType.processName ||
        cond.type == FlowConditionType.processPath;
    final isRuleSet = cond.type == FlowConditionType.ruleSet;

    return generateSection(
      title: l.wsConditionGroup(index + 1),
      actions: [
        if (isProcess)
          IconButtonData(
            glyph: AppGlyphs.search,
            tooltip: l.wsPickProcess,
            onPressed: () => unawaited(_pickProcessFor(cond)),
          ),
        if (isRuleSet)
          IconButtonData(
            glyph: AppGlyphs.resources,
            tooltip: l.wsPickResource,
            onPressed: () => unawaited(_pickResourceFor(cond)),
          ),
        if (_conditions.length > 1)
          IconButtonData(
            glyph: AppGlyphs.delete,
            tooltip: l.delete,
            onPressed: () => _removeCondition(index),
          ),
      ],
      items: [
        ListItem<FlowConditionType>.options(
          title: Text(l.contentKind),
          options: FlowConditionType.values,
          value: cond.type,
          textBuilder: (t) => conditionTypeLabel(l, t),
          onChanged: (t) => setState(() => cond.type = t),
        ),
        DecorationListItem(
          title: TextField(
            controller: cond.controller,
            minLines: 2,
            maxLines: 5,
            style: AppTextStyle.footnote.of(context),
            decoration: InputDecoration.collapsed(
              border: const NoInputBorder(),
              hintText: l.wsConditionValuesHint,
            ),
          ),
        ),
      ],
    );
  }
}
