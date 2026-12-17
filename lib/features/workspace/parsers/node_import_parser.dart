import 'dart:convert';

import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/parsers/share_link_parser.dart';
import 'package:fl_clash/features/workspace/parsers/singbox_xray_parser.dart';
import 'package:fl_clash/features/workspace/parsers/wg_quick_parser.dart';
import 'package:yaml/yaml.dart';

enum ImportFormat { clash, singbox, xray, wgQuick, links, unknown }

class DiscoveredProviderSubscription {
  const DiscoveredProviderSubscription({
    required this.name,
    required this.url,
    this.filter,
    this.excludeFilter,
  });

  final String name;
  final String url;
  final String? filter;
  final String? excludeFilter;
}

class ImportParseResult {
  const ImportParseResult({
    this.format = ImportFormat.unknown,
    this.nodes = const [],
    this.subscriptions = const [],
    this.skipped = 0,
    this.failed = 0,
    this.warnings = const [],
  });

  final ImportFormat format;
  final List<ManagedNode> nodes;
  final List<DiscoveredProviderSubscription> subscriptions;
  final int skipped;
  final int failed;
  final List<String> warnings;
}

String nodeFingerprint(ManagedNode node) {
  final cfg = node.config;
  final cred =
      cfg['uuid'] ?? cfg['password'] ?? cfg['psk'] ?? cfg['private-key'] ?? '';
  final sni = cfg['sni'] ?? cfg['servername'] ?? '';
  final net = cfg['network'] ?? 'tcp';
  return [
    node.protocol,
    node.server.toLowerCase(),
    node.port.toString(),
    cred.toString(),
    sni.toString().toLowerCase(),
    net.toString().toLowerCase(),
    node.name.trim(),
  ].join('|');
}

dynamic _toPlainDart(dynamic value) {
  if (value is YamlMap) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _toPlainDart(entry.value),
    };
  }
  if (value is YamlList) {
    return value.map(_toPlainDart).toList();
  }
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _toPlainDart(entry.value),
    };
  }
  if (value is List) {
    return value.map(_toPlainDart).toList();
  }
  return value;
}

ImportParseResult parseImportContent(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const ImportParseResult();

  final wg = parseWgQuickConf(trimmed);
  if (wg != null) {
    final now = DateTime.now().toIso8601String();
    return ImportParseResult(
      format: ImportFormat.wgQuick,
      nodes: [
        ManagedNode(
          id: 'node_$uniqueId',
          name: wg.name,
          config: wg.config,
          source: NodeSource.mesh,
          meshKind: MeshKind.wireguard,
          createdAt: now,
          updatedAt: now,
        ),
      ],
    );
  }

  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    final jsonResult = _tryParseJson(trimmed);
    if (jsonResult != null) return jsonResult;
  }

  final linksResult = _tryParseLinks(trimmed);
  if (linksResult != null) return linksResult;

  final base64Decoded = _tryDecodeBase64Payload(trimmed);
  if (base64Decoded != null && base64Decoded.trim() != trimmed) {
    final nested = parseImportContent(base64Decoded);
    if (nested.nodes.isNotEmpty || nested.subscriptions.isNotEmpty) {
      return nested;
    }
  }

  final yamlResult = _tryParseClashYaml(trimmed);
  if (yamlResult != null) return yamlResult;

  return const ImportParseResult(
    format: ImportFormat.unknown,
    warnings: ['Unrecognized configuration format'],
  );
}

ImportParseResult? _tryParseJson(String text) {
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      if (decoded['outbounds'] is List) {
        final outbounds = decoded['outbounds'] as List;
        final isXray = outbounds.any(
          (o) =>
              o is Map && o.containsKey('protocol') && !o.containsKey('type'),
        );
        if (isXray) {
          final r = parseXrayConfig(decoded);
          return ImportParseResult(
            format: ImportFormat.xray,
            nodes: r.nodes,
            skipped: r.skipped,
            failed: r.failed,
            warnings: r.warnings,
          );
        }
        final r = parseSingBoxConfig(decoded);
        return ImportParseResult(
          format: ImportFormat.singbox,
          nodes: r.nodes,
          skipped: r.skipped,
          failed: r.failed,
          warnings: r.warnings,
        );
      }
      if (decoded['endpoints'] is List) {
        final r = parseSingBoxConfig(decoded);
        return ImportParseResult(
          format: ImportFormat.singbox,
          nodes: r.nodes,
          skipped: r.skipped,
          failed: r.failed,
          warnings: r.warnings,
        );
      }
      if (decoded['proxies'] is List || decoded['proxy-providers'] is Map) {
        return _parseClashMap(Map<String, dynamic>.from(decoded));
      }
      if (decoded['type'] is String && decoded['server'] != null) {
        final node = _clashProxyMapToNode(Map<String, dynamic>.from(decoded));
        if (node != null) {
          return ImportParseResult(format: ImportFormat.clash, nodes: [node]);
        }
      }
    } else if (decoded is List) {
      final nodes = <ManagedNode>[];
      var failed = 0;
      for (final item in decoded) {
        if (item is Map) {
          final node = _clashProxyMapToNode(Map<String, dynamic>.from(item));
          if (node != null) {
            nodes.add(node);
          } else {
            failed++;
          }
        }
      }
      if (nodes.isNotEmpty) {
        return ImportParseResult(
          format: ImportFormat.clash,
          nodes: nodes,
          failed: failed,
        );
      }
    }
  } catch (_) {
    return null;
  }
  return null;
}

