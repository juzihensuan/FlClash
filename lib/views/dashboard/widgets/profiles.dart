import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';

class ProfilesCard extends ConsumerWidget {
  const ProfilesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final mobile = !density.isDesktop;
    final l = context.appLocalizations;
    final ws = ref.watch(workspaceProvider);
    final activeNode = ws.selectedNode;
    final isTailscale = ws.selectedNodeId == tailscaleExitNodeId;
    final enabledRules = ws.rules.where((r) => r.enabled).length;
    final enabledApps = ws.appRoutingEnabled
        ? ws.appEntries.where((a) => a.enabled).length
        : 0;

    final activeTitle =
        activeNode?.name ?? (isTailscale ? l.tailscale : l.wsNoNodesYet);

    return DashboardCard(
      semanticLabel: l.wsRoutingSummary,
      onTap: () =>
          ref.read(currentPageLabelProvider.notifier).toPage(PageLabel.proxies),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: mobile ? MainAxisSize.min : MainAxisSize.max,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.proxies,
            title: l.wsRoutingSummary,
            chevron: true,
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 8,
            children: [
              if (activeNode != null && !hasFlagEmoji(activeNode.name))
                NodeFlagBadge(name: activeNode.name, size: 20),
              Expanded(
                child: EmojiText(
                  activeTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.headline.of(context),
                ),
              ),
              if (activeNode != null)
                ProtocolPill(protocol: activeNode.protocol),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l.wsRoutingActiveStats(ws.nodes.length, enabledRules, enabledApps),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardText.label(context),
          ),
        ],
      ),
    );
  }
}
