import 'dart:io';

import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:path/path.dart' as p;

const _maxResourceBytes = 50 * 1024 * 1024;

String applyGithubMirror(String rawUrl, String mirrorPrefix) {
  final prefix = mirrorPrefix.trim();
  if (prefix.isEmpty) return rawUrl;
  final uri = Uri.tryParse(rawUrl);
  if (uri == null) return rawUrl;
  final host = uri.host.toLowerCase();
  const githubHosts = {
    'github.com',
    'raw.githubusercontent.com',
    'objects.githubusercontent.com',
    'codeload.github.com',
  };
  if (!githubHosts.contains(host)) return rawUrl;
  final normalizedPrefix = prefix.endsWith('/') ? prefix : '$prefix/';
  return '$normalizedPrefix$rawUrl';
}

List<RuleResourceRef> enumerateResourceRefs(
  String resourceId,
  WorkspaceState state,
) {
  final refs = <RuleResourceRef>[];
  final resToken = 'res:$resourceId';
  final tag = resourceId.startsWith('builtin:')
      ? resourceId.substring('builtin:'.length)
      : resourceId;
  final geoMatch = RegExp(r'^(geosite|geoip)-(.+)$').firstMatch(tag);
  final geoKind = geoMatch?.group(1);
  final geoName = geoMatch?.group(2)?.toLowerCase();

  for (final rule in state.rules) {
    if (!rule.enabled) continue;
    final matched = rule.conditions.any((c) {
      if (c.type == FlowConditionType.ruleSet && c.values.contains(resToken)) {
        return true;
      }
      if (geoKind == 'geosite' && c.type == FlowConditionType.geosite) {
        return c.values.any((v) => v.trim().toLowerCase() == geoName);
      }
      if (geoKind == 'geoip' && c.type == FlowConditionType.geoip) {
        return c.values.any((v) => v.trim().toLowerCase() == geoName);
      }
      return false;
    });
    if (matched) {
      refs.add(
        RuleResourceRef(
          kind: ResourceRefKind.rule,
          id: rule.id,
          label: rule.displayTitle,
        ),
      );
    }
  }

  if (state.appRoutingEnabled && geoKind != null && geoName != null) {
    for (final app in state.appEntries) {
      if (!app.enabled) continue;
      final tags = geoKind == 'geosite' ? app.geositeTags : app.geoipTags;
      if (tags.any((t) => t.trim().toLowerCase() == geoName)) {
        refs.add(
          RuleResourceRef(
            kind: ResourceRefKind.app,
            id: app.id,
            label: app.name,
          ),
        );
      }
    }
  }

  if (state.regionRouting.baselineResourceTags.contains(tag)) {
    refs.add(
      RuleResourceRef(
        kind: ResourceRefKind.system,
        id: 'region:${state.regionRouting.region.name}',
        label: state.regionRouting.region.name.toUpperCase(),
      ),
    );
  }

  return refs;
}

bool ruleHasMissingExternalResource(
  FlowRule rule,
  WorkspaceState state,
  String ruleResourcesDir,
) {
  if (!rule.enabled) return false;
  final byId = {for (final r in state.ruleResources) r.id: r};
  for (final cond in rule.conditions) {
    if (cond.type != FlowConditionType.ruleSet) continue;
    for (final raw in cond.values) {
      final v = raw.trim();
      if (!v.startsWith('res:')) continue;
      final resId = v.substring('res:'.length);
      final res = byId[resId];
      if (res == null) return true;
      if (!res.isBuiltin) {
        final file = File(p.join(ruleResourcesDir, res.fileName));
        if (!file.existsSync() || file.lengthSync() == 0) return true;
      }
    }
  }
  return false;
}

class RuleResourceService {
  const RuleResourceService();

  bool hasDownloadedFile(RuleResource resource, String dirPath) {
    final file = File(p.join(dirPath, resource.fileName));
    return file.existsSync() && file.lengthSync() > 0;
  }

  Future<RuleResource> download({
    required RuleResource resource,
    required String dirPath,
    String githubMirror = '',
    int? localProxyPort,
    void Function(RuleResourceDownloadProgress progress)? onProgress,
  }) async {
    final candidates = <String>{
      if (githubMirror.trim().isNotEmpty)
        applyGithubMirror(resource.sourceUrl, githubMirror),
      resource.sourceUrl,
    }.toList();

    Exception? lastError;
    for (final url in candidates) {
      try {
        final bytes = await _fetchBytes(
          Uri.parse(url),
          resourceId: resource.id,
          proxyPort: localProxyPort,
          onProgress: onProgress,
        );
        _validatePayload(bytes, resource.format);
        await Directory(dirPath).create(recursive: true);
        final destPath = p.join(dirPath, resource.fileName);
        final tmpFile = File('$destPath.$pid.tmp');
        try {
          await tmpFile.writeAsBytes(bytes, flush: true);
          await tmpFile.rename(destPath);
        } catch (_) {
          if (await tmpFile.exists()) await tmpFile.delete();
          rethrow;
        }
        onProgress?.call(
          RuleResourceDownloadProgress(
            id: resource.id,
            received: bytes.length,
            total: bytes.length,
            done: true,
          ),
        );
        return resource.copyWith(
          size: bytes.length,
          downloadedAt: DateTime.now().toIso8601String(),
          clearLastError: true,
        );
      } catch (error) {
        lastError = error is Exception ? error : Exception(error.toString());
      }
    }

    final errorText = lastError?.toString() ?? 'Download failed';
    onProgress?.call(
      RuleResourceDownloadProgress(
        id: resource.id,
        received: 0,
        done: true,
        error: errorText,
      ),
    );
    throw lastError ?? Exception(errorText);
  }

  Future<void> removeFile(RuleResource resource, String dirPath) async {
    final file = File(p.join(dirPath, resource.fileName));
    if (await file.exists()) {
      await file.delete();
    }
  }

  void _validatePayload(List<int> bytes, RuleResourceFormat format) {
    if (bytes.isEmpty) {
      throw const FormatException('Downloaded rule resource is empty');
    }
    final headLen = bytes.length < 64 ? bytes.length : 64;
    final head = String.fromCharCodes(
      bytes.sublist(0, headLen),
    ).trimLeft().toLowerCase();
    if (head.startsWith('<!doctype html') || head.startsWith('<html')) {
      throw const FormatException('Server returned HTML instead of rule-set');
    }
  }

  Future<List<int>> _fetchBytes(
    Uri uri, {
    required String resourceId,
    int? proxyPort,
    void Function(RuleResourceDownloadProgress progress)? onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    if (proxyPort != null && proxyPort > 0) {
      client.findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
    } else {
      client.findProxy = (_) => 'DIRECT';
    }
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'FlClash/v0.9.6.1');
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        await resp.drain<void>();
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      final total = resp.contentLength > 0 ? resp.contentLength : null;
      final out = <int>[];
      await for (final chunk in resp) {
        out.addAll(chunk);
        if (out.length > _maxResourceBytes) {
          throw const FormatException('Rule resource exceeds 50 MB limit');
        }
        onProgress?.call(
          RuleResourceDownloadProgress(
            id: resourceId,
            received: out.length,
            total: total,
          ),
        );
      }
      return out;
    } finally {
      client.close();
    }
  }
}

const ruleResourceService = RuleResourceService();
