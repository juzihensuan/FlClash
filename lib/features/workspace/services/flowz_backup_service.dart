import 'dart:convert';

import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/features/workspace/data/app_presets.dart';
import 'package:fl_clash/features/workspace/data/rule_resource_catalog.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/services/flowz_server_converter.dart';
import 'package:fl_clash/features/workspace/workspace_compiler.dart';

part 'flowz_backup_merge.dart';

enum FlowZBackupCategory {
  manualNodes,
  meshNodes,
  subscriptions,
  customRules,
  appRules,
}

class ParsedFlowZBackup {
  const ParsedFlowZBackup({
    this.version = '1.0',
    this.appVersion,
    this.platform,
    this.exportedAt,
    this.isLegacy = false,
    this.manualNodes = const [],
    this.meshNodes = const [],
    this.tailscaleConfig,
    this.tailscaleServerIds = const {},
    this.subscriptions = const [],
    this.subscriptionNodes = const [],
    this.rules = const [],
    this.ruleResources = const [],
    this.appEntries = const [],
    this.appRoutingEnabled,
    this.selectedServerId,
    this.disabledCrossPlatformRuleCount = 0,
    this.warnings = const [],
  });

  final String version;
  final String? appVersion;
  final String? platform;
  final String? exportedAt;
  final bool isLegacy;
  final List<ManagedNode> manualNodes;
  final List<ManagedNode> meshNodes;
  final FlowZTailscaleRestore? tailscaleConfig;
  final Set<String> tailscaleServerIds;
  final List<NodeSubscription> subscriptions;
  final List<ManagedNode> subscriptionNodes;
  final List<FlowRule> rules;
  final List<RuleResource> ruleResources;
  final List<AppRoutingEntry> appEntries;
  final bool? appRoutingEnabled;
  final String? selectedServerId;
  final int disabledCrossPlatformRuleCount;
  final List<String> warnings;

  int get meshCount => meshNodes.length + (tailscaleConfig != null ? 1 : 0);

  bool hasCategoryData(FlowZBackupCategory category) {
    return switch (category) {
      FlowZBackupCategory.manualNodes => manualNodes.isNotEmpty,
      FlowZBackupCategory.meshNodes => meshCount > 0,
      FlowZBackupCategory.subscriptions =>
        subscriptions.isNotEmpty || subscriptionNodes.isNotEmpty,
      FlowZBackupCategory.customRules =>
        rules.isNotEmpty || ruleResources.isNotEmpty,
      FlowZBackupCategory.appRules =>
        appEntries.isNotEmpty || appRoutingEnabled != null,
    };
  }

  Set<FlowZBackupCategory> get defaultSelectedCategories => {
    for (final cat in FlowZBackupCategory.values)
      if (hasCategoryData(cat)) cat,
  };
}

bool looksLikeFlowZBackup(String raw) {
  final trimmed = raw.trimLeft();
  if (!trimmed.startsWith('{')) return false;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) return false;
    final map = Map<String, dynamic>.from(decoded);
    if (map['config'] is Map) {
      final cfg = Map<String, dynamic>.from(map['config'] as Map);
      return cfg.containsKey('servers') ||
          cfg.containsKey('subscriptions') ||
          cfg.containsKey('customRules') ||
          cfg.containsKey('appRules') ||
          cfg.containsKey('regionRouting') ||
          cfg.containsKey('proxyMode');
    }
    return map['servers'] is List ||
        map['customRules'] is List ||
        map['subscriptions'] is List;
  } catch (_) {
    return false;
  }
}

