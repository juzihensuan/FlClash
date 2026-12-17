import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/parsers/node_import_parser.dart';

const _maxSubscriptionBytes = 10 * 1024 * 1024;
const _defaultSubscriptionUa = 'FlClash/v0.9.6.1 clash-verge mihomo';

class SubscriptionRefreshResult {
  const SubscriptionRefreshResult({
    required this.subscription,
    required this.nodes,
    this.notModified = false,
    this.failedProviders = const {},
    this.warnings = const [],
  });

  final NodeSubscription subscription;
  final List<ManagedNode> nodes;
  final bool notModified;
  final Set<String> failedProviders;
  final List<String> warnings;
}

bool resolveSubscriptionUseProxy({
  required SubscriptionProxyPolicy globalPolicy,
  required bool subscriptionUpdateViaProxy,
}) {
  return switch (globalPolicy) {
    SubscriptionProxyPolicy.proxy => true,
    SubscriptionProxyPolicy.direct => false,
    SubscriptionProxyPolicy.follow => subscriptionUpdateViaProxy,
  };
}

class SubscriptionService {
  const SubscriptionService();

  Future<SubscriptionRefreshResult> refresh({
    required NodeSubscription subscription,
    required List<ManagedNode> existingNodes,
    required SubscriptionProxyPolicy globalPolicy,
    String globalUserAgent = '',
    int? localProxyPort,
    bool forceFullFetch = false,
  }) async {
    final uri = Uri.tryParse(subscription.url.trim());
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      throw FormatException('Invalid subscription URL: ${subscription.url}');
    }

    final useProxy =
        localProxyPort != null &&
        localProxyPort > 0 &&
        resolveSubscriptionUseProxy(
          globalPolicy: globalPolicy,
          subscriptionUpdateViaProxy: subscription.updateViaProxy,
        );
    final ua = _pickUa(subscription.userAgent, globalUserAgent);
    final allowConditional = !forceFullFetch && !subscription.hasProviders;

    final fetched = await _fetchUrl(
      uri,
      userAgent: ua,
      proxyPort: useProxy ? localProxyPort : null,
      etag: allowConditional ? subscription.etag : null,
      lastModified: allowConditional ? subscription.lastModified : null,
    );

    final now = DateTime.now().toIso8601String();
    final nextUserInfo = fetched.userInfo ?? subscription.userInfo;

    if (fetched.notModified) {
      return SubscriptionRefreshResult(
        subscription: subscription.copyWith(
          lastUpdated: now,
          userInfo: nextUserInfo,
          clearLastError: true,
        ),
        nodes: existingNodes,
        notModified: true,
      );
    }

    final parsed = parseImportContent(fetched.body);
    final warnings = List<String>.from(parsed.warnings);
    final rawNodes = <ManagedNode>[...parsed.nodes];
    final failedProviders = <String>{};

    for (final provider in parsed.subscriptions) {
      try {
        final pUri = Uri.parse(provider.url);
        final pResp = await _fetchUrl(
          pUri,
          userAgent: ua,
          proxyPort: useProxy ? localProxyPort : null,
        );
        final pParsed = parseImportContent(pResp.body);
        final filtered = _applyProviderFilters(
          pParsed.nodes,
          filter: provider.filter,
          excludeFilter: provider.excludeFilter,
        );
        for (final node in filtered) {
          rawNodes.add(node.copyWith(providerName: provider.name));
        }
      } catch (error) {
        failedProviders.add(provider.name);
        warnings.add('Provider ${provider.name} failed: $error');
      }
    }

    final reconciled = _reconcileNodes(
      incoming: rawNodes,
      existing: existingNodes,
      subscriptionId: subscription.id,
      now: now,
    );

    final updatedSub = subscription.copyWith(
      lastUpdated: now,
      userInfo: nextUserInfo,
      etag: fetched.etag,
      clearEtag: fetched.etag == null,
      lastModified: fetched.lastModified,
      clearLastModified: fetched.lastModified == null,
      hasProviders: parsed.subscriptions.isNotEmpty,
      clearLastError: true,
    );

