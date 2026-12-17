import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/workspace/data/latency_presets.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LatencyTestUrlItem extends ConsumerWidget {
  const LatencyTestUrlItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final configured = ref.watch(
      patchClashConfigProvider.select((state) => state.testUrl),
    );
    final effective = configured.trim().isNotEmpty
        ? configured.trim()
        : defaultTestUrl;
    return ListItem.open(
      title: Text(l.wsLatencyTestUrl),
      subtitle: Text(effective, maxLines: 1, overflow: TextOverflow.ellipsis),
      widget: const LatencyTestUrlView(),
    );
  }
}

class LatencyTestUrlView extends ConsumerStatefulWidget {
  const LatencyTestUrlView({super.key});

  @override
  ConsumerState<LatencyTestUrlView> createState() => _LatencyTestUrlViewState();
}

class _LatencyTestUrlViewState extends ConsumerState<LatencyTestUrlView> {
  String get _selected {
    final raw = ref.read(patchClashConfigProvider).testUrl.trim();
    return raw.isNotEmpty ? raw : defaultTestUrl;
  }

  List<String> get _customEntries => visibleCustomTestUrls(
    ref.read(workspaceProvider).savedTestUrls,
    _selected,
  );

  void _select(String url) {
    final normalized = url.trim();
    if (!isValidLatencyTestUrl(normalized)) return;
    ref.read(patchClashConfigProvider.notifier).update((state) {
      final keys = Set<GeneralOverrideKey>.from(state.generalOverrideKeys)
        ..add(GeneralOverrideKey.testUrl);
      return state.copyWith(testUrl: normalized, generalOverrideKeys: keys);
    });
  }

  Future<String?> _showUrlDialog([String? existing]) async {
    final l = context.appLocalizations;
    final allExisting = {...builtinLatencyTestUrls, ..._customEntries};
    final res = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: existing == null ? l.add : l.edit,
        value: existing ?? 'https://',
        labelText: l.wsLatencyTestUrl,
        hintText: 'https://www.gstatic.com/generate_204',
        keyboardType: TextInputType.url,
        inputFormatters: [
          FilteringTextInputFormatter.singleLineFormatter,
          ...TextInputLimits.limit(TextInputLimits.url),
        ],
        validator: (value) {
          final next = value?.trim() ?? '';
          if (next.isEmpty) {
            return l.emptyTip(l.wsLatencyTestUrl);
          }
          if (!isValidLatencyTestUrl(next)) {
            return l.wsLatencyTestUrlInvalid;
          }
          if (next != existing && allExisting.contains(next)) {
            return l.existsTip(l.wsLatencyTestUrl);
          }
          return null;
        },
      ),
    );
    return res?.trim();
  }

  Future<void> _handleAdd() async {
    final next = await _showUrlDialog();
    if (!mounted || next == null) return;
    ref.read(workspaceProvider.notifier).addSavedTestUrl(next);
    _select(next);
  }

  Future<void> _handleEdit(String existing) async {
    final next = await _showUrlDialog(existing);
    if (!mounted || next == null || next == existing) return;
    final updated = [
      for (final item in _customEntries) item == existing ? next : item,
    ];
    ref.read(workspaceProvider.notifier).setSavedTestUrls(updated);
    if (_selected == existing) {
      _select(next);
    }
  }

  Future<void> _handleDelete(String url) async {
    final l = context.appLocalizations;
    final res = await dialogs.showMessage(
      title: l.tip,
      message: TextSpan(text: l.deleteTip(l.wsLatencyTestUrl)),
      destructive: true,
      confirmText: l.delete,
    );
    if (!mounted || res != true) return;
    final remaining = _customEntries.where((item) => item != url).toList();
    ref.read(workspaceProvider.notifier).setSavedTestUrls(remaining);
    if (_selected == url) {
      _select(defaultTestUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final rawSelected = ref.watch(
      patchClashConfigProvider.select((state) => state.testUrl),
    );
    final selected = rawSelected.trim().isNotEmpty
        ? rawSelected.trim()
        : defaultTestUrl;
    final saved = ref.watch(
      workspaceProvider.select((state) => state.savedTestUrls),
    );
    final customUrls = visibleCustomTestUrls(saved, selected);

    return Scaffold(
      title: l.wsLatencyTestUrl,
      actions: [
        IconButton(
          tooltip: l.add,
          onPressed: _handleAdd,
          icon: const GlyphIcon(AppGlyphs.addCircle),
        ),
      ],
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(
            title: l.wsLatencyTestUrlPresets,
            footer: l.wsLatencyTestUrlDesc,
            items: [
              for (final url in builtinLatencyTestUrls)
                DecorationListItem(
                  isSelected: url == selected,
                  leading: SelectionCheck(visible: url == selected),
                  title: Text(
                    url,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => _select(url),
                ),
            ],
          ),
          generateSection(
            title: l.wsLatencyTestUrlCustom,
            last: true,
            items: [
              if (customUrls.isEmpty)
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.addCircle),
                  title: Text(l.add),
                  onTap: _handleAdd,
                )
              else
                for (final url in customUrls)
                  ContextMenuRegion(
                    menuItems: [
                      PopupMenuItem(
                        glyph: AppGlyphs.edit,
                        label: l.edit,
                        onPressed: () => _handleEdit(url),
                      ),
                      PopupMenuItem(
                        danger: true,
                        glyph: AppGlyphs.delete,
                        label: l.delete,
                        onPressed: () => _handleDelete(url),
                      ),
                    ],
                    child: DecorationListItem(
                      isSelected: url == selected,
                      leading: SelectionCheck(visible: url == selected),
                      title: Text(
                        url,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: DetailButton(
                        glyph: AppGlyphs.edit,
                        tooltip: l.edit,
                        onPressed: () => _handleEdit(url),
                      ),
                      onPressed: () => _select(url),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
