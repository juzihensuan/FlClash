import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/routing/routing_pickers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _emojiChoices = [
  '📦',
  '🌐',
  '🎬',
  '💬',
  '🤖',
  '🎮',
  '🛠️',
  '🎵',
  '📱',
  '💻',
  '🔒',
  '⚡',
];

class CustomAppSheet extends ConsumerStatefulWidget {
  const CustomAppSheet({super.key, this.existing});

  final AppRoutingEntry? existing;

  @override
  ConsumerState<CustomAppSheet> createState() => _CustomAppSheetState();
}

class _CustomAppSheetState extends ConsumerState<CustomAppSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _procCtrl;
  late final TextEditingController _geositeCtrl;
  late final TextEditingController _geoipCtrl;
  late String _emoji;
  late AppCategory _category;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _procCtrl = TextEditingController(text: (e?.processNames ?? []).join('\n'));
    _geositeCtrl = TextEditingController(
      text: (e?.geositeTags ?? []).join(', '),
    );
    _geoipCtrl = TextEditingController(text: (e?.geoipTags ?? []).join(', '));
    _emoji = e?.emoji ?? '📦';
    _category = e?.category ?? AppCategory.custom;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _procCtrl.dispose();
    _geositeCtrl.dispose();
    _geoipCtrl.dispose();
    super.dispose();
  }

  List<String> _splitInput(String raw) {
    return raw
        .split(RegExp(r'[\r\n,]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
  }

  Future<void> _pickProcess() async {
    final proc = await showProcessPickerSheet(context);
    if (proc == null || !mounted) return;
    final list = _splitInput(_procCtrl.text);
    if (!list.contains(proc.name)) {
      list.add(proc.name);
      _procCtrl.text = list.join('\n');
    }
    if (_nameCtrl.text.trim().isEmpty) {
      _nameCtrl.text = proc.name.replaceAll(
        RegExp(r'\.exe$', caseSensitive: false),
        '',
      );
    }
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    final procs = _splitInput(_procCtrl.text);
    final geosite = _splitInput(_geositeCtrl.text);
    final geoip = _splitInput(_geoipCtrl.text);
    if (name.isEmpty) {
      setState(() {
        _error = context.appLocalizations.emptyTip(
          context.appLocalizations.name,
        );
      });
      return;
    }
    if (procs.isEmpty && geosite.isEmpty && geoip.isEmpty) {
      setState(() {
        _error = context.appLocalizations.emptyTip(
          context.appLocalizations.wsAppProcesses,
        );
      });
      return;
    }
    final entry =
        (widget.existing ??
                AppRoutingEntry(
                  id: '',
                  name: name,
                  category: _category,
                  isBuiltin: false,
                ))
            .copyWith(
              name: name,
              category: _category,
              emoji: _emoji,
              processNames: procs,
              geositeTags: geosite,
              geoipTags: geoip,
            );
    ref.read(workspaceProvider.notifier).upsertAppEntry(entry);
    Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return FormPage(
      title: widget.existing == null ? l.wsAddCustomApp : l.wsEditCustomApp,
      onSave: _save,
      error: _error,
      children: [
        generateSection(
          title: l.wsBasicInfo,
          items: [
            FormRow(
              title: l.name,
              trailing: FormRowTextField(
                controller: _nameCtrl,
                hintText: l.required,
              ),
            ),
            ListItem<String>.options(
              title: Text(l.wsAppEmoji),
              options: _emojiChoices,
              value: _emojiChoices.contains(_emoji)
                  ? _emoji
                  : _emojiChoices.first,
              textBuilder: (v) => v,
              onChanged: (v) => setState(() => _emoji = v),
            ),
            ListItem<AppCategory>.options(
              title: Text(l.contentKind),
              options: AppCategory.values,
              value: _category,
              textBuilder: (cat) => appCategoryLabel(l, cat),
              onChanged: (cat) => setState(() => _category = cat),
            ),
          ],
        ),
        generateSection(
          title: l.wsAppProcesses,
          actions: [
            IconButtonData(
              glyph: AppGlyphs.search,
              tooltip: l.wsPickProcess,
              onPressed: () => unawaited(_pickProcess()),
            ),
          ],
          items: [
            DecorationListItem(
              title: TextField(
                controller: _procCtrl,
                minLines: 2,
                maxLines: 5,
                style: AppTextStyle.footnote.of(context),
                decoration: const InputDecoration.collapsed(
                  border: NoInputBorder(),
                  hintText: 'chrome.exe\nDiscord.exe',
                ),
              ),
            ),
          ],
        ),
        generateSection(
          title: l.wsAppDetails,
          last: true,
          items: [
            FormRow(
              title: l.wsAppGeosite,
              trailing: FormRowTextField(
                controller: _geositeCtrl,
                hintText: 'discord, openai',
                autocorrect: false,
              ),
            ),
            FormRow(
              title: l.wsAppGeoip,
              trailing: FormRowTextField(
                controller: _geoipCtrl,
                hintText: 'telegram, netflix',
                autocorrect: false,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String appCategoryLabel(AppLocalizations l, AppCategory category) {
  return switch (category) {
    AppCategory.video => l.wsCategoryVideo,
    AppCategory.social => l.wsCategorySocial,
    AppCategory.ai => l.wsCategoryAi,
    AppCategory.tools => l.wsCategoryTools,
    AppCategory.game => l.wsCategoryGame,
    AppCategory.custom => l.wsCategoryCustom,
  };
}
