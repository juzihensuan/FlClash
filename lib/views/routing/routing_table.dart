import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

class RoutingTableColumn {
  const RoutingTableColumn({
    required this.label,
    this.width,
    this.alignment = AlignmentDirectional.centerStart,
  });

  final String label;
  final double? width;
  final AlignmentGeometry alignment;
}

class RoutingTableCard extends StatelessWidget {
  const RoutingTableCard({
    super.key,
    required this.columns,
    required this.rows,
  });

  final List<RoutingTableColumn> columns;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final headerStyle = AppTextStyle.caption1
        .of(context, emphasized: true)
        .copyWith(color: cs.onSurfaceVariant);

    return ClipRSuperellipse(
      borderRadius: AppRadius.all(AppCorner.listGroup),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: context.raisedSurfaceLevel.colorOf(cs),
          shape: AppShape.all(AppCorner.listGroup),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: 12,
                  children: [
                    for (final col in columns)
                      _sizedCell(
                        col,
                        Text(
                          col.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: headerStyle,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Divider(height: 1),
                ),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }
}

class RoutingTableRow extends StatelessWidget {
  const RoutingTableRow({
    super.key,
    required this.columns,
    required this.cells,
    this.onPressed,
    this.dimmed = false,
  });

  final List<RoutingTableColumn> columns;
  final List<Widget> cells;
  final VoidCallback? onPressed;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 12,
        children: [
          for (var i = 0; i < columns.length && i < cells.length; i++)
            _sizedCell(columns[i], cells[i]),
        ],
      ),
    );
    final content = dimmed ? Opacity(opacity: 0.56, child: row) : row;
    if (onPressed == null) return content;
    return PressSurface(
      fill: Colors.transparent,
      shape: AppShape.all(0),
      childFills: true,
      onPressed: onPressed,
      child: content,
    );
  }
}

class RoutingTableSection extends StatelessWidget {
  const RoutingTableSection({
    super.key,
    this.title,
    this.footer,
    this.actions = const [],
    this.atTop = false,
    this.last = false,
    required this.columns,
    required this.rows,
  });

  final String? title;
  final String? footer;
  final List<IconButtonData> actions;
  final bool atTop;
  final bool last;
  final List<RoutingTableColumn> columns;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          ListHeader(title: title!, actions: actions, atTop: atTop)
        else if (!atTop)
          const ListSectionGap(),
        RoutingTableCard(columns: columns, rows: rows),
        if (footer != null) ListFooter(text: footer!, last: last),
      ],
    );
  }
}

class RoutingTableActionButton extends StatelessWidget {
  const RoutingTableActionButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  static const size = 32.0;
  static const glyphSize = 18.0;

  final Glyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: glyphSize,
        style: ButtonStyle.from(
          minimumSize: const Size.square(size),
          fixedSize: const Size.square(size),
          tapTargetSize: TapTargetSize.shrinkWrap,
          foregroundColor: color ?? context.colorScheme.onSurfaceVariant,
        ),
        onPressed: onPressed,
        icon: GlyphIcon(glyph, size: glyphSize),
      ),
    );
  }
}

Widget _sizedCell(RoutingTableColumn col, Widget child) {
  final aligned = Align(alignment: col.alignment, child: child);
  if (col.width != null) {
    return SizedBox(width: col.width, child: aligned);
  }
  return Expanded(child: aligned);
}
