import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:path/path.dart' as p;

const workspaceProxyGroupName = 'PROXY';
const _reservedOutboundNames = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
  'GLOBAL',
  'PROXY',
  'TAILSCALE',
};

class CompiledWorkspaceConfig {
  const CompiledWorkspaceConfig({
    required this.rawConfig,
    required this.ruleProviders,
    required this.nodeIdToCompiledName,
    required this.compiledNameToNodeId,
    required this.selectedProxyName,
    required this.extraFakeIpFilters,
  });

  final Map<String, dynamic> rawConfig;
  final Map<String, dynamic> ruleProviders;
  final Map<String, String> nodeIdToCompiledName;
  final Map<String, String> compiledNameToNodeId;
  final String selectedProxyName;
  final List<String> extraFakeIpFilters;
}

CompiledWorkspaceConfig compileWorkspaceConfig(
  WorkspaceState state, {
  required bool tailscaleEnabled,
  required String ruleResourcesDir,
  bool Function(String path)? fileExists,
}) {
  final exists =
      fileExists ??
      ((path) {
        final f = File(path);
        return f.existsSync() && f.lengthSync() > 0;
      });

  final nodeIdToName = <String, String>{};
  final nameToNodeId = <String, String>{};
  final usedNames = Set<String>.from(_reservedOutboundNames);

  final enabledNodes = state.nodes
      .where((n) => n.enabled && _isCompilableProxyConfig(n.config))
      .toList();
  for (final node in enabledNodes) {
    final uniqueName = _allocateUniqueName(node.name, usedNames);
    nodeIdToName[node.id] = uniqueName;
    nameToNodeId[uniqueName] = node.id;
  }
  if (tailscaleEnabled) {
    nodeIdToName[tailscaleExitNodeId] = 'TAILSCALE';
    nameToNodeId['TAILSCALE'] = tailscaleExitNodeId;
  }

  final compiledProxies = <Map<String, dynamic>>[];
  final nodeById = {for (final n in enabledNodes) n.id: n};
  for (final node in enabledNodes) {
    final compiledName = nodeIdToName[node.id]!;
    final map = _sanitizeProxyConfig(node.config, compiledName);
    final detourId = node.detourId;
    if (detourId != null &&
        detourId.isNotEmpty &&
        !_hasDetourCycle(node.id, nodeById) &&
        nodeIdToName.containsKey(detourId)) {
      map['dialer-proxy'] = nodeIdToName[detourId]!;
    } else {
      map.remove('dialer-proxy');
    }
    compiledProxies.add(map);
  }

  final groupMembers = <String>[
    for (final node in enabledNodes) nodeIdToName[node.id]!,
    if (tailscaleEnabled) 'TAILSCALE',
    if (enabledNodes.isEmpty && !tailscaleEnabled) 'DIRECT',
  ];

  final selectedProxyName =
      nodeIdToName[state.selectedNodeId] ??
      (groupMembers.isNotEmpty ? groupMembers.first : 'DIRECT');

  final ruleProviders = <String, dynamic>{};
  final resourcesById = {for (final r in state.ruleResources) r.id: r};
  final resourcesByTag = <String, RuleResource>{
    for (final r in state.ruleResources) r.normalizedTag: r,
  };

  String? ensureProvider(RuleResource res) {
    final filePath = p.join(ruleResourcesDir, res.fileName);
    if (!exists(filePath)) return null;
    final providerKey = _sanitizeProviderKey(res.normalizedTag);
    ruleProviders.putIfAbsent(providerKey, () {
      return {
        'type': 'file',
        'behavior': res.behavior.name,
        'format': res.format.name,
        'path': filePath,
      };
    });
    return providerKey;
  }

  String resolveTarget(FlowRuleAction action, String? targetNodeId) {
    return switch (action) {
      FlowRuleAction.direct => 'DIRECT',
      FlowRuleAction.block => 'REJECT',
      FlowRuleAction.proxy =>
        nodeIdToName[targetNodeId] ?? workspaceProxyGroupName,
    };
  }

  final rules = <String>[];
  final extraFakeIpFilters = <String>[];

  if (state.bypassLan) {
    rules.add('GEOIP,private,DIRECT,no-resolve');
    rules.add('GEOSITE,private,DIRECT');
  }

  for (final rule in state.rules) {
    if (!rule.enabled || rule.conditions.isEmpty) continue;
    final target = resolveTarget(rule.action, rule.targetNodeId);
    if (rule.bypassFakeIp) {
      _collectFakeIpBypassDomains(rule, extraFakeIpFilters);
    }
    _emitFlowRule(
      rule: rule,
      target: target,
      resourcesById: resourcesById,
      resourcesByTag: resourcesByTag,
      ensureProvider: ensureProvider,
      out: rules,
    );
  }

  if (state.appRoutingEnabled) {
    for (final app in state.appEntries) {
      if (!app.enabled) continue;
      final target = resolveTarget(app.action, app.targetNodeId);
      for (final proc in app.processNames) {
        final trimmed = proc.trim();
        if (trimmed.isNotEmpty) {
          rules.add('PROCESS-NAME,$trimmed,$target');
        }
      }
      for (final tag in app.geositeTags) {
        _emitGeoRule(
          kind: 'geosite',
          tag: tag,
          target: target,
          resourcesByTag: resourcesByTag,
          ensureProvider: ensureProvider,
          out: rules,
        );
      }
      for (final tag in app.geoipTags) {
        _emitGeoRule(
          kind: 'geoip',
          tag: tag,
          target: target,
          resourcesByTag: resourcesByTag,
          ensureProvider: ensureProvider,
          out: rules,
        );
      }
    }
  }

  if (state.regionRouting.enabled) {
    final rr = state.regionRouting;
    final localTarget = rr.reverse ? workspaceProxyGroupName : 'DIRECT';
    final foreignTarget = rr.reverse ? 'DIRECT' : workspaceProxyGroupName;
    for (final tag in rr.region.localGeositeTags) {
      _emitGeoRule(
        kind: 'geosite',
        tag: tag,
        target: localTarget,
        resourcesByTag: resourcesByTag,
        ensureProvider: ensureProvider,
        out: rules,
      );
    }
    for (final tag in rr.region.localGeoipTags) {
      _emitGeoRule(
        kind: 'geoip',
        tag: tag,
        target: localTarget,
        resourcesByTag: resourcesByTag,
        ensureProvider: ensureProvider,
        out: rules,
      );
    }
    for (final tag in rr.region.foreignGeositeTags) {
      _emitGeoRule(
        kind: 'geosite',
        tag: tag,
        target: foreignTarget,
        resourcesByTag: resourcesByTag,
        ensureProvider: ensureProvider,
        out: rules,
      );
    }
  }

  final finalTarget =
      (state.regionRouting.enabled && state.regionRouting.reverse)
      ? 'DIRECT'
      : workspaceProxyGroupName;
  rules.add('MATCH,$finalTarget');

  final rawConfig = <String, dynamic>{
    'unified-delay': true,
    'tcp-concurrent': true,
    'proxies': compiledProxies,
    'proxy-groups': [
      {
        'name': workspaceProxyGroupName,
        'type': 'select',
        'proxies': groupMembers,
      },
    ],
    'rules': rules,
  };

  return CompiledWorkspaceConfig(
    rawConfig: rawConfig,
    ruleProviders: ruleProviders,
    nodeIdToCompiledName: nodeIdToName,
    compiledNameToNodeId: nameToNodeId,
    selectedProxyName: selectedProxyName,
    extraFakeIpFilters: extraFakeIpFilters.toSet().toList(),
  );
}

