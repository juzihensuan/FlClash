import 'dart:convert';

enum NodeSource {
  manual,
  subscription,
  mesh;

  static NodeSource fromJson(String? raw) {
    return NodeSource.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => NodeSource.manual,
    );
  }
}

enum MeshKind {
  tailscale,
  warp,
  wireguard;

  static MeshKind? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final value in MeshKind.values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

enum SubscriptionProxyPolicy {
  follow,
  proxy,
  direct;

  static SubscriptionProxyPolicy fromJson(String? raw) {
    return SubscriptionProxyPolicy.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => SubscriptionProxyPolicy.follow,
    );
  }
}

enum NodeSortMode {
  defaultOrder,
  latency,
  name;

  static NodeSortMode fromJson(String? raw) {
    return NodeSortMode.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => NodeSortMode.defaultOrder,
    );
  }
}

enum NodeViewMode {
  card,
  list;

  static NodeViewMode fromJson(String? raw) {
    return NodeViewMode.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => NodeViewMode.card,
    );
  }
}

class WarpMeta {
  const WarpMeta({
    required this.deviceId,
    required this.accessToken,
    required this.clientId,
    required this.endpoint,
    required this.createdAt,
    this.licenseKey,
    this.accountType = 'free',
    this.ipv4,
    this.ipv6,
  });

  final String deviceId;
  final String accessToken;
  final String clientId;
  final String endpoint;
  final String createdAt;
  final String? licenseKey;
  final String accountType;
  final String? ipv4;
  final String? ipv6;

  bool get isPlus =>
      accountType.toLowerCase() == 'unlimited' ||
      accountType.toLowerCase() == 'plus' ||
      (licenseKey != null && licenseKey!.trim().isNotEmpty);

  WarpMeta copyWith({
    String? deviceId,
    String? accessToken,
    String? clientId,
    String? endpoint,
    String? createdAt,
    String? licenseKey,
    String? accountType,
    String? ipv4,
    String? ipv6,
  }) {
    return WarpMeta(
      deviceId: deviceId ?? this.deviceId,
      accessToken: accessToken ?? this.accessToken,
      clientId: clientId ?? this.clientId,
      endpoint: endpoint ?? this.endpoint,
      createdAt: createdAt ?? this.createdAt,
      licenseKey: licenseKey ?? this.licenseKey,
      accountType: accountType ?? this.accountType,
      ipv4: ipv4 ?? this.ipv4,
      ipv6: ipv6 ?? this.ipv6,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'deviceId': deviceId,
      'accessToken': accessToken,
      'clientId': clientId,
      'endpoint': endpoint,
      'createdAt': createdAt,
      if (licenseKey != null) 'licenseKey': licenseKey,
      'accountType': accountType,
      if (ipv4 != null) 'ipv4': ipv4,
      if (ipv6 != null) 'ipv6': ipv6,
    };
  }

  factory WarpMeta.fromJson(Map<String, dynamic> json) {
    return WarpMeta(
      deviceId: json['deviceId']?.toString() ?? '',
      accessToken: json['accessToken']?.toString() ?? '',
      clientId: json['clientId']?.toString() ?? '',
      endpoint:
          json['endpoint']?.toString() ?? 'engage.cloudflareclient.com:2408',
      createdAt:
          json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
      licenseKey: json['licenseKey']?.toString(),
      accountType: json['accountType']?.toString() ?? 'free',
      ipv4: json['ipv4']?.toString(),
      ipv6: json['ipv6']?.toString(),
    );
  }
}

