import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

class RoutingSection extends StatelessWidget {
  const RoutingSection({
    super.key,
    this.title,
    this.footer,
    this.actions = const [],
    this.atTop = false,
    this.last = false,
    required this.items,
  });

  final String? title;
  final String? footer;
  final List<IconButtonData> actions;
  final bool atTop;
  final bool last;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          ListHeader(title: title!, actions: actions, atTop: atTop)
        else if (!atTop)
          const ListSectionGap(),
        ListTextScope(
          scale: ListTextScale.compact,
          child: generateGroup(items),
        ),
        if (footer != null) ListFooter(text: footer!, last: last),
      ],
    );
  }
}
