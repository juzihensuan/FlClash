import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/providers/service_status.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'service_status_badge.dart';
import 'service_status_sheet.dart';

class ServiceStatusCard extends ConsumerStatefulWidget {
  const ServiceStatusCard({super.key, this.columns = 2});

  final int columns;

  @override
  ConsumerState<ServiceStatusCard> createState() => _ServiceStatusCardState();
}

class _ServiceStatusCardState extends ConsumerState<ServiceStatusCard> {
  late final ServiceStatus _services;
  late final OutboundIpProbe _outboundIps;
  Set<ServiceTarget> _shown = const {};
  Set<ServiceTarget> _watched = const {};
  Set<String> _neededNodes = const {};
  Set<String> _watchedNodes = const {};
  int? _shownCount;
  var _syncScheduled = false;

  @override
  void initState() {
    super.initState();
    _services = ref.read(serviceStatusProvider.notifier);
    _outboundIps = ref.read(outboundIpProbeProvider.notifier);
  }

  @override
  void dispose() {
    for (final target in _watched) {
      _services.unwatch(target);
    }
    for (final node in _watchedNodes) {
      _outboundIps.unwatch(node);
    }
    super.dispose();
  }

  void _syncShown(
    Set<ServiceTarget> shown,
    int count,
    Set<String> neededNodes,
  ) {
    if (setEquals(shown, _shown) &&
        count == _shownCount &&
        setEquals(neededNodes, _neededNodes)) {
      return;
    }
    _shown = shown;
    _shownCount = count;
    _neededNodes = neededNodes;
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      ref.read(shownServiceCountProvider.notifier).value = _shownCount!;
      final shown = _shown;
      for (final target in shown.difference(_watched)) {
        _services.watch(target);
      }
      for (final target in _watched.difference(shown)) {
        _services.unwatch(target);
      }
      _watched = shown;
      final nodes = _neededNodes;
      for (final node in nodes.difference(_watchedNodes)) {
        _outboundIps.watch(node);
      }
      for (final node in _watchedNodes.difference(nodes)) {
        _outboundIps.unwatch(node);
      }
      _watchedNodes = nodes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    final mobile = !density.isDesktop;
    final appLocalizations = context.appLocalizations;
    // At most four: what the Core checks at once (serviceCheckConcurrency).
    final shownCount = 2 * widget.columns;
    final stacked = widget.columns == 1;
    final shown = ref
        .watch(enabledServiceTargetsProvider)
        .take(shownCount)
        .toList();
    final state = ref.watch(serviceStatusProvider);
    final neededNodes = <String>{
      for (final target in shown)
        if (state.entryOf(target).value case final check?
            when check.ip == null && check.node != null)
          check.node!,
    };
    _syncShown(shown.toSet(), shownCount, neededNodes);
    final ipState = ref.watch(outboundIpProbeProvider);
    final services = [
      for (final target in shown)
        _ServiceTileData.resolve(target, state.entryOf(target), ipState),
    ];
    final problems = services.where((s) => s.entry.abnormal).length;
    final verdict = problems > 0
        ? DashboardChip(
            label: appLocalizations.serviceAbnormalCount(problems),
            tone: DashboardChipTone.warn,
          )
        : services.every((s) => s.entry.check != null)
        ? DashboardChip(
            label: appLocalizations.serviceAllAvailable,
            tone: DashboardChipTone.ok,
          )
        : null;
    Future<void> openSheet() => showServiceStatusSheet(context);
    final scale = DashboardDensityScope.scaleOf(context);
    return DashboardCard(
      semanticLabel: appLocalizations.serviceStatus,
      onTap: mobile ? openSheet : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tight =
              !stacked && !mobile && constraints.maxWidth < 236 * scale;
          final grid = _ServiceGrid(
            services: services,
            columns: widget.columns,
            fill: !mobile,
            compact: tight,
            cellHeight:
                (mobile
                    ? 48
                    : density.isCompact
                    ? 40
                    : 46) *
                scale,
            gap: (density.isCompact || tight) ? 6 : 8,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: mobile ? MainAxisSize.min : MainAxisSize.max,
            children: [
              DashboardCardHeader(
                glyph: AppGlyphs.radar,
                title: appLocalizations.serviceStatus,
                chevron: mobile,
                trailing: [
                  if (!stacked && !tight) ?verdict,
                  if (!mobile)
                    Transform.translate(
                      offset: const Offset(8, 0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!stacked)
                            _CheckAllButton(
                              loading: shown.any(state.isLoading),
                              onPressed: () => _services.refresh(shown),
                            ),
                          DashboardIconButton(
                            glyph: AppGlyphs.chevronForward,
                            tooltip: appLocalizations.serviceStatus,
                            onPressed: openSheet,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (mobile) const SizedBox(height: 12) else const Spacer(),
              grid,
            ],
          );
        },
      ),
    );
  }
}

class _ServiceTileData {
  const _ServiceTileData({required this.entry, this.exitRegion, this.exitIp});

  factory _ServiceTileData.resolve(
    ServiceTarget target,
    ProbeEntry<ServiceCheck> probeEntry,
    RoutedProbeState<String, IpInfo> ipState,
  ) {
    final entry = ServiceStatusEntry(target, probeEntry);
    final check = entry.check;
    final serviceIp = check?.ip;
    final node = check?.node;
    final outboundIp = serviceIp == null && node != null
        ? ipState.entryOf(node).value
        : null;
    final exitIp = serviceIp ?? outboundIp?.ip;
    final rawRegion = serviceIp != null
        ? check?.region
        : (outboundIp?.countryCode ?? check?.region);
    final normalized = rawRegion?.trim().toUpperCase();
    return _ServiceTileData(
      entry: entry,
      exitRegion: (normalized != null && normalized.isNotEmpty)
          ? normalized
          : null,
      exitIp: (exitIp != null && exitIp.isNotEmpty) ? exitIp : null,
    );
  }

  final ServiceStatusEntry entry;
  final String? exitRegion;
  final String? exitIp;
}

class _ServiceGrid extends StatelessWidget {
  const _ServiceGrid({
    required this.services,
    required this.columns,
    required this.fill,
    required this.compact,
    required this.cellHeight,
    required this.gap,
  });

  final List<_ServiceTileData> services;
  final int columns;

  /// Holds two rows on a fixed-height card, a single row growing into tiles.
  final bool fill;
  final bool compact;
  final double cellHeight;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (fill && services.length <= columns) {
      return SizedBox(
        height: cellHeight * 2 + gap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            for (final service in services)
              Expanded(
                child: _ServiceCell(
                  service: service,
                  height: cellHeight,
                  tile: true,
                ),
              ),
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: gap,
      children: [
        for (var start = 0; start < services.length; start += columns)
          Row(
            spacing: gap,
            children: [
              for (final service in services.skip(start).take(columns))
                Expanded(
                  child: _ServiceCell(
                    service: service,
                    height: cellHeight,
                    compact: compact,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _ServiceCell extends StatelessWidget {
  const _ServiceCell({
    required this.service,
    required this.height,
    this.tile = false,
    this.compact = false,
  });

  static const _inset = 7.0;

  // Lines the text up with the 12 a cell keeps clear at its end.
  static const _tileText = EdgeInsetsDirectional.fromSTEB(5, 0, 5, 3);

  final _ServiceTileData service;
  final double height;

  final bool tile;
  final bool compact;

  String _tooltipMessage(BuildContext context, String statusLabel) {
    final l = context.appLocalizations;
    final entry = service.entry;
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    final lines = <String>[
      entry.target.label,
      statusLabel,
      if (service.exitRegion case final code?)
        '${l.country}: ${countryDisplayName(code, chinese: chinese)}',
      if (service.exitIp case final ip?) '${l.outboundIp}: $ip',
    ];
    return lines.join('\n');
  }

  String? _regionBadgeText() {
    final code = service.exitRegion;
    if (code == null) return null;
    if (RegExp(r'^[A-Z]{2}$').hasMatch(code)) {
      return '${code.countryFlagEmoji} $code';
    }
    return code;
  }

  @override
  Widget build(BuildContext context) {
    final entry = service.entry;
    final (label, color) = entry.statusOf(context);
    final status = AppTextStyle.caption1
        .of(context, emphasized: true)
        .toTabular
        .copyWith(color: color);
    final regionStyle = AppTextStyle.caption2
        .of(context)
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    final regionText = entry.loading ? null : _regionBadgeText();
    final cellInset = compact ? 5.0 : _inset;
    final badgeSize = compact
        ? (height - 14).clamp(22.0, 26.0)
        : height - _inset * 2;
    final badge = ServiceBadge(
      target: entry.target,
      size: badgeSize,
      radius: DashboardCorner.tab - cellInset,
      color: DashboardColors.of(context).card,
      ink: context.colorScheme.onSurfaceVariant,
      dot: entry.dotOf(context),
    );
    final statusWidget = ExcludeSemantics(
      child: entry.loading
          ? SkeletonText(width: compact ? 36 : 44, style: status)
          : regionText == null
          ? Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: status,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: status,
                ),
                EmojiText(
                  regionText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: regionStyle,
                ),
              ],
            ),
    );
    final semanticParts = <String>[label, ?service.exitRegion, ?service.exitIp];
    return Semantics(
      label: entry.target.label,
      value: semanticParts.join(', '),
      liveRegion: true,
      child: Tooltip(
        message: _tooltipMessage(context, label),
        excludeFromSemantics: true,
        child: tile
            ? DashboardBlock(
                radius: DashboardCorner.tab,
                padding: const EdgeInsets.all(_inset),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    badge,
                    Padding(padding: _tileText, child: statusWidget),
                  ],
                ),
              )
            : SizedBox(
                height: height,
                child: DashboardBlock(
                  radius: DashboardCorner.tab,
                  padding: EdgeInsetsDirectional.fromSTEB(
                    cellInset,
                    0,
                    compact ? 6 : 12,
                    0,
                  ),
                  child: Row(
                    spacing: compact ? 5 : 8,
                    children: [
                      badge,
                      Expanded(child: statusWidget),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _CheckAllButton extends StatelessWidget {
  const _CheckAllButton({required this.loading, required this.onPressed});

  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const SizedBox.square(
        dimension: 32,
        child: Center(child: ActivityIndicator(size: 18)),
      );
    }
    return DashboardIconButton(
      glyph: AppGlyphs.bolt,
      tooltip: context.appLocalizations.serviceCheckAll,
      onPressed: onPressed,
    );
  }
}