String _allocateUniqueName(String rawName, Set<String> used) {
  final sanitized = rawName.replaceAll(RegExp(r'[\r\n,]+'), ' ').trim();
  final base = sanitized.isEmpty ? 'Node' : sanitized;
  if (!used.contains(base)) {
    used.add(base);
    return base;
  }
  var idx = 2;
  while (used.contains('$base #$idx')) {
    idx++;
  }
  final candidate = '$base #$idx';
  used.add(candidate);
  return candidate;
}

bool _hasDetourCycle(String startId, Map<String, ManagedNode> nodesById) {
  final visited = <String>{startId};
  var curr = nodesById[startId]?.detourId;
  while (curr != null && curr.isNotEmpty) {
    if (!visited.add(curr)) return true;
    curr = nodesById[curr]?.detourId;
  }
  return false;
}

String _sanitizeProviderKey(String raw) {
  return raw.replaceAll(RegExp(r'[^A-Za-z0-9._!-]'), '_');
}

void _collectFakeIpBypassDomains(FlowRule rule, List<String> out) {
  for (final cond in rule.conditions) {
    for (final raw in cond.values) {
      final v = raw.trim();
      if (v.isEmpty) continue;
      switch (cond.type) {
        case FlowConditionType.domain:
          out.add(v);
        case FlowConditionType.domainSuffix:
          out.add(v.startsWith('.') ? '+$v' : '+.$v');
        case FlowConditionType.domainKeyword:
          out.add('*$v*');
        default:
          break;
      }
    }
  }
}

