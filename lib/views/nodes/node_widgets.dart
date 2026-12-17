import 'package:circle_flags/circle_flags.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

class NodeFlagBadge extends StatelessWidget {
  const NodeFlagBadge({super.key, required this.name, this.size = 20});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final code = detectCountryCode(name);
    if (code != null) {
      return SizedBox(
        width: size,
        height: size,
        child: CircleFlag(code, size: size),
      );
    }
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: context.colorScheme.surfaceContainerHighest,
        shape: AppShape.circle,
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: GlyphIcon(
            AppGlyphs.proxies,
            size: size * 0.6,
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class ProtocolPill extends StatelessWidget {
  const ProtocolPill({super.key, required this.protocol});

  final String protocol;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return TonalChip(
      label: customProxyTypeLabel(protocol),
      color: cs.secondaryContainer,
      foregroundColor: cs.onSecondaryContainer,
    );
  }
}

class LatencyPill extends StatelessWidget {
  const LatencyPill({
    super.key,
    required this.delayMs,
    required this.testing,
    this.onTap,
  });

  final int? delayMs;
  final bool testing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final l = context.appLocalizations;

    if (testing) {
      return const SizedBox(
        width: 18,
        height: 18,
        child: Center(child: ActivityIndicator(size: 14)),
      );
    }

    if (delayMs == null) {
      return HoverTooltip(
        message: l.wsTestLatency,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: GlyphIcon(
              AppGlyphs.bolt,
              size: 15,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final text = delayMs! < 0 ? l.wsNodeTimeout : '$delayMs ms';
    final color = cs.delayColor(delayMs) ?? cs.onSurfaceVariant;

    return HoverTooltip(
      message: l.wsTestLatency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            text,
            maxLines: 1,
            style: AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(color: color),
          ),
        ),
      ),
    );
  }
}

class PendingChangesBanner extends StatelessWidget {
  const PendingChangesBanner({super.key, required this.onApply});

  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final l = context.appLocalizations;
    return Padding(
      padding: context.listInsets.page(top: 6, bottom: 4),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: cs.primaryContainer,
          shape: AppShape.lg,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 10,
            children: [
              GlyphIcon(AppGlyphs.info, size: 18, color: cs.onPrimaryContainer),
              Expanded(
                child: Text(
                  l.wsPendingChanges,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onPrimaryContainer),
                ),
              ),
              TonalButton(label: l.wsApplyNow, onPressed: onApply),
            ],
          ),
        ),
      ),
    );
  }
}

String formatByteSize(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  return '${value.toStringAsFixed(unitIndex == 0 ? 0 : 2)} ${units[unitIndex]}';
}

String formatIsoShort(String? iso) {
  if (iso == null || iso.isEmpty) return '--';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${pad(dt.month)}-${pad(dt.day)} ${pad(dt.hour)}:${pad(dt.minute)}';
}
