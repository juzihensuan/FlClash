import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/parsers/node_import_parser.dart';
import 'package:fl_clash/features/workspace/workspace_controller.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LocalImportSheet extends ConsumerStatefulWidget {
  const LocalImportSheet({super.key, this.initialText});

  final String? initialText;

  @override
  ConsumerState<LocalImportSheet> createState() => _LocalImportSheetState();
}

class _LocalImportSheetState extends ConsumerState<LocalImportSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  final Map<String, TextEditingController> _renameCtrls = {};
  ImportParseResult _parsed = const ImportParseResult();
  List<ManagedNode> _previewNodes = [];
  bool _importProviders = true;
  bool _importing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialText?.trim();
    if (initial != null && initial.isNotEmpty) {
      _inputCtrl.text = initial;
      _reparse(initial);
    }
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    for (final ctrl in _renameCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _reparse(String text) {
    final result = parseImportContent(text);
    for (final ctrl in _renameCtrls.values) {
      ctrl.dispose();
    }
    _renameCtrls.clear();
    for (final node in result.nodes) {
      _renameCtrls[node.id] = TextEditingController(text: node.name);
    }
    setState(() {
      _parsed = result;
      _previewNodes = List<ManagedNode>.from(result.nodes);
      _error = null;
    });
  }

  Future<void> _pickFile() async {
    final picked = await picker.pickerFile();
    final filePath = picked?.path;
    if (filePath == null || filePath.isEmpty) return;
    final content = await File(filePath).readAsString();
    _inputCtrl.text = content;
    _reparse(content);
  }

  void _removePreviewNode(String id) {
    _renameCtrls.remove(id)?.dispose();
    setState(() {
      _previewNodes.removeWhere((n) => n.id == id);
    });
  }

  Future<void> _confirmImport() async {
    final totalCount =
        _previewNodes.length +
        (_importProviders ? _parsed.subscriptions.length : 0);
    if (totalCount == 0) {
      setState(() => _error = context.appLocalizations.importConfigInvalid);
      return;
    }
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final finalNodes = _previewNodes.map((node) {
        final editedName = _renameCtrls[node.id]?.text.trim();
        final name = (editedName != null && editedName.isNotEmpty)
            ? editedName
            : node.name;
        return node.copyWith(
          name: name,
          config: {...node.config, 'name': name},
        );
      }).toList();

      if (finalNodes.isNotEmpty) {
        ref.read(workspaceProvider.notifier).addNodes(finalNodes);
      }
      if (_importProviders && _parsed.subscriptions.isNotEmpty) {
        final ctrl = ref.read(workspaceControllerProvider);
        for (final sub in _parsed.subscriptions) {
          unawaited(
            ctrl
                .addAndFetchSubscription(name: sub.name, url: sub.url)
                .catchError(
                  (_) => NodeSubscription(
                    id: '',
                    name: sub.name,
                    url: sub.url,
                    createdAt: DateTime.now().toIso8601String(),
                  ),
                ),
          );
        }
      }
      if (!mounted) return;
      dialogs.showBanner(
        context.appLocalizations.wsSubscriptionUpdated(finalNodes.length),
        level: BannerLevel.info,
      );
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final cs = context.colorScheme;
    final totalCount =
        _previewNodes.length +
        (_importProviders ? _parsed.subscriptions.length : 0);

    return FormPage(
      title: l.wsLocalImport,
      saveLabel: l.wsImportConfirm(totalCount),
      saving: _importing,
      error: _error,
      onSave: _confirmImport,
      actions: [
        IconButtonData(
          glyph: AppGlyphs.importFile,
          tooltip: l.wsPickFile,
          onPressed: _pickFile,
        ),
      ],
      children: [
        generateSection(
          title: l.content,
          footer: l.wsImportHint,
          items: [
            DecorationListItem(
              title: TextField(
                controller: _inputCtrl,
                minLines: 4,
                maxLines: 8,
                onChanged: _reparse,
                style: AppTextStyle.footnote.of(context),
                decoration: InputDecoration.collapsed(
                  border: const NoInputBorder(),
                  hintText: l.wsImportHint,
                ),
              ),
            ),
          ],
        ),
        if (_parsed.format != ImportFormat.unknown)
          generateSection(
            items: [
              ListItem(
                leading: const GlyphIcon(AppGlyphs.info),
                title: Text(
                  l.wsImportSummary(
                    _parsed.format.name.toUpperCase(),
                    _previewNodes.length,
                  ),
                ),
                subtitle: _parsed.warnings.isEmpty
                    ? null
                    : Text(
                        _parsed.warnings.take(3).join('\n'),
                        style: TextStyle(color: cs.error),
                      ),
              ),
              if (_parsed.subscriptions.isNotEmpty)
                ListItem.toggle(
                  title: Text(
                    l.wsImportProvidersHint(_parsed.subscriptions.length),
                  ),
                  value: _importProviders,
                  onChanged: (v) => setState(() => _importProviders = v),
                ),
            ],
          ),
        if (_previewNodes.isNotEmpty)
          generateSection(
            title: l.wsParsePreview,
            last: true,
            items: [
              for (final node in _previewNodes)
                DecorationListItem(
                  leading: hasFlagEmoji(node.name)
                      ? null
                      : NodeFlagBadge(name: node.name, size: 22),
                  title: TextField(
                    controller: _renameCtrls[node.id],
                    maxLines: 1,
                    style: AppTextStyle.body.of(context),
                    decoration: InputDecoration.collapsed(
                      border: const NoInputBorder(),
                      hintText: node.endpointDisplay,
                    ),
                  ),
                  subtitle: Text(
                    '${customProxyTypeLabel(node.protocol)} · ${node.endpointDisplay}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: EntryButton.remove(
                    onPressed: () => _removePreviewNode(node.id),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
