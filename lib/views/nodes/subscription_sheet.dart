import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/workspace_controller.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SubscriptionHeaderCard extends StatelessWidget {
  const SubscriptionHeaderCard({
    super.key,
    required this.subscription,
    required this.nodeCount,
    required this.refreshing,
    required this.onRefresh,
    required this.onEdit,
    required this.onDelete,
  });

  final NodeSubscription subscription;
  final int nodeCount;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final l = context.appLocalizations;
    final info = subscription.userInfo;
    final ratio = info?.usedRatio;

    return Padding(
      padding: context.listInsets.page(top: 6, bottom: 8),
      child: generateSection(
        atTop: true,
        items: [
          ListItem(
            leading: const GlyphIcon(AppGlyphs.cloudDownload),
            title: Text(
              subscription.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${l.lastUpdated}: ${formatIsoShort(subscription.lastUpdated)} · $nodeCount ${l.nodes}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 4,
              children: [
                if (refreshing)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: ActivityIndicator(size: 16),
                  )
                else
                  DetailButton(
                    glyph: AppGlyphs.refresh,
                    tooltip: l.wsRefreshSubscription,
                    onPressed: onRefresh,
                  ),
                DetailButton(
                  glyph: AppGlyphs.edit,
                  tooltip: l.wsEditSubscription,
                  onPressed: onEdit,
                ),
                DetailButton(
                  glyph: AppGlyphs.delete,
                  tooltip: l.delete,
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
          if (info != null && info.total > 0)
            DecorationListItem(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  LinearProgressIndicator(value: ratio ?? 0),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          l.wsSubscriptionQuota(
                            formatByteSize(info.used),
                            formatByteSize(info.total),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                      if (info.expire > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          formatIsoShort(
                            DateTime.fromMillisecondsSinceEpoch(
                              info.expire * 1000,
                            ).toIso8601String(),
                          ),
                          maxLines: 1,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          if (subscription.lastError != null &&
              subscription.lastError!.isNotEmpty)
            DecorationListItem(
              leading: GlyphIcon(AppGlyphs.warning, color: cs.error),
              title: Text(
                subscription.lastError!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.error),
              ),
            ),
        ],
      ),
    );
  }
}

class SubscriptionEditSheet extends ConsumerStatefulWidget {
  const SubscriptionEditSheet({super.key, this.existing});

  final NodeSubscription? existing;

  @override
  ConsumerState<SubscriptionEditSheet> createState() =>
      _SubscriptionEditSheetState();
}

class _SubscriptionEditSheetState extends ConsumerState<SubscriptionEditSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _uaCtrl;
  late bool _autoUpdate;
  late bool _updateViaProxy;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final sub = widget.existing;
    _nameCtrl = TextEditingController(text: sub?.name ?? '');
    _urlCtrl = TextEditingController(text: sub?.url ?? '');
    _uaCtrl = TextEditingController(text: sub?.userAgent ?? '');
    _autoUpdate = sub?.autoUpdate ?? true;
    _updateViaProxy = sub?.updateViaProxy ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _uaCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final url = _urlCtrl.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      setState(() => _error = context.appLocalizations.invalidLinkTip);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final controller = ref.read(workspaceControllerProvider);
      if (widget.existing == null) {
        final sub = await controller.addAndFetchSubscription(
          name: _nameCtrl.text,
          url: url,
          userAgent: _uaCtrl.text,
          autoUpdate: _autoUpdate,
          updateViaProxy: _updateViaProxy,
        );
        if (!mounted) return;
        final count = ref
            .read(workspaceProvider)
            .nodesForSubscription(sub.id)
            .length;
        dialogs.showBanner(
          context.appLocalizations.wsSubscriptionUpdated(count),
          level: BannerLevel.info,
        );
        Navigator.of(context).pop(sub);
      } else {
        final updated = widget.existing!.copyWith(
          name: _nameCtrl.text.trim().isEmpty
              ? widget.existing!.name
              : _nameCtrl.text.trim(),
          url: url,
          autoUpdate: _autoUpdate,
          updateViaProxy: _updateViaProxy,
          userAgent: _uaCtrl.text.trim().isEmpty ? null : _uaCtrl.text.trim(),
          clearUserAgent: _uaCtrl.text.trim().isEmpty,
        );
        ref.read(workspaceProvider.notifier).upsertSubscription(updated);
        if (!mounted) return;
        Navigator.of(context).pop(updated);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final isEdit = widget.existing != null;
    return FormPage(
      title: isEdit ? l.wsEditSubscription : l.wsAddSubscription,
      onSave: _save,
      saving: _saving,
      error: _error,
      children: [
        generateSection(
          title: l.wsBasicInfo,
          items: [
            FormRow(
              title: l.name,
              trailing: FormRowTextField(
                controller: _nameCtrl,
                hintText: l.optional,
                textInputAction: TextInputAction.next,
              ),
            ),
            FormRow(
              title: l.url,
              trailing: FormRowTextField(
                controller: _urlCtrl,
                hintText: 'https://...',
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.next,
              ),
            ),
            FormRow(
              title: l.wsCustomUserAgent,
              trailing: FormRowTextField(
                controller: _uaCtrl,
                hintText: 'FlClash/v0.9.6.1',
                autocorrect: false,
                textInputAction: TextInputAction.done,
              ),
            ),
          ],
        ),
        generateSection(
          title: l.options,
          last: true,
          items: [
            ListItem.toggle(
              title: Text(l.wsAutoUpdate),
              value: _autoUpdate,
              onChanged: (v) => setState(() => _autoUpdate = v),
            ),
            ListItem.toggle(
              title: Text(l.wsUpdateViaProxy),
              value: _updateViaProxy,
              onChanged: (v) => setState(() => _updateViaProxy = v),
            ),
          ],
        ),
      ],
    );
  }
}