void _emitGeoRule({
  required String kind,
  required String tag,
  required String target,
  required Map<String, RuleResource> resourcesByTag,
  required String? Function(RuleResource) ensureProvider,
  required List<String> out,
}) {
  final cleanTag = tag.trim().toLowerCase();
  if (cleanTag.isEmpty) return;
  final fullTag = '$kind-$cleanTag';
  final res = resourcesByTag[fullTag];
  if (res != null) {
    final providerKey = ensureProvider(res);
    if (providerKey != null) {
      final noResolve = kind == 'geoip' ? ',no-resolve' : '';
      out.add('RULE-SET,$providerKey,$target$noResolve');
      return;
    }
  }
  if (kind == 'geoip') {
    out.add('GEOIP,$cleanTag,$target,no-resolve');
  } else {
    out.add('GEOSITE,$cleanTag,$target');
  }
}

void _emitFlowRule({
  required FlowRule rule,
  required String target,
  required Map<String, RuleResource> resourcesById,
  required Map<String, RuleResource> resourcesByTag,
  required String? Function(RuleResource) ensureProvider,
  required List<String> out,
}) {
  final validConditions = rule.conditions
      .where((c) => c.values.any((v) => v.trim().isNotEmpty))
      .toList();
  if (validConditions.isEmpty) return;

  if (rule.logic == FlowRuleLogic.and && validConditions.length > 1) {
    final clauses = <String>[];
    for (final cond in validConditions) {
      final atomClauses = _conditionToClauses(
        cond,
        resourcesById: resourcesById,
        resourcesByTag: resourcesByTag,
        ensureProvider: ensureProvider,
      );
      if (atomClauses.isEmpty) return;
      if (atomClauses.length == 1) {
        clauses.add('(${atomClauses.first})');
      } else {
        final joined = atomClauses.map((c) => '($c)').join(',');
        clauses.add('(OR,($joined))');
      }
    }
    out.add('AND,(${clauses.join(',')}),$target');
    return;
  }

  for (final cond in validConditions) {
    final atomClauses = _conditionToClauses(
      cond,
      resourcesById: resourcesById,
      resourcesByTag: resourcesByTag,
      ensureProvider: ensureProvider,
    );
    for (final clause in atomClauses) {
      if (clause.endsWith(',no-resolve')) {
        final base = clause.substring(0, clause.length - ',no-resolve'.length);
        out.add('$base,$target,no-resolve');
      } else {
        out.add('$clause,$target');
      }
    }
  }
}