ParsedFlowZBackup parseFlowZBackup(
  String raw, {
  String currentPlatform = 'win32',
}) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) {
    throw const FormatException('Root JSON is not an object');
  }
  final root = Map<String, dynamic>.from(decoded);
  final bool isLegacy;
  final Map<String, dynamic> cfg;
  if (root['config'] is Map) {
    isLegacy = false;
    cfg = Map<String, dynamic>.from(root['config'] as Map);
  } else if (root['servers'] is List ||
      root['customRules'] is List ||
      root['subscriptions'] is List) {
    isLegacy = true;
    cfg = root;
  } else {
    throw const FormatException('Not a valid FlowZ backup structure');
  }

  final platform = root['platform']?.toString();
  final crossPlatform =
      platform != null && platform.isNotEmpty && platform != currentPlatform;
  final warnings = <String>[];

  final serverData = _parseServers(cfg['servers'], warnings);
  final subscriptions = _parseSubscriptions(cfg['subscriptions']);
  final resourceData = _parseResources(cfg['ruleResources']);
  final rulesData = _parseRules(
    cfg['customRules'],
    cfg['customRuleSets'],
    resourceData,
    crossPlatform: crossPlatform,
    warnings: warnings,
  );
  final appEntries = _parseAppRouting(cfg['appRules'], cfg['customAppPresets']);

  return ParsedFlowZBackup(
    version: root['version']?.toString() ?? '1.0',
    appVersion: root['appVersion']?.toString(),
    platform: platform,
    exportedAt: root['exportedAt']?.toString(),
    isLegacy: isLegacy,
    manualNodes: serverData.manualNodes,
    meshNodes: serverData.meshNodes,
    tailscaleConfig: serverData.tailscaleConfig,
    tailscaleServerIds: serverData.tailscaleIds,
    subscriptions: subscriptions,
    subscriptionNodes: serverData.subscriptionNodes,
    rules: rulesData.rules,
    ruleResources: resourceData,
    appEntries: appEntries,
    appRoutingEnabled: cfg['appRoutingEnabled'] is bool
        ? cfg['appRoutingEnabled'] as bool
        : null,
    selectedServerId: cfg['selectedServerId']?.toString(),
    disabledCrossPlatformRuleCount: rulesData.disabledCrossPlatform,
    warnings: warnings,
  );
}

({
  List<ManagedNode> manualNodes,
  List<ManagedNode> meshNodes,
  List<ManagedNode> subscriptionNodes,
  FlowZTailscaleRestore? tailscaleConfig,
  Set<String> tailscaleIds,
})
_parseServers(dynamic rawServers, List<String> warnings) {
  final manual = <ManagedNode>[];
  final mesh = <ManagedNode>[];
  final subNodes = <ManagedNode>[];
  final tsIds = <String>{};
  FlowZTailscaleRestore? tailscale;

  if (rawServers is! List) {
    return (
      manualNodes: manual,
      meshNodes: mesh,
      subscriptionNodes: subNodes,
      tailscaleConfig: tailscale,
      tailscaleIds: tsIds,
    );
  }

  for (final item in rawServers) {
    if (item is! Map) continue;
    final map = Map<String, dynamic>.from(item);
    final res = convertFlowZServer(map);
    if (res.warning != null) warnings.add(res.warning!);
    if (res.tailscale != null) {
      tailscale ??= res.tailscale;
      final id = map['id']?.toString();
      if (id != null && id.isNotEmpty) tsIds.add(id);
      continue;
    }
    final node = res.node;
    if (node == null) continue;
    if (node.subscriptionId != null && node.subscriptionId!.isNotEmpty) {
      subNodes.add(node);
    } else if (node.isMesh) {
      mesh.add(node);
    } else {
      manual.add(node);
    }
  }

  return (
    manualNodes: manual,
    meshNodes: mesh,
    subscriptionNodes: subNodes,
    tailscaleConfig: tailscale,
    tailscaleIds: tsIds,
  );
}

