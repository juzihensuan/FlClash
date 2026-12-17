import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/workspace/data/rule_resource_catalog.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/workspace_controller.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RuleResourceCatalogSheet extends ConsumerStatefulWidget {
  const RuleResourceCatalogSheet({super.key});

  @override
  ConsumerState<RuleResourceCatalogSheet> createState() =>
      _RuleResourceCatalogSheetState();
}

class _RuleResourceCatalogSheetState
    extends ConsumerState<RuleResourceCatalogSheet> {
  String _query = '';
  final Set<String> _busyIds = {};

  Future<void> _install(RuleResourceCatalogEntry entry) async {
    setState(() => _busyIds.add(entry.id));
    try {
      final res = entry.toResource(isBuiltin: false);
      ref.read(workspaceProvider.notifier).upsertRuleResource(res);
      await ref.read(workspaceControllerProvider).downloadRuleResource(res);
      if (!mounted) return;
      dialogs.showBanner(
        '${entry.name}: ${context.appLocalizations.wsDownloadedStatus}',
        level: BannerLevel.info,
      );
    } catch (error) {
      if (!mounted) return;
      dialogs.showBanner(error.toString(), level: BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busyIds.remove(entry.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final existingTags = ref.watch(
      workspaceProvider.select(
        (ws) => ws.ruleResources.map((r) => r.normalizedTag).toSet(),
      ),
    );
    final q = _query.trim().toLowerCase();
    final items = extendedRuleResourceCatalog.where((e) {
      if (q.isEmpty) return true;
      return e.id.toLowerCase().contains(q) || e.name.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      title: l.wsAddFromCatalog,
      searchState: AppBarSearchState(
        onSearch: (v) => setState(() => _query = v),
      ),
      body: Builder(
        builder: (context) => CustomScrollView(
          slivers: [
            SliverPadding(
              padding: context.listInsets.page().copyWith(
                top: context.sectionsTopPadding,
                bottom: 20 + context.bottomInset,
              ),
              sliver: generateSliverSection<RuleResourceCatalogEntry>(
                items: items,
                itemBuilder: (entry) {
                  final exists = existingTags.contains(entry.id);
                  final busy = _busyIds.contains(entry.id);
                  return DecorationListItem(
                    title: Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${entry.id} · ${entry.category.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      spacing: 8,
                      children: [
                        if (exists)
                          const SelectionCheck()
                        else if (busy)
                          const ActivityIndicator(size: 16)
                        else
                          TonalButton(
                            label: l.wsDownloadNow,
                            onPressed: () => unawaited(_install(entry)),
                          ),
                      ],
                    ),
                    onPressed: (exists || busy)
                        ? null
                        : () => unawaited(_install(entry)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AddCustomRuleResourceSheet extends ConsumerStatefulWidget {
  const AddCustomRuleResourceSheet({super.key});

  @override
  ConsumerState<AddCustomRuleResourceSheet> createState() =>
      _AddCustomRuleResourceSheetState();
}

class _AddCustomRuleResourceSheetState
    extends ConsumerState<AddCustomRuleResourceSheet> {
  final _urlCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  RuleResourceBehavior _behavior = RuleResourceBehavior.domain;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _onUrlChanged(String value) {
    final derived = deriveResourceMetaFromUrl(value);
    if (_nameCtrl.text.trim().isEmpty) {
      _nameCtrl.text = derived.name;
    }
    setState(() => _behavior = derived.behavior);
  }

  Future<void> _submit() async {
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
      await ref
          .read(workspaceControllerProvider)
          .addCustomRuleResource(
            url: url,
            customName: _nameCtrl.text,
            behaviorOverride: _behavior,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
    return FormPage(
      title: l.wsAddCustomUrl,
      saveLabel: l.wsDownloadNow,
      saving: _saving,
      error: _error,
      onSave: _submit,
      children: [
        generateSection(
          footer: l.wsCustomUrlHint,
          last: true,
          items: [
            FormRow(
              title: l.url,
              trailing: FormRowTextField(
                controller: _urlCtrl,
                hintText: 'https://...',
                keyboardType: TextInputType.url,
                autocorrect: false,
                onChanged: _onUrlChanged,
              ),
            ),
            FormRow(
              title: l.name,
              trailing: FormRowTextField(
                controller: _nameCtrl,
                hintText: l.optional,
              ),
            ),
            ListItem<RuleResourceBehavior>.options(
              title: Text(l.wsRuleBehavior),
              options: RuleResourceBehavior.values,
              value: _behavior,
              textBuilder: (b) => b.name.toUpperCase(),
              onChanged: (b) => setState(() => _behavior = b),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> showResourceRefsAlert(
  BuildContext context, {
  required RuleResource resource,
  required List<RuleResourceRef> refs,
}) {
  final lines = refs.map((r) => '• [${r.kind.name}] ${r.label}').join('\n');
  return dialogs.showAlert(
    title: resource.name,
    message: TextSpan(text: lines),
  );
}