ImportParseResult? _tryParseLinks(String text) {
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList();
  final linkLines = lines.where(looksLikeShareLink).toList();
  if (linkLines.isEmpty) return null;

  final nodes = <ManagedNode>[];
  var failed = 0;
  for (final line in linkLines) {
    final parsed = parseShareLink(line);
    if (parsed != null) {
      nodes.add(parsed);
    } else {
      failed++;
    }
  }
  return ImportParseResult(
    format: ImportFormat.links,
    nodes: nodes,
    failed: failed,
  );
}

String? _tryDecodeBase64Payload(String text) {
  final compact = text.replaceAll(RegExp(r'\s+'), '');
  if (compact.length < 16 || compact.contains(':') && !compact.contains('=')) {
    return null;
  }
  if (!RegExp(r'^[A-Za-z0-9+/=_-]+$').hasMatch(compact)) return null;
  try {
    var normalized = compact.replaceAll('-', '+').replaceAll('_', '/');
    final mod = normalized.length % 4;
    if (mod > 0) normalized += '=' * (4 - mod);
    final decoded = utf8.decode(
      base64Decode(normalized),
      allowMalformed: false,
    );
    return decoded;
  } catch (_) {
    return null;
  }
}

ImportParseResult? _tryParseClashYaml(String text) {
  try {
    final doc = loadYaml(text);
    final plain = _toPlainDart(doc);
    if (plain is Map<String, dynamic>) {
      if (plain.containsKey('proxies') ||
          plain.containsKey('proxy-providers')) {
        return _parseClashMap(plain);
      }
      if (plain['type'] is String && plain['server'] != null) {
        final node = _clashProxyMapToNode(plain);
        if (node != null) {
          return ImportParseResult(format: ImportFormat.clash, nodes: [node]);
        }
      }
    } else if (plain is List) {
      final nodes = <ManagedNode>[];
      var failed = 0;
      for (final item in plain) {
        if (item is Map<String, dynamic>) {
          final node = _clashProxyMapToNode(item);
          if (node != null) {
            nodes.add(node);
          } else {
            failed++;
          }
        }
      }
      if (nodes.isNotEmpty) {
        return ImportParseResult(
          format: ImportFormat.clash,
          nodes: nodes,
          failed: failed,
        );
      }
    }
  } catch (_) {
    return null;
  }
  return null;
}

ImportParseResult _parseClashMap(Map<String, dynamic> root) {
  final nodes = <ManagedNode>[];
  final subs = <DiscoveredProviderSubscription>[];
  var failed = 0;

  final rawProxies = root['proxies'];
  if (rawProxies is List) {
    for (final entry in rawProxies) {
      if (entry is Map) {
        final node = _clashProxyMapToNode(Map<String, dynamic>.from(entry));
        if (node != null) {
          nodes.add(node);
        } else {
          failed++;
        }
      } else {
        failed++;
      }
    }
  }

  final rawProviders = root['proxy-providers'];
  if (rawProviders is Map) {
    for (final entry in rawProviders.entries) {
      if (entry.value is! Map) continue;
      final provider = Map<String, dynamic>.from(entry.value as Map);
      final url = provider['url']?.toString().trim() ?? '';
      if (url.startsWith('http://') || url.startsWith('https://')) {
        subs.add(
          DiscoveredProviderSubscription(
            name: entry.key.toString(),
            url: url,
            filter: provider['filter']?.toString(),
            excludeFilter: provider['exclude-filter']?.toString(),
          ),
        );
      }
    }
  }

  return ImportParseResult(
    format: ImportFormat.clash,
    nodes: nodes,
    subscriptions: subs,
    failed: failed,
  );
}

ManagedNode? _clashProxyMapToNode(Map<String, dynamic> map) {
  final type = map['type']?.toString().trim().toLowerCase() ?? '';
  if (type.isEmpty) return null;
  final name = map['name']?.toString().trim();
  final server = map['server']?.toString().trim() ?? '';
  final port = map['port'];
  if (type != 'wireguard' && (server.isEmpty || port == null)) return null;
  final resolvedName = (name != null && name.isNotEmpty)
      ? name
      : (server.isNotEmpty ? '$server:$port' : type);
  final normalized = Map<String, dynamic>.from(map)..['name'] = resolvedName;
  final now = DateTime.now().toIso8601String();
  final isWg = type == 'wireguard';
  return ManagedNode(
    id: 'node_$uniqueId',
    name: resolvedName,
    config: normalized,
    source: isWg ? NodeSource.mesh : NodeSource.manual,
    meshKind: isWg ? MeshKind.wireguard : null,
    createdAt: now,
    updatedAt: now,
  );
}
