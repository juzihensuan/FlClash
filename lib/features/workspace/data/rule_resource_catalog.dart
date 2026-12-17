import 'package:fl_clash/features/workspace/models/routing_models.dart';

const metaRulesDatRawBase =
    'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/';

const List<String> githubMirrorPresets = [
  'https://gh-proxy.org/',
  'https://hk.gh-proxy.org/',
  'https://cdn.gh-proxy.org/',
  'https://edgeone.gh-proxy.org/',
];

const List<int> ruleResourceAutoUpdateHourOptions = [0, 6, 12, 24, 72, 168];

class RuleResourceCatalogEntry {
  const RuleResourceCatalogEntry({
    required this.id,
    required this.name,
    required this.category,
    required this.repoPath,
    required this.behavior,
  });

  final String id;
  final String name;
  final RuleResourceCategory category;
  final String repoPath;
  final RuleResourceBehavior behavior;

  String get sourceUrl => '$metaRulesDatRawBase$repoPath';

  String get fileName => '$id.mrs';

  RuleResource toResource({bool isBuiltin = false}) {
    return RuleResource(
      id: isBuiltin ? 'builtin:$id' : id,
      name: name,
      category: category,
      sourceUrl: sourceUrl,
      fileName: fileName,
      format: RuleResourceFormat.mrs,
      behavior: behavior,
      isBuiltin: isBuiltin,
    );
  }
}

RuleResourceCatalogEntry _geosite(String name) {
  return RuleResourceCatalogEntry(
    id: 'geosite-$name',
    name: name,
    category: RuleResourceCategory.geosite,
    repoPath: 'geo/geosite/$name.mrs',
    behavior: RuleResourceBehavior.domain,
  );
}

RuleResourceCatalogEntry _geoip(String name) {
  return RuleResourceCatalogEntry(
    id: 'geoip-$name',
    name: name,
    category: RuleResourceCategory.geoip,
    repoPath: 'geo/geoip/$name.mrs',
    behavior: RuleResourceBehavior.ipcidr,
  );
}

RuleResourceCatalogEntry _geositeLite(String name) {
  return RuleResourceCatalogEntry(
    id: 'geosite-lite-$name',
    name: '$name (lite)',
    category: RuleResourceCategory.geositeLite,
    repoPath: 'geo-lite/geosite/$name.mrs',
    behavior: RuleResourceBehavior.domain,
  );
}

RuleResourceCatalogEntry _geoipLite(String name) {
  return RuleResourceCatalogEntry(
    id: 'geoip-lite-$name',
    name: '$name (lite)',
    category: RuleResourceCategory.geoipLite,
    repoPath: 'geo-lite/geoip/$name.mrs',
    behavior: RuleResourceBehavior.ipcidr,
  );
}

final List<RuleResourceCatalogEntry> builtinGeoCatalog = [
  _geosite('cn'),
  _geosite('geolocation-!cn'),
  _geoip('cn'),
  _geosite('youtube'),
  _geosite('netflix'),
  _geosite('tiktok'),
  _geosite('telegram'),
  _geosite('twitter'),
  _geosite('instagram'),
  _geosite('openai'),
  _geosite('anthropic'),
  _geosite('category-ai-!cn'),
  _geosite('google'),
  _geosite('github'),
  _geosite('spotify'),
  _geosite('steam'),
  _geosite('epicgames'),
  _geosite('riot'),
  _geosite('disney'),
  _geosite('private'),
  _geoip('netflix'),
  _geoip('telegram'),
  _geoip('twitter'),
  _geoip('private'),
  _geosite('category-ir'),
  _geosite('category-ru'),
  _geoip('ir'),
  _geoip('ru'),
];

final List<RuleResourceCatalogEntry> extendedRuleResourceCatalog = [
  ...builtinGeoCatalog,
  _geosite('category-ads-all'),
  _geosite('apple'),
  _geosite('microsoft'),
  _geosite('bilibili'),
  _geosite('discord'),
  _geosite('cloudflare'),
  _geosite('amazon'),
  _geosite('paypal'),
  _geosite('twitch'),
  _geosite('reddit'),
  _geosite('wikipedia'),
  _geoip('us'),
  _geoip('jp'),
  _geoip('hk'),
  _geoip('tw'),
  _geoip('sg'),
  _geoip('google'),
  _geoip('cloudflare'),
  _geoip('facebook'),
  _geositeLite('cn'),
  _geositeLite('geolocation-!cn'),
  _geoipLite('cn'),
];

List<RuleResource> defaultBuiltinRuleResources() {
  return builtinGeoCatalog.map((e) => e.toResource(isBuiltin: true)).toList();
}

List<RuleResource> mergeBuiltinRuleResources(List<RuleResource> existing) {
  final byId = <String, RuleResource>{for (final res in existing) res.id: res};
  final merged = <RuleResource>[];
  for (final entry in builtinGeoCatalog) {
    final builtinId = 'builtin:${entry.id}';
    final saved = byId.remove(builtinId);
    if (saved != null) {
      merged.add(
        entry
            .toResource(isBuiltin: true)
            .copyWith(
              size: saved.size,
              downloadedAt: saved.downloadedAt,
              lastError: saved.lastError,
            ),
      );
    } else {
      merged.add(entry.toResource(isBuiltin: true));
    }
  }
  for (final res in existing) {
    if (!res.isBuiltin && byId.containsKey(res.id)) {
      merged.add(res);
    }
  }
  return merged;
}

({
  RuleResourceCategory category,
  String name,
  RuleResourceFormat format,
  RuleResourceBehavior behavior,
})
deriveResourceMetaFromUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  final path = uri?.path ?? url.split('?').first.split('#').first;
  final segs = path.split('/').where((s) => s.isNotEmpty).toList();
  var base = segs.isEmpty ? 'rule' : Uri.decodeComponent(segs.last);
  final lower = base.toLowerCase();

  final format = lower.endsWith('.mrs')
      ? RuleResourceFormat.mrs
      : (lower.endsWith('.yaml') || lower.endsWith('.yml'))
      ? RuleResourceFormat.yaml
      : RuleResourceFormat.text;

  base = base.replaceAll(
    RegExp(r'\.(mrs|srs|yaml|yml|txt|list|json)$', caseSensitive: false),
    '',
  );
  if (base.isEmpty) base = 'rule';

  final geoMatch = RegExp(
    r'/(geo|geo-lite)/(geosite|geoip)/',
    caseSensitive: false,
  ).firstMatch(path);
  if (geoMatch != null) {
    final lite = geoMatch.group(1)!.toLowerCase() == 'geo-lite';
    final isIp = geoMatch.group(2)!.toLowerCase() == 'geoip';
    final category = switch ((lite, isIp)) {
      (true, true) => RuleResourceCategory.geoipLite,
      (true, false) => RuleResourceCategory.geositeLite,
      (false, true) => RuleResourceCategory.geoip,
      (false, false) => RuleResourceCategory.geosite,
    };
    return (
      category: category,
      name: base,
      format: format,
      behavior: isIp
          ? RuleResourceBehavior.ipcidr
          : RuleResourceBehavior.domain,
    );
  }

  final behavior = format == RuleResourceFormat.mrs
      ? (base.toLowerCase().contains('ip')
            ? RuleResourceBehavior.ipcidr
            : RuleResourceBehavior.domain)
      : RuleResourceBehavior.classical;

  return (
    category: RuleResourceCategory.custom,
    name: base.replaceAll(RegExp(r'[^\w.-]+'), '_'),
    format: format,
    behavior: behavior,
  );
}