    return SubscriptionRefreshResult(
      subscription: updatedSub,
      nodes: reconciled,
      failedProviders: failedProviders,
      warnings: warnings,
    );
  }

  List<ManagedNode> _applyProviderFilters(
    List<ManagedNode> nodes, {
    String? filter,
    String? excludeFilter,
  }) {
    var result = nodes;
    if (filter != null && filter.trim().isNotEmpty) {
      try {
        final re = RegExp(filter.trim());
        result = result.where((n) => re.hasMatch(n.name)).toList();
      } catch (_) {}
    }
    if (excludeFilter != null && excludeFilter.trim().isNotEmpty) {
      try {
        final re = RegExp(excludeFilter.trim());
        result = result.where((n) => !re.hasMatch(n.name)).toList();
      } catch (_) {}
    }
    return result;
  }

  List<ManagedNode> _reconcileNodes({
    required List<ManagedNode> incoming,
    required List<ManagedNode> existing,
    required String subscriptionId,
    required String now,
  }) {
    final pool = <String, List<ManagedNode>>{};
    for (final node in existing) {
      final fp = nodeFingerprint(node);
      pool.putIfAbsent(fp, () => <ManagedNode>[]).add(node);
    }

    return incoming.map((node) {
      final fp = nodeFingerprint(node);
      final bucket = pool[fp];
      final matched = (bucket != null && bucket.isNotEmpty)
          ? bucket.removeAt(0)
          : null;
      return node.copyWith(
        id: matched?.id ?? node.id,
        source: NodeSource.subscription,
        clearMeshKind: true,
        subscriptionId: subscriptionId,
        detourId: matched?.detourId,
        createdAt: matched?.createdAt ?? now,
        updatedAt: now,
      );
    }).toList();
  }

  String _pickUa(String? perSub, String globalUa) {
    if (perSub != null && perSub.trim().isNotEmpty) return perSub.trim();
    if (globalUa.trim().isNotEmpty) return globalUa.trim();
    return _defaultSubscriptionUa;
  }

  Future<
    ({
      String body,
      bool notModified,
      SubscriptionUserInfo? userInfo,
      String? etag,
      String? lastModified,
    })
  >
  _fetchUrl(
    Uri uri, {
    required String userAgent,
    int? proxyPort,
    String? etag,
    String? lastModified,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    if (proxyPort != null && proxyPort > 0) {
      client.findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
    } else {
      client.findProxy = (_) => 'DIRECT';
    }
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      if (etag != null && etag.isNotEmpty) {
        req.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      }
      if (lastModified != null && lastModified.isNotEmpty) {
        req.headers.set(HttpHeaders.ifModifiedSinceHeader, lastModified);
      }
      final resp = await req.close().timeout(const Duration(seconds: 30));
      final userInfo = SubscriptionUserInfo.parseHeader(
        resp.headers.value('subscription-userinfo'),
      );
      if (resp.statusCode == HttpStatus.notModified) {
        await resp.drain<void>();
        return (
          body: '',
          notModified: true,
          userInfo: userInfo,
          etag: resp.headers.value(HttpHeaders.etagHeader) ?? etag,
          lastModified:
              resp.headers.value(HttpHeaders.lastModifiedHeader) ??
              lastModified,
        );
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        await resp.drain<void>();
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      final bytes = <int>[];
      await for (final chunk in resp) {
        bytes.addAll(chunk);
        if (bytes.length > _maxSubscriptionBytes) {
          throw const FormatException('Subscription exceeds 10 MB limit');
        }
      }
      return (
        body: utf8.decode(bytes, allowMalformed: true),
        notModified: false,
        userInfo: userInfo,
        etag: resp.headers.value(HttpHeaders.etagHeader),
        lastModified: resp.headers.value(HttpHeaders.lastModifiedHeader),
      );
    } finally {
      client.close();
    }
  }
}

const subscriptionService = SubscriptionService();