class ManagedNode {
  const ManagedNode({
    required this.id,
    required this.name,
    required this.config,
    this.source = NodeSource.manual,
    this.meshKind,
    this.subscriptionId,
    this.providerName,
    this.detourId,
    this.warpMeta,
    this.rawCustom = false,
    this.enabled = true,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final Map<String, dynamic> config;
  final NodeSource source;
  final MeshKind? meshKind;
  final String? subscriptionId;
  final String? providerName;
  final String? detourId;
  final WarpMeta? warpMeta;
  final bool rawCustom;
  final bool enabled;
  final String? createdAt;
  final String? updatedAt;

  String get protocol => (config['type']?.toString() ?? 'custom').toLowerCase();

  String get server {
    final direct = config['server']?.toString().trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final peers = config['peers'];
    if (peers is List && peers.isNotEmpty && peers.first is Map) {
      return (peers.first as Map)['server']?.toString() ?? '';
    }
    return '';
  }

  int get port {
    final direct = config['port'];
    if (direct is int) return direct;
    if (direct is String) {
      final parsed = int.tryParse(direct);
      if (parsed != null) return parsed;
    }
    final peers = config['peers'];
    if (peers is List && peers.isNotEmpty && peers.first is Map) {
      final p = (peers.first as Map)['port'];
      if (p is int) return p;
      if (p is String) return int.tryParse(p) ?? 0;
    }
    return 0;
  }

  String get endpointDisplay {
    if (server.isEmpty) return protocol;
    if (port <= 0) return server;
    if (server.contains(':') && !server.startsWith('[')) {
      return '[$server]:$port';
    }
    return '$server:$port';
  }

  bool get isMesh => source == NodeSource.mesh || meshKind != null;

  bool get isManual =>
      source == NodeSource.manual && subscriptionId == null && !isMesh;

  ManagedNode copyWith({
    String? id,
    String? name,
    Map<String, dynamic>? config,
    NodeSource? source,
    MeshKind? meshKind,
    bool clearMeshKind = false,
    String? subscriptionId,
    bool clearSubscriptionId = false,
    String? providerName,
    bool clearProviderName = false,
    String? detourId,
    bool clearDetourId = false,
    WarpMeta? warpMeta,
    bool clearWarpMeta = false,
    bool? rawCustom,
    bool? enabled,
    String? createdAt,
    String? updatedAt,
  }) {
    return ManagedNode(
      id: id ?? this.id,
      name: name ?? this.name,
      config: config ?? _deepCopyMap(this.config),
      source: source ?? this.source,
      meshKind: clearMeshKind ? null : (meshKind ?? this.meshKind),
      subscriptionId: clearSubscriptionId
          ? null
          : (subscriptionId ?? this.subscriptionId),
      providerName: clearProviderName
          ? null
          : (providerName ?? this.providerName),
      detourId: clearDetourId ? null : (detourId ?? this.detourId),
      warpMeta: clearWarpMeta ? null : (warpMeta ?? this.warpMeta),
      rawCustom: rawCustom ?? this.rawCustom,
      enabled: enabled ?? this.enabled,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'config': config,
      'source': source.name,
      if (meshKind != null) 'meshKind': meshKind!.name,
      if (subscriptionId != null) 'subscriptionId': subscriptionId,
      if (providerName != null) 'providerName': providerName,
      if (detourId != null) 'detourId': detourId,
      if (warpMeta != null) 'warpMeta': warpMeta!.toJson(),
      if (rawCustom) 'rawCustom': true,
      'enabled': enabled,
      if (createdAt != null) 'createdAt': createdAt,
      if (updatedAt != null) 'updatedAt': updatedAt,
    };
  }

  factory ManagedNode.fromJson(Map<String, dynamic> json) {
    final rawConfig = json['config'];
    final config = rawConfig is Map
        ? _deepCopyMap(rawConfig)
        : <String, dynamic>{};
    final name =
        json['name']?.toString() ?? config['name']?.toString() ?? 'Node';
    return ManagedNode(
      id: json['id']?.toString() ?? '',
      name: name,
      config: config,
      source: NodeSource.fromJson(json['source']?.toString()),
      meshKind: MeshKind.fromJson(json['meshKind']?.toString()),
      subscriptionId: json['subscriptionId']?.toString(),
      providerName: json['providerName']?.toString(),
      detourId: json['detourId']?.toString(),
      warpMeta: json['warpMeta'] is Map
          ? WarpMeta.fromJson(
              Map<String, dynamic>.from(json['warpMeta'] as Map),
            )
          : null,
      rawCustom: json['rawCustom'] == true,
      enabled: json['enabled'] != false,
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}

class SubscriptionUserInfo {
  const SubscriptionUserInfo({
    this.upload = 0,
    this.download = 0,
    this.total = 0,
    this.expire = 0,
  });

  final int upload;
  final int download;
  final int total;
  final int expire;

  int get used => upload + download;

  double? get usedRatio {
    if (total <= 0) return null;
    return (used / total).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() {
    return {
      'upload': upload,
      'download': download,
      'total': total,
      'expire': expire,
    };
  }

  factory SubscriptionUserInfo.fromJson(Map<String, dynamic> json) {
    return SubscriptionUserInfo(
      upload: _toInt(json['upload']),
      download: _toInt(json['download']),
      total: _toInt(json['total']),
      expire: _toInt(json['expire']),
    );
  }

  static SubscriptionUserInfo? parseHeader(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    var upload = 0;
    var download = 0;
    var total = 0;
    var expire = 0;
    var matched = false;
    for (final part in header.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final key = part.substring(0, idx).trim().toLowerCase();
      final val = int.tryParse(part.substring(idx + 1).trim());
      if (val == null) continue;
      matched = true;
      switch (key) {
        case 'upload':
          upload = val;
        case 'download':
          download = val;
        case 'total':
          total = val;
        case 'expire':
          expire = val;
      }
    }
    return matched
        ? SubscriptionUserInfo(
            upload: upload,
            download: download,
            total: total,
            expire: expire,
          )
        : null;
  }
}

class NodeSubscription {
  const NodeSubscription({
    required this.id,
    required this.name,
    required this.url,
    required this.createdAt,
    this.autoUpdate = true,
    this.updateIntervalHours = 24,
    this.lastUpdated,
    this.userAgent,
    this.updateViaProxy = false,
    this.userInfo,
    this.etag,
    this.lastModified,
    this.hasProviders = false,
    this.lastError,
  });

  final String id;
  final String name;
  final String url;
  final String createdAt;
  final bool autoUpdate;
  final int updateIntervalHours;
  final String? lastUpdated;
  final String? userAgent;
  final bool updateViaProxy;
  final SubscriptionUserInfo? userInfo;
  final String? etag;
  final String? lastModified;
  final bool hasProviders;
  final String? lastError;

  NodeSubscription copyWith({
    String? id,
    String? name,
    String? url,
    String? createdAt,
    bool? autoUpdate,
    int? updateIntervalHours,
    String? lastUpdated,
    String? userAgent,
    bool clearUserAgent = false,
    bool? updateViaProxy,
    SubscriptionUserInfo? userInfo,
    bool clearUserInfo = false,
    String? etag,
    bool clearEtag = false,
    String? lastModified,
    bool clearLastModified = false,
    bool? hasProviders,
    String? lastError,
    bool clearLastError = false,
  }) {
    return NodeSubscription(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      createdAt: createdAt ?? this.createdAt,
      autoUpdate: autoUpdate ?? this.autoUpdate,
      updateIntervalHours: updateIntervalHours ?? this.updateIntervalHours,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      userAgent: clearUserAgent ? null : (userAgent ?? this.userAgent),
      updateViaProxy: updateViaProxy ?? this.updateViaProxy,
      userInfo: clearUserInfo ? null : (userInfo ?? this.userInfo),
      etag: clearEtag ? null : (etag ?? this.etag),
      lastModified: clearLastModified
          ? null
          : (lastModified ?? this.lastModified),
      hasProviders: hasProviders ?? this.hasProviders,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'url': url,
      'createdAt': createdAt,
      'autoUpdate': autoUpdate,
      'updateIntervalHours': updateIntervalHours,
      if (lastUpdated != null) 'lastUpdated': lastUpdated,
      if (userAgent != null) 'userAgent': userAgent,
      'updateViaProxy': updateViaProxy,
      if (userInfo != null) 'userInfo': userInfo!.toJson(),
      if (etag != null) 'etag': etag,
      if (lastModified != null) 'lastModified': lastModified,
      if (hasProviders) 'hasProviders': true,
      if (lastError != null) 'lastError': lastError,
    };
  }

  factory NodeSubscription.fromJson(Map<String, dynamic> json) {
    return NodeSubscription(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      createdAt:
          json['createdAt']?.toString() ?? DateTime.now().toIso8601String(),
      autoUpdate: json['autoUpdate'] != false,
      updateIntervalHours: _toInt(json['updateIntervalHours'], fallback: 24),
      lastUpdated: json['lastUpdated']?.toString(),
      userAgent: json['userAgent']?.toString(),
      updateViaProxy: json['updateViaProxy'] == true,
      userInfo: json['userInfo'] is Map
          ? SubscriptionUserInfo.fromJson(
              Map<String, dynamic>.from(json['userInfo'] as Map),
            )
          : null,
      etag: json['etag']?.toString(),
      lastModified: json['lastModified']?.toString(),
      hasProviders: json['hasProviders'] == true,
      lastError: json['lastError']?.toString(),
    );
  }
}

Map<String, dynamic> _deepCopyMap(Map<dynamic, dynamic> input) {
  return jsonDecode(jsonEncode(input)) as Map<String, dynamic>;
}

int _toInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