List<String> _conditionToClauses(
  FlowRuleCondition cond, {
  required Map<String, RuleResource> resourcesById,
  required Map<String, RuleResource> resourcesByTag,
  required String? Function(RuleResource) ensureProvider,
}) {
  final clauses = <String>[];
  for (final raw in cond.values) {
    final v = raw.trim();
    if (v.isEmpty) continue;
    switch (cond.type) {
      case FlowConditionType.domain:
        final clean = _cleanCsvToken(v);
        if (clean.isNotEmpty) clauses.add('DOMAIN,$clean');
      case FlowConditionType.domainSuffix:
        final stripped = v.startsWith('.') ? v.substring(1) : v;
        final clean = _cleanCsvToken(stripped);
        if (clean.isNotEmpty) clauses.add('DOMAIN-SUFFIX,$clean');
      case FlowConditionType.domainKeyword:
        final clean = _cleanCsvToken(v);
        if (clean.isNotEmpty) clauses.add('DOMAIN-KEYWORD,$clean');
      case FlowConditionType.domainRegex:
        if (_isValidRegex(v)) clauses.add('DOMAIN-REGEX,$v');
      case FlowConditionType.ipCidr:
        final cidr = normalizeCidrRuleValue(v);
        if (cidr != null) {
          final type = cidr.contains(':') ? 'IP-CIDR6' : 'IP-CIDR';
          clauses.add('$type,$cidr,no-resolve');
        }
      case FlowConditionType.sourceIpCidr:
        final cidr = normalizeCidrRuleValue(v);
        if (cidr != null) clauses.add('SRC-IP-CIDR,$cidr');
      case FlowConditionType.port:
        final portSpec = normalizePortRuleValue(v);
        if (portSpec != null) clauses.add('DST-PORT,$portSpec');
      case FlowConditionType.sourcePort:
        final portSpec = normalizePortRuleValue(v);
        if (portSpec != null) clauses.add('SRC-PORT,$portSpec');
      case FlowConditionType.processName:
        final clean = _cleanCsvToken(v);
        if (clean.isNotEmpty) clauses.add('PROCESS-NAME,$clean');
      case FlowConditionType.processPath:
        final clean = _cleanCsvToken(v);
        if (clean.isNotEmpty) clauses.add('PROCESS-PATH,$clean');
      case FlowConditionType.geosite:
        final clean = _cleanCsvToken(v).toLowerCase();
        if (clean.isEmpty) continue;
        final res = resourcesByTag['geosite-$clean'];
        final providerKey = res == null ? null : ensureProvider(res);
        if (providerKey != null) {
          clauses.add('RULE-SET,$providerKey');
        } else {
          clauses.add('GEOSITE,$clean');
        }
      case FlowConditionType.geoip:
        final clean = _cleanCsvToken(v).toLowerCase();
        if (clean.isEmpty) continue;
        final res = resourcesByTag['geoip-$clean'];
        final providerKey = res == null ? null : ensureProvider(res);
        if (providerKey != null) {
          clauses.add('RULE-SET,$providerKey,no-resolve');
        } else {
          clauses.add('GEOIP,$clean,no-resolve');
        }
      case FlowConditionType.ruleSet:
        final resId = v.startsWith('res:') ? v.substring('res:'.length) : v;
        final res = resourcesById[resId] ?? resourcesByTag[resId];
        if (res == null) continue;
        final providerKey = ensureProvider(res);
        if (providerKey != null) {
          final suffix = res.behavior == RuleResourceBehavior.ipcidr
              ? ',no-resolve'
              : '';
          clauses.add('RULE-SET,$providerKey$suffix');
        } else if (res.isBuiltin) {
          final norm = res.normalizedTag;
          if (norm.startsWith('geosite-')) {
            clauses.add('GEOSITE,${norm.substring('geosite-'.length)}');
          } else if (norm.startsWith('geoip-')) {
            clauses.add('GEOIP,${norm.substring('geoip-'.length)},no-resolve');
          }
        }
    }
  }
  return clauses;
}

String? normalizeCidrRuleValue(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final slash = trimmed.indexOf('/');
  if (slash < 0) {
    final addr = InternetAddress.tryParse(trimmed);
    if (addr == null) return null;
    final prefix = addr.type == InternetAddressType.IPv6 ? 128 : 32;
    return '${addr.address}/$prefix';
  }
  final ipPart = trimmed.substring(0, slash).trim();
  final prefixPart = trimmed.substring(slash + 1).trim();
  final addr = InternetAddress.tryParse(ipPart);
  final prefix = int.tryParse(prefixPart);
  if (addr == null || prefix == null) return null;
  final maxPrefix = addr.type == InternetAddressType.IPv6 ? 128 : 32;
  if (prefix < 0 || prefix > maxPrefix) return null;
  return '${addr.address}/$prefix';
}

String? normalizePortRuleValue(String raw) {
  final normalized = raw.trim().replaceAll(':', '-');
  if (normalized.isEmpty) return null;
  final segments = normalized.split('/');
  final out = <String>[];
  for (final seg in segments) {
    final s = seg.trim();
    if (s.isEmpty) return null;
    final dash = s.indexOf('-');
    if (dash < 0) {
      final p = int.tryParse(s);
      if (p == null || p < 1 || p > 65535) return null;
      out.add('$p');
    } else {
      final a = int.tryParse(s.substring(0, dash).trim());
      final b = int.tryParse(s.substring(dash + 1).trim());
      if (a == null || b == null || a < 1 || b > 65535 || a > b) return null;
      out.add('$a-$b');
    }
  }
  return out.isEmpty ? null : out.join('/');
}

