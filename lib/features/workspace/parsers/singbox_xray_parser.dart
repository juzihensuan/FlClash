import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';

class StructuredParseResult {
  const StructuredParseResult({
    this.nodes = const [],
    this.skipped = 0,
    this.failed = 0,
    this.warnings = const [],
  });

  final List<ManagedNode> nodes;
  final int skipped;
  final int failed;
  final List<String> warnings;
}

const _singboxInternalTypes = {
  'direct',
  'block',
  'dns',
  'selector',
  'urltest',
  'loadbalance',
  'fallback',
};

const _xrayInternalTypes = {'freedom', 'blackhole', 'dns', 'loopback'};

String? _str(dynamic v) {
  if (v == null) return null;
  if (v is String) return v.trim().isEmpty ? null : v.trim();
  if (v is num || v is bool) return v.toString();
  return null;
}

int? _num(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

List<String> _strList(dynamic v) {
  if (v is List) {
    return v.map(_str).whereType<String>().toList();
  }
  final single = _str(v);
  return single == null ? const [] : [single];
}

Map<String, dynamic> _asMap(dynamic v) {
  return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
}

StructuredParseResult parseSingBoxConfig(dynamic decoded) {
  if (decoded is! Map) return const StructuredParseResult();
  final root = Map<String, dynamic>.from(decoded);
  final rawList = <dynamic>[
    if (root['outbounds'] is List) ...(root['outbounds'] as List),
    if (root['endpoints'] is List) ...(root['endpoints'] as List),
  ];
  final nodes = <ManagedNode>[];
  var skipped = 0;
  var failed = 0;
  final warnings = <String>[];
  final now = DateTime.now().toIso8601String();

  for (final item in rawList) {
    if (item is! Map) {
      failed++;
      continue;
    }
    final ob = Map<String, dynamic>.from(item);
    final type = (_str(ob['type']) ?? '').toLowerCase();
    if (_singboxInternalTypes.contains(type)) continue;
    final converted = _convertSingBoxOutbound(ob, type, now);
    if (converted != null) {
      nodes.add(converted);
    } else if (type.isEmpty) {
      failed++;
    } else {
      skipped++;
      warnings.add('Unsupported sing-box outbound type: $type');
    }
  }
  return StructuredParseResult(
    nodes: nodes,
    skipped: skipped,
    failed: failed,
    warnings: warnings,
  );
}

ManagedNode? _convertSingBoxOutbound(
  Map<String, dynamic> ob,
  String type,
  String now,
) {
  final tag = _str(ob['tag']);
  if (type == 'wireguard') {
    return _convertSingBoxWireGuard(ob, tag, now);
  }
  final server = _str(ob['server']);
  final port = _num(ob['server_port']);
  if (server == null || port == null || port <= 0) return null;
  final name = tag ?? '$server:$port';

  final map = <String, dynamic>{
    'name': name,
    'server': server,
    'port': port,
    'udp': true,
  };

  switch (type) {
    case 'vless':
      map['type'] = 'vless';
      final uuid = _str(ob['uuid']);
      if (uuid == null) return null;
      map['uuid'] = uuid;
      final flow = _str(ob['flow']);
      if (flow != null) map['flow'] = flow;
      final enc = _str(ob['packet_encoding']);
      if (enc != null) map['packet-encoding'] = enc;
      _applySingBoxTls(map, _asMap(ob['tls']));
      _applySingBoxTransport(map, _asMap(ob['transport']));
    case 'vmess':
      map['type'] = 'vmess';
      final uuid = _str(ob['uuid']);
      if (uuid == null) return null;
      map['uuid'] = uuid;
      map['alterId'] = _num(ob['alter_id']) ?? 0;
      map['cipher'] = _str(ob['security']) ?? 'auto';
      _applySingBoxTls(map, _asMap(ob['tls']));
      _applySingBoxTransport(map, _asMap(ob['transport']));
    case 'trojan':
      map['type'] = 'trojan';
      final password = _str(ob['password']);
      if (password == null) return null;
      map['password'] = password;
      _applySingBoxTls(map, _asMap(ob['tls']), isTrojan: true);
      _applySingBoxTransport(map, _asMap(ob['transport']));
    case 'shadowsocks':
      map['type'] = 'ss';
      final method = _str(ob['method']);
      final password = _str(ob['password']);
      if (method == null || password == null) return null;
      map['cipher'] = method;
      map['password'] = password;
      final plugin = _str(ob['plugin']);
      if (plugin != null) map['plugin'] = plugin;
    case 'hysteria2':
      map['type'] = 'hysteria2';
      final password = _str(ob['password']);
      if (password == null) return null;
      map['password'] = password;
      final up = _num(ob['up_mbps']);
      final down = _num(ob['down_mbps']);
      if (up != null && up > 0) map['up'] = '$up Mbps';
      if (down != null && down > 0) map['down'] = '$down Mbps';
      final obfs = _asMap(ob['obfs']);
      if (_str(obfs['type']) != null) {
        map['obfs'] = _str(obfs['type']);
        if (_str(obfs['password']) != null) {
          map['obfs-password'] = _str(obfs['password']);
        }
      }
      _applySingBoxTls(map, _asMap(ob['tls']), isTrojan: true);
    case 'tuic':
      map['type'] = 'tuic';
      final uuid = _str(ob['uuid']);
      if (uuid == null) return null;
      map['uuid'] = uuid;
      if (_str(ob['password']) != null) map['password'] = _str(ob['password']);
      if (_str(ob['congestion_control']) != null) {
        map['congestion-controller'] = _str(ob['congestion_control']);
      }
      if (_str(ob['udp_relay_mode']) != null) {
        map['udp-relay-mode'] = _str(ob['udp_relay_mode']);
      }
      _applySingBoxTls(map, _asMap(ob['tls']), isTrojan: true);
    case 'anytls':
      map['type'] = 'anytls';
      final password = _str(ob['password']);
      if (password == null) return null;
      map['password'] = password;
      if (_num(ob['idle_session_check_interval']) != null) {
        map['idle-session-check-interval'] = _num(
          ob['idle_session_check_interval'],
        );
      }
      if (_num(ob['idle_session_timeout']) != null) {
        map['idle-session-timeout'] = _num(ob['idle_session_timeout']);
      }
      if (_num(ob['min_idle_session']) != null) {
        map['min-idle-session'] = _num(ob['min_idle_session']);
      }
      _applySingBoxTls(map, _asMap(ob['tls']), isTrojan: true);
    case 'socks':
      map['type'] = 'socks5';
      if (_str(ob['username']) != null) map['username'] = _str(ob['username']);
      if (_str(ob['password']) != null) map['password'] = _str(ob['password']);
    case 'http':
      map['type'] = 'http';
      if (_str(ob['username']) != null) map['username'] = _str(ob['username']);
      if (_str(ob['password']) != null) map['password'] = _str(ob['password']);
      _applySingBoxTls(map, _asMap(ob['tls']));
    case 'ssh':
      map['type'] = 'ssh';
      if (_str(ob['user']) != null) map['username'] = _str(ob['user']);
      if (_str(ob['password']) != null) map['password'] = _str(ob['password']);
      if (_str(ob['private_key']) != null) {
        map['private-key'] = _str(ob['private_key']);
      }
    default:
      return null;
  }

  return ManagedNode(
    id: 'node_$uniqueId',
    name: name,
    config: map,
    source: NodeSource.manual,
    createdAt: now,
    updatedAt: now,
  );
}

ManagedNode? _convertSingBoxWireGuard(
  Map<String, dynamic> ob,
  String? tag,
  String now,
) {
  final privateKey = _str(ob['private_key']);
  if (privateKey == null) return null;
  final peers = ob['peers'];
  final firstPeer = peers is List && peers.isNotEmpty
      ? _asMap(peers.first)
      : ob;
  final server = _str(firstPeer['address']) ?? _str(firstPeer['server']);
  final port = _num(firstPeer['port']) ?? _num(firstPeer['server_port']);
  final pubKey = _str(firstPeer['public_key']) ?? _str(ob['peer_public_key']);
  if (server == null || port == null || pubKey == null) return null;

  final name = tag ?? 'WireGuard $server';
  final addrs = _strList(ob['address'] ?? ob['local_address']);
  String? ipv4;
  String? ipv6;
  for (final a in addrs) {
    final clean = a.split('/').first.trim();
    if (clean.contains(':')) {
      ipv6 ??= clean;
    } else if (clean.isNotEmpty) {
      ipv4 ??= clean;
    }
  }
  final map = <String, dynamic>{
    'name': name,
    'type': 'wireguard',
    'server': server,
    'port': port,
    'private-key': privateKey,
    'public-key': pubKey,
    'ip': ?ipv4,
    'ipv6': ?ipv6,
    if (_str(firstPeer['pre_shared_key'] ?? ob['pre_shared_key']) != null)
      'pre-shared-key': _str(
        firstPeer['pre_shared_key'] ?? ob['pre_shared_key'],
      ),
    if (_num(ob['mtu']) != null) 'mtu': _num(ob['mtu']),
    if (firstPeer['reserved'] is List) 'reserved': firstPeer['reserved'],
    if (ob['reserved'] is List) 'reserved': ob['reserved'],
    'udp': true,
    'remote-dns-resolve': true,
  };
  return ManagedNode(
    id: 'node_$uniqueId',
    name: name,
    config: map,
    source: NodeSource.mesh,
    meshKind: MeshKind.wireguard,
    createdAt: now,
    updatedAt: now,
  );
}

void _applySingBoxTls(
  Map<String, dynamic> map,
  Map<String, dynamic> tls, {
  bool isTrojan = false,
}) {
  if (tls.isEmpty || tls['enabled'] == false) return;
  if (!isTrojan) map['tls'] = true;
  final sni = _str(tls['server_name']);
  if (sni != null) {
    map[isTrojan ? 'sni' : 'servername'] = sni;
  }
  if (tls['insecure'] == true) map['skip-cert-verify'] = true;
  final alpn = _strList(tls['alpn']);
  if (alpn.isNotEmpty) map['alpn'] = alpn;
  final utls = _asMap(tls['utls']);
  if (_str(utls['fingerprint']) != null) {
    map['client-fingerprint'] = _str(utls['fingerprint']);
  }
  final reality = _asMap(tls['reality']);
  if (reality['enabled'] == true || _str(reality['public_key']) != null) {
    map['reality-opts'] = <String, dynamic>{
      if (_str(reality['public_key']) != null)
        'public-key': _str(reality['public_key']),
      if (_str(reality['short_id']) != null)
        'short-id': _str(reality['short_id']),
    };
  }
}

void _applySingBoxTransport(Map<String, dynamic> map, Map<String, dynamic> tr) {
  final type = (_str(tr['type']) ?? '').toLowerCase();
  if (type.isEmpty || type == 'tcp') return;
  if (type == 'ws' || type == 'httpupgrade') {
    map['network'] = 'ws';
    final headers = _asMap(tr['headers']);
    map['ws-opts'] = <String, dynamic>{
      'path': _str(tr['path']) ?? '/',
      if (headers.isNotEmpty) 'headers': headers,
      if (type == 'httpupgrade') 'v2ray-http-upgrade': true,
    };
  } else if (type == 'grpc') {
    map['network'] = 'grpc';
    map['grpc-opts'] = <String, dynamic>{
      'grpc-service-name': _str(tr['service_name']) ?? '',
    };
  } else if (type == 'http' || type == 'h2') {
    map['network'] = 'h2';
    map['h2-opts'] = <String, dynamic>{
      'path': _str(tr['path']) ?? '/',
      if (_strList(tr['host']).isNotEmpty) 'host': _strList(tr['host']),
    };
  }
}

StructuredParseResult parseXrayConfig(dynamic decoded) {
  if (decoded is! Map) return const StructuredParseResult();
  final rawOutbounds = decoded['outbounds'];
  if (rawOutbounds is! List) return const StructuredParseResult();

  final nodes = <ManagedNode>[];
  var skipped = 0;
  var failed = 0;
  final warnings = <String>[];
  final now = DateTime.now().toIso8601String();

  for (final item in rawOutbounds) {
    if (item is! Map) {
      failed++;
      continue;
    }
    final ob = Map<String, dynamic>.from(item);
    final proto = (_str(ob['protocol']) ?? '').toLowerCase();
    if (_xrayInternalTypes.contains(proto)) continue;
    final converted = _convertXrayOutbound(ob, proto, now);
    if (converted != null) {
      nodes.add(converted);
    } else if (proto == 'vless' ||
        proto == 'vmess' ||
        proto == 'trojan' ||
        proto == 'shadowsocks') {
      failed++;
    } else {
      skipped++;
      warnings.add('Unsupported Xray protocol: $proto');
    }
  }
  return StructuredParseResult(
    nodes: nodes,
    skipped: skipped,
    failed: failed,
    warnings: warnings,
  );
}

ManagedNode? _convertXrayOutbound(
  Map<String, dynamic> ob,
  String proto,
  String now,
) {
  final settings = _asMap(ob['settings']);
  final stream = _asMap(ob['streamSettings']);
  final tag = _str(ob['tag']);
  Map<String, dynamic>? map;

  if (proto == 'vless' || proto == 'vmess') {
    final vnextList = settings['vnext'];
    if (vnextList is! List || vnextList.isEmpty) return null;
    final vnext = _asMap(vnextList.first);
    final users = vnext['users'];
    final user = users is List && users.isNotEmpty ? _asMap(users.first) : {};
    final server = _str(vnext['address']);
    final port = _num(vnext['port']);
    final uuid = _str(user['id']);
    if (server == null || port == null || uuid == null) return null;
    final name = tag ?? '$server:$port';
    map = {
      'name': name,
      'type': proto,
      'server': server,
      'port': port,
      'uuid': uuid,
      'udp': true,
      if (proto == 'vmess') 'alterId': _num(user['alterId']) ?? 0,
      if (proto == 'vmess') 'cipher': _str(user['security']) ?? 'auto',
      if (proto == 'vless' && _str(user['flow']) != null)
        'flow': _str(user['flow']),
    };
    _applyXrayStream(map, stream);
  } else if (proto == 'trojan') {
    final servers = settings['servers'];
    if (servers is! List || servers.isEmpty) return null;
    final srv = _asMap(servers.first);
    final server = _str(srv['address']);
    final port = _num(srv['port']);
    final password = _str(srv['password']);
    if (server == null || port == null || password == null) return null;
    final name = tag ?? '$server:$port';
    map = {
      'name': name,
      'type': 'trojan',
      'server': server,
      'port': port,
      'password': password,
      'udp': true,
    };
    _applyXrayStream(map, stream, isTrojan: true);
  } else if (proto == 'shadowsocks') {
    final servers = settings['servers'];
    if (servers is! List || servers.isEmpty) return null;
    final srv = _asMap(servers.first);
    final server = _str(srv['address']);
    final port = _num(srv['port']);
    final method = _str(srv['method']);
    final password = _str(srv['password']);
    if (server == null || port == null || method == null || password == null) {
      return null;
    }
    final name = tag ?? '$server:$port';
    map = {
      'name': name,
      'type': 'ss',
      'server': server,
      'port': port,
      'cipher': method,
      'password': password,
      'udp': true,
    };
  }

  if (map == null) return null;
  return ManagedNode(
    id: 'node_$uniqueId',
    name: map['name'].toString(),
    config: map,
    source: NodeSource.manual,
    createdAt: now,
    updatedAt: now,
  );
}

void _applyXrayStream(
  Map<String, dynamic> map,
  Map<String, dynamic> ss, {
  bool isTrojan = false,
}) {
  if (ss.isEmpty) return;
  final net = (_str(ss['network']) ?? 'tcp').toLowerCase();
  if (net == 'ws' || net == 'httpupgrade') {
    final cfg = _asMap(
      net == 'ws' ? ss['wsSettings'] : ss['httpupgradeSettings'],
    );
    final headers = _asMap(cfg['headers']);
    final host =
        _str(cfg['host']) ?? _str(headers['Host']) ?? _str(headers['host']);
    map['network'] = 'ws';
    map['ws-opts'] = <String, dynamic>{
      'path': _str(cfg['path']) ?? '/',
      if (host != null) 'headers': {'Host': host},
      if (net == 'httpupgrade') 'v2ray-http-upgrade': true,
    };
  } else if (net == 'grpc') {
    final cfg = _asMap(ss['grpcSettings']);
    map['network'] = 'grpc';
    map['grpc-opts'] = <String, dynamic>{
      'grpc-service-name': _str(cfg['serviceName']) ?? '',
    };
  } else if (net == 'h2' || net == 'http') {
    final cfg = _asMap(ss['httpSettings']);
    map['network'] = 'h2';
    map['h2-opts'] = <String, dynamic>{
      'path': _str(cfg['path']) ?? '/',
      if (_strList(cfg['host']).isNotEmpty) 'host': _strList(cfg['host']),
    };
  }

  final sec = (_str(ss['security']) ?? 'none').toLowerCase();
  if (sec == 'tls' || sec == 'xtls') {
    final tls = _asMap(ss['tlsSettings']);
    if (!isTrojan) map['tls'] = true;
    final sni = _str(tls['serverName']);
    if (sni != null) map[isTrojan ? 'sni' : 'servername'] = sni;
    if (tls['allowInsecure'] == true) map['skip-cert-verify'] = true;
    if (_str(tls['fingerprint']) != null) {
      map['client-fingerprint'] = _str(tls['fingerprint']);
    }
    final alpn = _strList(tls['alpn']);
    if (alpn.isNotEmpty) map['alpn'] = alpn;
  } else if (sec == 'reality') {
    final reality = _asMap(ss['realitySettings']);
    if (!isTrojan) map['tls'] = true;
    final sni = _str(reality['serverName']);
    if (sni != null) map[isTrojan ? 'sni' : 'servername'] = sni;
    map['client-fingerprint'] = _str(reality['fingerprint']) ?? 'chrome';
    map['reality-opts'] = <String, dynamic>{
      if (_str(reality['publicKey']) != null)
        'public-key': _str(reality['publicKey']),
      if (_str(reality['shortId']) != null)
        'short-id': _str(reality['shortId']),
    };
  }
}
