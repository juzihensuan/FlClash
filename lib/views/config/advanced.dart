import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/config/dns.dart';
import 'package:fl_clash/views/config/mitm.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AdvancedConfigView extends ConsumerWidget {
  const AdvancedConfigView({super.key, this.isAndroid});

  final bool? isAndroid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final isAndroid = this.isAndroid ?? system.isAndroid;
    final items = [
      ListItem.open(
        title: Text(appLocalizations.network),
        leading: const GlyphIcon(AppGlyphs.key),
        widget: BaseScaffold(
          title: appLocalizations.network,
          body: const NetworkListView(),
        ),
      ),
      ListItem.open(
        title: const Text('DNS'),
        leading: const GlyphIcon(AppGlyphs.dns),
        widget: const DnsView(),
      ),
    ];
    return Scaffold(
      title: appLocalizations.advancedConfig,
      isLoading: ref.watch(loadingProvider(LoadingTag.mitm)),
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        children: [
          generateSection(items: items),
          generateSection(
            title: appLocalizations.meshNetworks,
            items: const [TailscaleEntry()],
          ),
          generateSection(
            title: appLocalizations.mitm,
            footer: isAndroid ? appLocalizations.mitmAndroidRootDesc : null,
            last: true,
            items: [
              const MitmEnableItem(),
              const MitmModulesItem(),
              const MitmHostnameItem(),
              ListItem.open(
                title: Text(appLocalizations.options),
                leading: const GlyphIcon(AppGlyphs.sliders),
                widget: MitmOptionsView(isAndroid: isAndroid),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