String _cleanCsvToken(String raw) =>
    raw.replaceAll(RegExp(r'[\r\n,]+'), '').trim();

bool _isValidRegex(String pattern) {
  try {
    RegExp(pattern);
    return true;
  } catch (_) {
    return false;
  }
}

bool _isCompilableProxyConfig(Map<String, dynamic> cfg) {
  final type = (cfg['type']?.toString() ?? '').trim().toLowerCase();
  if (type.isEmpty) return false;
  final server = (cfg['server']?.toString() ?? '').trim();
  if (server.isEmpty && cfg['peers'] is! List) return false;
  final portVal = cfg['port'];
  final port = portVal is int
      ? portVal
      : portVal is num
      ? portVal.toInt()
      : int.tryParse(portVal?.toString() ?? '') ?? 0;
  final hasPorts = (cfg['ports']?.toString() ?? '').trim().isNotEmpty;
  if ((port <= 0 || port > 65535) &&
      !(type == 'hysteria2' && hasPorts) &&
      cfg['peers'] is! List) {
    return false;
  }
  switch (type) {
    case 'vless':
    case 'vmess':
      return (cfg['uuid']?.toString() ?? '').trim().isNotEmpty;
    case 'trojan':
    case 'anytls':
    case 'ss':
      return (cfg['password']?.toString() ?? '').trim().isNotEmpty;
    case 'wireguard':
      return (cfg['private-key']?.toString() ?? '').trim().isNotEmpty;
    case 'snell':
      return (cfg['psk']?.toString() ?? '').trim().isNotEmpty;
    case 'tuic':
      final token = (cfg['token']?.toString() ?? '').trim();
      final uuid = (cfg['uuid']?.toString() ?? '').trim();
      final pwd = (cfg['password']?.toString() ?? '').trim();
      return token.isNotEmpty || (uuid.isNotEmpty && pwd.isNotEmpty);
    default:
      return true;
  }
}

Map<String, dynamic> _sanitizeProxyConfig(
  Map<String, dynamic> raw,
  String compiledName,
) {
  final map = Map<String, dynamic>.from(raw)..['name'] = compiledName;
  final type = (map['type']?.toString() ?? '').trim().toLowerCase();
  final rawReality = map['reality-opts'];
  if (rawReality is Map) {
    final supportsReality =
        type == 'vless' ||
        type == 'vmess' ||
        type == 'trojan' ||
        type == 'anytls';
    if (!supportsReality) {
      map.remove('reality-opts');
    } else {
      final pub = _normalizeRealityPublicKey(
        rawReality['public-key']?.toString() ?? '',
      );
      if (pub == null) {
        map.remove('reality-opts');
      } else {
        final sid = _normalizeRealityShortId(
          rawReality['short-id']?.toString() ?? '',
        );
        map['reality-opts'] = <String, dynamic>{
          'public-key': pub,
          if (sid.isNotEmpty) 'short-id': sid,
        };
      }
    }
  }
  if (type == 'hysteria2' && map['hop-interval'] is num) {
    map['hop-interval'] = map['hop-interval'].toString();
  }
  return map;
}

String? _normalizeRealityPublicKey(String raw) {
  final cleaned = raw
      .trim()
      .replaceAll('+', '-')
      .replaceAll('/', '_')
      .replaceAll('=', '');
  if (cleaned.isEmpty) return null;
  try {
    final padded = cleaned.padRight((cleaned.length + 3) & ~3, '=');
    final bytes = base64Url.decode(padded);
    return bytes.length == 32 ? cleaned : null;
  } catch (_) {
    return null;
  }
}

String _normalizeRealityShortId(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return '';
  if (cleaned.length <= 16 &&
      cleaned.length.isEven &&
      RegExp(r'^[0-9a-fA-F]+$').hasMatch(cleaned)) {
    return cleaned;
  }
  return '';
}