List<NodeSubscription> _parseSubscriptions(dynamic rawSubs) {
  if (rawSubs is! List) return const [];
  final out = <NodeSubscription>[];
  for (final item in rawSubs) {
    if (item is! Map) continue;
    final m = Map<String, dynamic>.from(item);
    final url = m['url']?.toString().trim() ?? '';
    if (url.isEmpty) continue;
    final ui = m['userInfo'] is Map
        ? Map<String, dynamic>.from(m['userInfo'] as Map)
        : null;
    out.add(
      NodeSubscription(
        id: m['id']?.toString().isNotEmpty == true
            ? m['id'].toString()
            : 'sub_$uniqueId',
        name: m['name']?.toString().trim().isNotEmpty == true
            ? m['name'].toString().trim()
            : Uri.tryParse(url)?.host ?? 'Subscription',
        url: url,
        autoUpdate: m['autoUpdate'] != false,
        updateViaProxy: m['updateViaProxy'] == true,
        userAgent: m['userAgent']?.toString().trim().isNotEmpty == true
            ? m['userAgent'].toString().trim()
            : null,
        lastUpdated: m['lastUpdated']?.toString(),
        createdAt:
            m['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
        etag: m['etag']?.toString(),
        lastModified: m['lastModified']?.toString(),
        hasProviders: m['hasProviders'] == true,
        userInfo: ui == null ? null : SubscriptionUserInfo.fromJson(ui),
      ),
    );
  }
  return out;
}

String rewriteFlowZRuleUrl(String url) {
  final trimmed = url.trim();
  if (!trimmed.endsWith('.srs')) return trimmed;
  final metaSing = RegExp(
    r'^(https://raw\.githubusercontent\.com/MetaCubeX/meta-rules-dat/)(?:refs/heads/)?sing/(.+)\.srs$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (metaSing != null) {
    return '${metaSing.group(1)}meta/${metaSing.group(2)}.mrs';
  }
  final sagerGeoSite = RegExp(
    r'^https://raw\.githubusercontent\.com/SagerNet/sing-geosite/(?:refs/heads/)?rule-set/geosite-(.+)\.srs$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (sagerGeoSite != null) {
    return 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/${sagerGeoSite.group(1)}.mrs';
  }
  final sagerGeoIp = RegExp(
    r'^https://raw\.githubusercontent\.com/SagerNet/sing-geoip/(?:refs/heads/)?rule-set/geoip-(.+)\.srs$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (sagerGeoIp != null) {
    return 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip/${sagerGeoIp.group(1)}.mrs';
  }
  return trimmed;
}

List<RuleResource> _parseResources(dynamic rawResources) {
  if (rawResources is! List) return <RuleResource>[];
  final out = <RuleResource>[];
  for (final item in rawResources) {
    if (item is! Map) continue;
    final m = Map<String, dynamic>.from(item);
    final id = m['id']?.toString() ?? '';
    final rawUrl = m['sourceUrl']?.toString().trim() ?? '';
    if (id.isEmpty || rawUrl.isEmpty) continue;
    final rewrittenUrl = rewriteFlowZRuleUrl(rawUrl);
    final rawCat = (m['category']?.toString() ?? 'custom').toLowerCase();
    final cat = rawCat.startsWith('geosite')
        ? RuleResourceCategory.geosite
        : rawCat.startsWith('geoip')
        ? RuleResourceCategory.geoip
        : RuleResourceCategory.custom;
    final derived = deriveResourceMetaFromUrl(rewrittenUrl);
    final isMrs = rewrittenUrl.toLowerCase().endsWith('.mrs');
    final format = isMrs ? RuleResourceFormat.mrs : derived.format;
    final ext = switch (format) {
      RuleResourceFormat.mrs => 'mrs',
      RuleResourceFormat.yaml => 'yaml',
      RuleResourceFormat.text => 'txt',
    };
    final behavior = cat == RuleResourceCategory.geoip
        ? RuleResourceBehavior.ipcidr
        : cat == RuleResourceCategory.geosite
        ? RuleResourceBehavior.domain
        : derived.behavior;
    out.add(
      RuleResource(
        id: id,
        name: m['name']?.toString().trim().isNotEmpty == true
            ? m['name'].toString().trim()
            : derived.name,
        category: cat,
        sourceUrl: rewrittenUrl,
        fileName: '${id.replaceAll(':', '_')}.$ext',
        format: format,
        behavior: behavior,
        isBuiltin: id.startsWith('builtin:'),
      ),
    );
  }
  return out;
}

FlowConditionType? _mapFlowZConditionType(String raw) {
  return switch (raw) {
    'domain' => FlowConditionType.domain,
    'domainSuffix' => FlowConditionType.domainSuffix,
    'domainKeyword' => FlowConditionType.domainKeyword,
    'domainRegex' => FlowConditionType.domainRegex,
    'ipCidr' => FlowConditionType.ipCidr,
    'sourceIpCidr' => FlowConditionType.sourceIpCidr,
    'port' => FlowConditionType.port,
    'sourcePort' => FlowConditionType.sourcePort,
    'processName' => FlowConditionType.processName,
    'processPath' => FlowConditionType.processPath,
    'geosite' => FlowConditionType.geosite,
    'geoip' => FlowConditionType.geoip,
    'ruleSet' => FlowConditionType.ruleSet,
    _ => null,
  };
}

({List<FlowRule> rules, int disabledCrossPlatform}) _parseRules(
  dynamic rawRules,
  dynamic rawCustomRuleSets,
  List<RuleResource> resources, {
  required bool crossPlatform,
  required List<String> warnings,
}) {
  final rules = <FlowRule>[];
  var disabledCrossPlatform = 0;

  if (rawRules is List) {
    for (final item in rawRules) {
      if (item is! Map) continue;
      final parsed = _parseSingleFlowZRule(
        Map<String, dynamic>.from(item),
        crossPlatform: crossPlatform,
        warnings: warnings,
      );
      if (parsed == null) continue;
      rules.add(parsed.rule);
      if (parsed.disabledByPlatform) disabledCrossPlatform++;
    }
  }

  if (rawCustomRuleSets is List) {
    _appendCustomRuleSets(rawCustomRuleSets, resources, rules);
  }
  return (rules: rules, disabledCrossPlatform: disabledCrossPlatform);
}

({FlowRule rule, bool disabledByPlatform})? _parseSingleFlowZRule(
  Map<String, dynamic> m, {
  required bool crossPlatform,
  required List<String> warnings,
}) {
  final conds = _extractRuleConditions(m, warnings);
  if (conds.isEmpty) return null;

  final isProcessRule = conds.any(
    (c) =>
        c.type == FlowConditionType.processName ||
        c.type == FlowConditionType.processPath,
  );
  var enabled = m['enabled'] != false;
  var disabledByPlatform = false;
  if (crossPlatform && isProcessRule && enabled) {
    enabled = false;
    disabledByPlatform = true;
  }

  return (
    rule: FlowRule(
      id: m['id']?.toString().isNotEmpty == true
          ? m['id'].toString()
          : 'rule_$uniqueId',
      conditions: conds,
      logic: FlowRuleLogic.fromJson(m['combineMode']?.toString()),
      action: FlowRuleAction.fromJson(m['action']?.toString()),
      targetNodeId: m['targetServerId']?.toString(),
      enabled: enabled,
      bypassFakeIp: m['bypassFakeIP'] == true || m['bypassFakeIp'] == true,
      remarks: m['remarks']?.toString() ?? '',
    ),
    disabledByPlatform: disabledByPlatform,
  );
}

List<String> _normalizeConditionValues(
  FlowConditionType type,
  List<String> values,
  List<String> warnings,
) {
  if (type == FlowConditionType.ipCidr ||
      type == FlowConditionType.sourceIpCidr) {
    final out = <String>[];
    for (final raw in values) {
      final normalized = normalizeCidrRuleValue(raw);
      if (normalized != null) {
        out.add(normalized);
      } else {
        warnings.add('Skipped invalid IP/CIDR "$raw"');
      }
    }
    return out;
  }
  if (type == FlowConditionType.port || type == FlowConditionType.sourcePort) {
    final out = <String>[];
    for (final raw in values) {
      final normalized = normalizePortRuleValue(raw);
      if (normalized != null) {
        out.add(normalized);
      } else {
        warnings.add('Skipped invalid port "$raw"');
      }
    }
    return out;
  }
  return values;
}

List<FlowRuleCondition> _extractRuleConditions(
  Map<String, dynamic> m,
  List<String> warnings,
) {
  List<String> parseStrings(dynamic raw) => raw is List
      ? raw.map((v) => v.toString().trim()).where((v) => v.isNotEmpty).toList()
      : const [];

  final conds = <FlowRuleCondition>[];
  if (m['conditions'] is List && (m['conditions'] as List).isNotEmpty) {
    for (final rawCond in m['conditions'] as List) {
      if (rawCond is! Map) continue;
      final type = _mapFlowZConditionType(rawCond['type']?.toString() ?? '');
      if (type == null) {
        warnings.add('Skipped unsupported rule condition: ${rawCond['type']}');
        continue;
      }
      final vals = _normalizeConditionValues(
        type,
        parseStrings(rawCond['values']),
        warnings,
      );
      if (vals.isNotEmpty) {
        conds.add(FlowRuleCondition(type: type, values: vals));
      }
    }
    return conds;
  }
  if (m['type'] is String) {
    final type = _mapFlowZConditionType(m['type'] as String);
    if (type != null) {
      final vals = _normalizeConditionValues(
        type,
        parseStrings(m['values']),
        warnings,
      );
      if (vals.isNotEmpty) {
        conds.add(FlowRuleCondition(type: type, values: vals));
      }
    }
    return conds;
  }
  final domains = parseStrings(m['domains']);
  final ips = _normalizeConditionValues(
    FlowConditionType.ipCidr,
    parseStrings(m['ipCidr']),
    warnings,
  );
  if (domains.isNotEmpty) {
    conds.add(
      FlowRuleCondition(type: FlowConditionType.domainSuffix, values: domains),
    );
  }
  if (ips.isNotEmpty) {
    conds.add(FlowRuleCondition(type: FlowConditionType.ipCidr, values: ips));
  }
  return conds;
}

void _appendCustomRuleSets(
  List<dynamic> rawCustomRuleSets,
  List<RuleResource> resources,
  List<FlowRule> rules,
) {
  final existingResIds = resources.map((r) => r.id).toSet();
  for (final item in rawCustomRuleSets) {
    if (item is! Map) continue;
    final m = Map<String, dynamic>.from(item);
    final url = m['url']?.toString().trim() ?? '';
    if (url.isEmpty) continue;
    final id = m['id']?.toString().isNotEmpty == true
        ? m['id'].toString()
        : 'res_$uniqueId';
    final rewritten = rewriteFlowZRuleUrl(url);
    final derived = deriveResourceMetaFromUrl(rewritten);
    final name = m['name']?.toString().trim().isNotEmpty == true
        ? m['name'].toString().trim()
        : derived.name;
    if (!existingResIds.contains(id)) {
      final ext = switch (derived.format) {
        RuleResourceFormat.mrs => 'mrs',
        RuleResourceFormat.yaml => 'yaml',
        RuleResourceFormat.text => 'txt',
      };
      resources.add(
        RuleResource(
          id: id,
          name: name,
          category: derived.category,
          sourceUrl: rewritten,
          fileName: '${id.replaceAll(':', '_')}.$ext',
          format: derived.format,
          behavior: derived.behavior,
          isBuiltin: false,
        ),
      );
      existingResIds.add(id);
    }
    rules.add(
      FlowRule(
        id: 'rule_$id',
        conditions: [
          FlowRuleCondition(
            type: FlowConditionType.ruleSet,
            values: ['res:$id'],
          ),
        ],
        action: FlowRuleAction.fromJson(m['action']?.toString()),
        enabled: m['enabled'] != false,
        remarks: name,
      ),
    );
  }
}

List<AppRoutingEntry> _parseAppRouting(
  dynamic rawAppRules,
  dynamic rawCustomPresets,
) {
  final ruleById = <String, Map<String, dynamic>>{};
  if (rawAppRules is List) {
    for (final item in rawAppRules) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final appId = m['appId']?.toString();
      if (appId != null && appId.isNotEmpty) {
        ruleById[appId] = m;
      }
    }
  }

  final out = <AppRoutingEntry>[];
  final seen = <String>{};

  for (final preset in builtinAppPresets) {
    final rule = ruleById[preset.id];
    if (rule == null) continue;
    seen.add(preset.id);
    out.add(
      preset.copyWith(
        enabled: rule['enabled'] == true,
        action: FlowRuleAction.fromJson(rule['action']?.toString()),
        targetNodeId: rule['targetServerId']?.toString(),
        clearTargetNodeId: rule['targetServerId'] == null,
      ),
    );
  }

  if (rawCustomPresets is List) {
    for (final item in rawCustomPresets) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final id = m['id']?.toString().isNotEmpty == true
          ? m['id'].toString()
          : 'custom-$uniqueId';
      if (seen.contains(id)) continue;
      seen.add(id);
      final rule = ruleById[id];
      final catName = (m['category']?.toString() ?? 'custom').toLowerCase();
      final cat = AppCategory.fromJson(catName);
      out.add(
        AppRoutingEntry(
          id: id,
          name: m['name']?.toString().trim().isNotEmpty == true
              ? m['name'].toString().trim()
              : id,
          category: cat,
          emoji: m['emoji']?.toString().isNotEmpty == true
              ? m['emoji'].toString()
              : '📦',
          isBuiltin: false,
          enabled: rule?['enabled'] == true,
          action: FlowRuleAction.fromJson(rule?['action']?.toString()),
          targetNodeId: rule?['targetServerId']?.toString(),
          processNames: m['processNames'] is List
              ? (m['processNames'] as List).map((e) => e.toString()).toList()
              : const [],
          geositeTags: m['geositeTags'] is List
              ? (m['geositeTags'] as List).map((e) => e.toString()).toList()
              : const [],
          geoipTags: m['geoipTags'] is List
              ? (m['geoipTags'] as List).map((e) => e.toString()).toList()
              : const [],
        ),
      );
    }
  }
  return out;
}
