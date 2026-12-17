import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

class NodeActions {
  const NodeActions({
    required this.onSelect,
    required this.onTestLatency,
    required this.onCopyShareLink,
    required this.onCloneToManual,
    required this.onEdit,
    required this.onDelete,
    this.onToggleMultiSelect,
  });

  final VoidCallback onSelect;
  final VoidCallback onTestLatency;
  final VoidCallback onCopyShareLink;
  final VoidCallback onCloneToManual;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onToggleMultiSelect;
}

List<PopupMenuItem> _nodeMenuItems(
  BuildContext context,
  ManagedNode node,
  NodeActions actions,
) {
  final l = context.appLocalizations;
  return [
    PopupMenuItem(
      glyph: AppGlyphs.bolt,
      label: l.wsTestLatency,
      onPressed: actions.onTestLatency,
    ),
    PopupMenuItem(
      glyph: AppGlyphs.copy,
      label: l.wsCopyShareLink,
      onPressed: actions.onCopyShareLink,
    ),
    if (!node.isManual)
      PopupMenuItem(
        glyph: AppGlyphs.addCircle,
        label: l.wsCloneToManual,
        onPressed: actions.onCloneToManual,
      ),
    PopupMenuItem(
      glyph: AppGlyphs.edit,
      label: l.edit,
      section: const PopupMenuSection(),
      onPressed: actions.onEdit,
    ),
    if (node.isManual || node.isMesh)
      PopupMenuItem(
        danger: true,
        glyph: AppGlyphs.delete,
        label: l.delete,
        onPressed: actions.onDelete,
      ),
  ];
}

class NodeCard extends StatelessWidget {
  const NodeCard({
    super.key,
    required this.node,
    required this.isActive,
    required this.delayMs,
    required this.testing,
    required this.multiSelectMode,
    required this.isChecked,
    required this.actions,
    this.detourName,
  });

  final ManagedNode node;
  final bool isActive;
  final int? delayMs;
  final bool testing;
  final bool multiSelectMode;
  final bool isChecked;
  final NodeActions actions;
  final String? detourName;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final hasDetour = detourName != null && detourName!.isNotEmpty;
    final endpointLine = hasDetour
        ? '${node.endpointDisplay} · → $detourName'
        : node.endpointDisplay;

    return ContextMenuRegion(
      menuItems: multiSelectMode
          ? const []
          : _nodeMenuItems(context, node, actions),
      child: Card(
        radius: AppCorner.lg,
        enterActionsOnRight: true,
        isSelected: isActive,
        onPressed: multiSelectMode
            ? actions.onToggleMultiSelect
            : actions.onSelect,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 8,
              children: [
                if (multiSelectMode)
                  Checkbox(
                    value: isChecked,
                    onChanged: (_) => actions.onToggleMultiSelect?.call(),
                  )
                else if (!hasFlagEmoji(node.name))
                  NodeFlagBadge(name: node.name, size: 20),
                Expanded(
                  child: EmojiText(
                    node.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.subheadline.of(
                      context,
                      emphasized: isActive,
                    ),
                  ),
                ),
                if (!multiSelectMode && isActive) const SelectionBadge(),
              ],
            ),
            EmojiText(
              endpointLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 6,
              children: [
                Expanded(
                  child: Text(
                    customProxyTypeLabel(node.protocol),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: cs.onSurface.opacity80),
                  ),
                ),
                LatencyPill(
                  delayMs: delayMs,
                  testing: testing,
                  onTap: actions.onTestLatency,
                ),
                if (!multiSelectMode)
                  HoverTooltip(
                    message: context.appLocalizations.edit,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: actions.onEdit,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: GlyphIcon(
                          AppGlyphs.edit,
                          size: 14,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class NodeRow extends StatelessWidget {
  const NodeRow({
    super.key,
    required this.node,
    required this.isActive,
    required this.delayMs,
    required this.testing,
    required this.multiSelectMode,
    required this.isChecked,
    required this.actions,
    this.detourName,
  });

  final ManagedNode node;
  final bool isActive;
  final int? delayMs;
  final bool testing;
  final bool multiSelectMode;
  final bool isChecked;
  final NodeActions actions;
  final String? detourName;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final hasDetour = detourName != null && detourName!.isNotEmpty;
    final subtitleText =
        '${customProxyTypeLabel(node.protocol)} · ${node.endpointDisplay}'
        '${hasDetour ? ' · → $detourName' : ''}';

    return ContextMenuRegion(
      menuItems: multiSelectMode
          ? const []
          : _nodeMenuItems(context, node, actions),
      child: DecorationListItem(
        isSelected: isActive,
        onPressed: multiSelectMode
            ? actions.onToggleMultiSelect
            : actions.onSelect,
        leading: multiSelectMode
            ? Checkbox(
                value: isChecked,
                onChanged: (_) => actions.onToggleMultiSelect?.call(),
              )
            : hasFlagEmoji(node.name)
            ? null
            : NodeFlagBadge(name: node.name, size: 24),
        title: EmojiText(
          node.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: EmojiText(
          subtitleText,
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
              testing: testing,
              onTap: actions.onTestLatency,
            ),
            if (!multiSelectMode && isActive) const SelectionCheck(),
            if (!multiSelectMode)
              DetailButton(
                glyph: AppGlyphs.edit,
                tooltip: l.edit,
                onPressed: actions.onEdit,
              ),
          ],
        ),
      ),
    );
  }
}
