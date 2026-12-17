import 'dart:convert';

import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';

const _supportedSchemes = [
  'vless://',
  'vmess://',
  'trojan://',
  'ss://',
  'ssr://',
  'hysteria2://',
  'hy2://',
  'tuic://',
  'anytls://',
  'socks5://',
  'socks://',
  'http://',
  'https://',
  'wireguard://',
  'wg://',
  'snell://',
];

bool looksLikeShareLink(String line) {
  final lower = line.trim().toLowerCase();
  return _supportedSchemes.any(lower.startsWith);
}

String _fixBareIpv6(String link) {
  final schemeEnd = link.indexOf('://');
  if (schemeEnd < 0) return link;
  final authStart = schemeEnd + 3;
  final atIdx = link.indexOf('@', authStart);
  final hostStart = atIdx >= 0 ? atIdx + 1 : authStart;
  if (hostStart >= link.length || link[hostStart] == '[') return link;
  var hostEnd = link.length;
  for (final sep in ['/', '?', '#']) {
    final idx = link.indexOf(sep, hostStart);
    if (idx >= 0 && idx < hostEnd) hostEnd = idx;
  }
  final hostPort = link.substring(hostStart, hostEnd);
  final firstColon = hostPort.indexOf(':');
  final lastColon = hostPort.lastIndexOf(':');
  if (firstColon < 0 || firstColon == lastColon) return link;
  final maybePort = int.tryParse(hostPort.substring(lastColon + 1));
  if (maybePort == null) return link;
  final ipv6 = hostPort.substring(0, lastColon);
  return '${link.substring(0, hostStart)}[$ipv6]:$maybePort${link.substring(hostEnd)}';
}

String _decodeBase64Loose(String input) {
  var clean = input.trim().replaceAll('-', '+').replaceAll('_', '/');
  clean = clean.replaceAll(RegExp(r'\s+'), '');
  final mod = clean.length % 4;
  if (mod > 0) clean += '=' * (4 - mod);
  return utf8.decode(base64Decode(clean), allowMalformed: true);
}

String _decodeFragment(Uri uri, String fallback) {
  if (uri.fragment.isEmpty) return fallback;
  try {
    final decoded = Uri.decodeComponent(uri.fragment).trim();
    return decoded.isEmpty ? fallback : decoded;
  } catch (_) {
    return uri.fragment.trim().isEmpty ? fallback : uri.fragment.trim();
  }
}

ManagedNode? parseShareLink(String rawLine) {
  final trimmed = rawLine.trim();
  if (!looksLikeShareLink(trimmed)) return null;
  final lower = trimmed.toLowerCase();
  final now = DateTime.now().toIso8601String();
  try {
    Map<String, dynamic>? cfg;
    if (lower.startsWith('vmess://')) {
      cfg = _parseVmess(trimmed);
    } else if (lower.startsWith('ss://')) {
      cfg = _parseSs(trimmed);
    } else if (lower.startsWith('ssr://')) {
      cfg = _parseSsr(trimmed);
    } else {
      final uri = Uri.parse(_fixBareIpv6(trimmed));
      final scheme = uri.scheme.toLowerCase();
      cfg = switch (scheme) {
        'vless' => _parseVless(uri),
        'trojan' => _parseTrojan(uri),
        'hysteria2' || 'hy2' => _parseHysteria2(uri),
        'tuic' => _parseTuic(uri),
        'anytls' => _parseAnyTls(uri),
        'socks5' || 'socks' => _parseSocksOrHttp(uri, 'socks5'),
        'http' || 'https' => _parseSocksOrHttp(uri, 'http'),
        'wireguard' || 'wg' => _parseWireGuardUri(uri),
        'snell' => _parseSnell(uri),
        _ => null,
      };
    }
    if (cfg == null) return null;
    final name = cfg['name']?.toString().trim();
    final finalName = (name == null || name.isEmpty) ? 'Node' : name;
    cfg['name'] = finalName;
    final isWg = cfg['type'] == 'wireguard';
    return ManagedNode(
      id: 'node_$uniqueId',
      name: finalName,
      config: cfg,
      source: isWg ? NodeSource.mesh : NodeSource.manual,
      meshKind: isWg ? MeshKind.wireguard : null,
      createdAt: now,
      updatedAt: now,
    );
  } catch (_) {
    return null;
  }
}

Map<String, dynamic>? _parseVless(Uri uri) {
  final uuid = Uri.decodeComponent(uri.userInfo);
  if (uri.host.isEmpty || uri.port <= 0 || uuid.isEmpty) return null;
  final q = uri.queryParameters;
  final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
  final map = <String, dynamic>{
    'name': name,
    'type': 'vless',
    'server': uri.host,
    'port': uri.port,
    'uuid': uuid,
    'udp': true,
  };
  if ((q['flow'] ?? '').isNotEmpty) map['flow'] = q['flow'];
  if ((q['packetEncoding'] ?? '').isNotEmpty) {
    map['packet-encoding'] = q['packetEncoding'];
  }
  _applyUriSecurity(map, q);
  _applyUriTransport(map, q);
  return map;
}

Map<String, dynamic>? _parseTrojan(Uri uri) {
  final password = Uri.decodeComponent(uri.userInfo);
  if (uri.host.isEmpty || uri.port <= 0 || password.isEmpty) return null;
  final q = uri.queryParameters;
  final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
  final map = <String, dynamic>{
    'name': name,
    'type': 'trojan',
    'server': uri.host,
    'port': uri.port,
    'password': password,
    'udp': true,
  };
  _applyUriSecurity(map, q, isTrojan: true);
  _applyUriTransport(map, q);
  return map;
}

Map<String, dynamic>? _parseAnyTls(Uri uri) {
  final password = Uri.decodeComponent(uri.userInfo);
  if (uri.host.isEmpty || uri.port <= 0 || password.isEmpty) return null;
  final q = uri.queryParameters;
  final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
  final map = <String, dynamic>{
    'name': name,
    'type': 'anytls',
    'server': uri.host,
    'port': uri.port,
    'password': password,
    'udp': true,
  };
  _applyUriSecurity(map, q, isTrojan: true);
  return map;
}

Map<String, dynamic>? _parseHysteria2(Uri uri) {
  final password = Uri.decodeComponent(uri.userInfo);
  if (uri.host.isEmpty || uri.port <= 0 || password.isEmpty) return null;
  final q = uri.queryParameters;
  final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
  final map = <String, dynamic>{
    'name': name,
    'type': 'hysteria2',
    'server': uri.host,
    'port': uri.port,
    'password': password,
    'udp': true,
  };
  if ((q['sni'] ?? '').isNotEmpty) map['sni'] = q['sni'];
  if (q['insecure'] == '1' || q['insecure'] == 'true') {
    map['skip-cert-verify'] = true;
  }
  if ((q['obfs'] ?? '').isNotEmpty && q['obfs'] != 'none') {
    map['obfs'] = q['obfs'];
    if ((q['obfs-password'] ?? '').isNotEmpty) {
      map['obfs-password'] = q['obfs-password'];
    }
  }
  if ((q['mport'] ?? '').isNotEmpty) map['ports'] = q['mport'];
  if ((q['pinSHA256'] ?? '').isNotEmpty) map['fingerprint'] = q['pinSHA256'];
  if ((q['alpn'] ?? '').isNotEmpty) {
    map['alpn'] = q['alpn']!.split(',').map((e) => e.trim()).toList();
  }
  return map;
}

Map<String, dynamic>? _parseTuic(Uri uri) {
  final parts = uri.userInfo.split(':');
  if (uri.host.isEmpty || uri.port <= 0 || parts.isEmpty) return null;
  final uuid = Uri.decodeComponent(parts[0]);
  final password = parts.length > 1
      ? Uri.decodeComponent(parts.sublist(1).join(':'))
      : '';
  if (uuid.isEmpty) return null;
  final q = uri.queryParameters;
  final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
  final map = <String, dynamic>{
    'name': name,
    'type': 'tuic',
    'server': uri.host,
    'port': uri.port,
    'uuid': uuid,
    if (password.isNotEmpty) 'password': password,
    'udp': true,
  };
  if ((q['sni'] ?? '').isNotEmpty) map['sni'] = q['sni'];
  if ((q['congestion_control'] ?? '').isNotEmpty) {
    map['congestion-controller'] = q['congestion_control'];
  }
  if ((q['udp_relay_mode'] ?? '').isNotEmpty) {
    map['udp-relay-mode'] = q['udp_relay_mode'];
  }
  if (q['allow_insecure'] == '1' || q['insecure'] == '1') {
    map['skip-cert-verify'] = true;
  }
  if ((q['alpn'] ?? '').isNotEmpty) {
    map['alpn'] = q['alpn']!.split(',').map((e) => e.trim()).toList();
  }
  return map;
}

Map<String, dynamic>? _parseSocksOrHttp(Uri uri, String type) {
  if (uri.host.isEmpty || uri.port <= 0) return null;
  final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
  final map = <String, dynamic>{
    'name': name,
    'type': type,
    'server': uri.host,
    'port': uri.port,
    if (type == 'socks5') 'udp': true,
    if (uri.scheme.toLowerCase() == 'https') 'tls': true,
  };
  if (uri.userInfo.isNotEmpty) {
    final idx = uri.userInfo.indexOf(':');
    if (idx > 0) {
      map['username'] = Uri.decodeComponent(uri.userInfo.substring(0, idx));
      map['password'] = Uri.decodeComponent(uri.userInfo.substring(idx + 1));
    } else {
      map['username'] = Uri.decodeComponent(uri.userInfo);
    }
  }
  return map;
}

Map<String, dynamic>? _parseWireGuardUri(Uri uri) {
  final privateKey = Uri.decodeComponent(uri.userInfo);
  final q = uri.queryParameters;
  final pubKey = q['publickey'] ?? q['publicKey'] ?? '';
  if (uri.host.isEmpty ||
      uri.port <= 0 ||
      privateKey.isEmpty ||
      pubKey.isEmpty) {
    return null;
  }
  final name = _decodeFragment(uri, 'WireGuard ${uri.host}');
  final addresses = (q['address'] ?? '').split(',');
  String? ipv4;
  String? ipv6;
  for (final a in addresses) {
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
    'server': uri.host,
    'port': uri.port,
    'private-key': privateKey,
    'public-key': pubKey,
    'ip': ?ipv4,
    'ipv6': ?ipv6,
    if ((q['presharedkey'] ?? '').isNotEmpty)
      'pre-shared-key': q['presharedkey'],
    if (int.tryParse(q['mtu'] ?? '') != null) 'mtu': int.parse(q['mtu']!),
    'udp': true,
    'remote-dns-resolve': true,
  };
  if ((q['reserved'] ?? '').isNotEmpty) {
    final parts = q['reserved']!
        .split(',')
        .map(int.tryParse)
        .whereType<int>()
        .toList();
    if (parts.length == 3) map['reserved'] = parts;
  }
  return map;
}

Map<String, dynamic>? _parseSnell(Uri uri) {
  final psk = Uri.decodeComponent(uri.userInfo);
  if (uri.host.isEmpty || uri.port <= 0 || psk.isEmpty) return null;
  final q = uri.queryParameters;
  final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
  return {
    'name': name,
    'type': 'snell',
    'server': uri.host,
    'port': uri.port,
    'psk': psk,
    'version': int.tryParse(q['version'] ?? '') ?? 4,
    'udp': true,
  };
}

Map<String, dynamic>? _parseVmess(String link) {
  final payload = link.substring('vmess://'.length).trim();
  final decoded = _decodeBase64Loose(payload);
  final raw = jsonDecode(decoded);
  if (raw is! Map) return null;
  final m = Map<String, dynamic>.from(raw);
  final server = m['add']?.toString().trim() ?? '';
  final port = int.tryParse(m['port']?.toString() ?? '') ?? 0;
  final uuid = m['id']?.toString().trim() ?? '';
  if (server.isEmpty || port <= 0 || uuid.isEmpty) return null;
  final name = (m['ps']?.toString().trim().isNotEmpty ?? false)
      ? m['ps'].toString().trim()
      : '$server:$port';
  final map = <String, dynamic>{
    'name': name,
    'type': 'vmess',
    'server': server,
    'port': port,
    'uuid': uuid,
    'alterId': int.tryParse(m['aid']?.toString() ?? '') ?? 0,
    'cipher': m['scy']?.toString().isNotEmpty == true
        ? m['scy'].toString()
        : 'auto',
    'udp': true,
  };
  if (m['tls']?.toString().toLowerCase() == 'tls') {
    map['tls'] = true;
    final sni = m['sni']?.toString().trim() ?? m['host']?.toString().trim();
    if (sni != null && sni.isNotEmpty) map['servername'] = sni;
    if (m['fp']?.toString().isNotEmpty == true) {
      map['client-fingerprint'] = m['fp'].toString();
    }
  }
  final net = m['net']?.toString().toLowerCase() ?? 'tcp';
  if (net == 'ws') {
    map['network'] = 'ws';
    map['ws-opts'] = <String, dynamic>{
      'path': m['path']?.toString().isNotEmpty == true
          ? m['path'].toString()
          : '/',
      if (m['host']?.toString().isNotEmpty == true)
        'headers': {'Host': m['host'].toString()},
    };
  } else if (net == 'grpc') {
    map['network'] = 'grpc';
    map['grpc-opts'] = <String, dynamic>{
      'grpc-service-name': m['path']?.toString() ?? '',
    };
  } else if (net == 'h2') {
    map['network'] = 'h2';
    map['h2-opts'] = <String, dynamic>{
      'path': m['path']?.toString().isNotEmpty == true
          ? m['path'].toString()
          : '/',
      if (m['host']?.toString().isNotEmpty == true)
        'host': [m['host'].toString()],
    };
  }
  return map;
}

Map<String, dynamic>? _parseSs(String link) {
  final body = link.substring('ss://'.length);
  final hashIdx = body.indexOf('#');
  final fragment = hashIdx >= 0
      ? Uri.decodeComponent(body.substring(hashIdx + 1)).trim()
      : '';
  var main = hashIdx >= 0 ? body.substring(0, hashIdx) : body;
  String? queryStr;
  final qIdx = main.indexOf('?');
  if (qIdx >= 0) {
    queryStr = main.substring(qIdx + 1);
    main = main.substring(0, qIdx);
  }

  String cipher;
  String password;
  String server;
  int port;

  if (main.contains('@')) {
    final atIdx = main.lastIndexOf('@');
    final userPart = main.substring(0, atIdx);
    final hostPart = main.substring(atIdx + 1);
    final decodedUser = userPart.contains(':')
        ? Uri.decodeComponent(userPart)
        : _decodeBase64Loose(userPart);
    final colon = decodedUser.indexOf(':');
    if (colon <= 0) return null;
    cipher = decodedUser.substring(0, colon);
    password = decodedUser.substring(colon + 1);
    final ep = Uri.parse(_fixBareIpv6('ss://x@$hostPart'));
    server = ep.host;
    port = ep.port;
  } else {
    final decoded = _decodeBase64Loose(main);
    final atIdx = decoded.lastIndexOf('@');
    if (atIdx <= 0) return null;
    final userPart = decoded.substring(0, atIdx);
    final hostPart = decoded.substring(atIdx + 1);
    final colon = userPart.indexOf(':');
    if (colon <= 0) return null;
    cipher = userPart.substring(0, colon);
    password = userPart.substring(colon + 1);
    final ep = Uri.parse(_fixBareIpv6('ss://x@$hostPart'));
    server = ep.host;
    port = ep.port;
  }

  if (server.isEmpty || port <= 0) return null;
  final name = fragment.isNotEmpty ? fragment : '$server:$port';
  final map = <String, dynamic>{
    'name': name,
    'type': 'ss',
    'server': server,
    'port': port,
    'cipher': cipher,
    'password': password,
    'udp': true,
  };
  if (queryStr != null) {
    final params = Uri.splitQueryString(queryStr);
    final pluginRaw = params['plugin'];
    if (pluginRaw != null && pluginRaw.isNotEmpty) {
      final parts = pluginRaw.split(';');
      final pluginName = parts.first.trim();
      final opts = <String, dynamic>{};
      for (final p in parts.skip(1)) {
        final eq = p.indexOf('=');
        if (eq > 0) {
          opts[p.substring(0, eq).trim()] = p.substring(eq + 1).trim();
        }
      }
      if (pluginName == 'shadow-tls') {
        map['plugin'] = 'shadow-tls';
        map['plugin-opts'] = opts;
      } else if (pluginName == 'obfs-local' || pluginName == 'simple-obfs') {
        map['plugin'] = 'obfs';
        map['plugin-opts'] = {
          if (opts['obfs'] != null) 'mode': opts['obfs'],
          if (opts['obfs-host'] != null) 'host': opts['obfs-host'],
        };
      }
    }
  }
  return map;
}

Map<String, dynamic>? _parseSsr(String link) {
  final decoded = _decodeBase64Loose(link.substring('ssr://'.length));
  final parts = decoded.split('/?');
  final core = parts.first.split(':');
  if (core.length < 6) return null;
  final server = core[0];
  final port = int.tryParse(core[1]) ?? 0;
  if (server.isEmpty || port <= 0) return null;
  final protocol = core[2];
  final cipher = core[3];
  final obfs = core[4];
  final password = _decodeBase64Loose(core[5]);
  var name = '$server:$port';
  String? obfsParam;
  String? protocolParam;
  if (parts.length > 1) {
    final q = Uri.splitQueryString(parts[1]);
    if ((q['remarks'] ?? '').isNotEmpty) {
      name = _decodeBase64Loose(q['remarks']!).trim();
    }
    if ((q['obfsparam'] ?? '').isNotEmpty) {
      obfsParam = _decodeBase64Loose(q['obfsparam']!);
    }
    if ((q['protoparam'] ?? '').isNotEmpty) {
      protocolParam = _decodeBase64Loose(q['protoparam']!);
    }
  }
  return {
    'name': name.isEmpty ? '$server:$port' : name,
    'type': 'ssr',
    'server': server,
    'port': port,
    'cipher': cipher,
    'password': password,
    'protocol': protocol,
    'obfs': obfs,
    'obfs-param': ?obfsParam,
    'protocol-param': ?protocolParam,
    'udp': true,
  };
}

void _applyUriSecurity(
  Map<String, dynamic> map,
  Map<String, String> q, {
  bool isTrojan = false,
}) {
  final security = (q['security'] ?? '').toLowerCase();
  final pbk = q['pbk'] ?? q['public-key'] ?? '';
  final isReality = security == 'reality' || pbk.isNotEmpty;
  final isTls =
      security == 'tls' || security == 'xtls' || isReality || isTrojan;
  if (isTls && !isTrojan) map['tls'] = true;
  final sni = q['sni'] ?? q['peer'] ?? '';
  if (sni.isNotEmpty) map[isTrojan ? 'sni' : 'servername'] = sni;
  if (q['allowInsecure'] == '1' ||
      q['insecure'] == '1' ||
      q['insecure'] == 'true') {
    map['skip-cert-verify'] = true;
  }
  if ((q['fp'] ?? '').isNotEmpty) map['client-fingerprint'] = q['fp'];
  if ((q['alpn'] ?? '').isNotEmpty) {
    map['alpn'] = q['alpn']!.split(',').map((e) => e.trim()).toList();
  }
  if (isReality) {
    map['reality-opts'] = <String, dynamic>{
      if (pbk.isNotEmpty) 'public-key': pbk,
      if ((q['sid'] ?? q['short-id'] ?? '').isNotEmpty)
        'short-id': q['sid'] ?? q['short-id'],
    };
  }
}

void _applyUriTransport(Map<String, dynamic> map, Map<String, String> q) {
  final net = (q['type'] ?? 'tcp').toLowerCase();
  if (net == 'ws' || net == 'httpupgrade') {
    map['network'] = 'ws';
    map['ws-opts'] = <String, dynamic>{
      'path': (q['path'] ?? '').isNotEmpty ? q['path'] : '/',
      if ((q['host'] ?? '').isNotEmpty) 'headers': {'Host': q['host']},
      if (net == 'httpupgrade') 'v2ray-http-upgrade': true,
    };
  } else if (net == 'grpc') {
    map['network'] = 'grpc';
    map['grpc-opts'] = <String, dynamic>{
      'grpc-service-name': q['serviceName'] ?? q['path'] ?? '',
    };
  } else if (net == 'h2' || net == 'http') {
    map['network'] = 'h2';
    map['h2-opts'] = <String, dynamic>{
      'path': (q['path'] ?? '').isNotEmpty ? q['path'] : '/',
      if ((q['host'] ?? '').isNotEmpty) 'host': [q['host']],
    };
  }
}

String? encodeManagedNodeShareLink(ManagedNode node) {
  final cfg = node.config;
  final type = node.protocol;
  final server = node.server;
  final port = node.port;
  if (server.isEmpty || port <= 0) return null;
  final host = server.contains(':') ? '[$server]' : server;
  final frag = Uri.encodeComponent(node.name);

  if (type == 'vless') {
    final uuid = cfg['uuid']?.toString() ?? '';
    if (uuid.isEmpty) return null;
    final params = _buildTlsQuery(cfg);
    if (cfg['flow'] != null) params['flow'] = cfg['flow'].toString();
    _appendTransportQuery(cfg, params);
    final qs = _encodeQuery(params);
    return 'vless://${Uri.encodeComponent(uuid)}@$host:$port?$qs#$frag';
  }
  if (type == 'trojan') {
    final password = cfg['password']?.toString() ?? '';
    if (password.isEmpty) return null;
    final params = _buildTlsQuery(cfg, isTrojan: true);
    _appendTransportQuery(cfg, params);
    final qs = _encodeQuery(params);
    return 'trojan://${Uri.encodeComponent(password)}@$host:$port${qs.isEmpty ? '' : '?$qs'}#$frag';
  }
  if (type == 'anytls') {
    final password = cfg['password']?.toString() ?? '';
    if (password.isEmpty) return null;
    final params = _buildTlsQuery(cfg, isTrojan: true);
    final qs = _encodeQuery(params);
    return 'anytls://${Uri.encodeComponent(password)}@$host:$port${qs.isEmpty ? '' : '?$qs'}#$frag';
  }
  if (type == 'hysteria2') {
    final password = cfg['password']?.toString() ?? '';
    if (password.isEmpty) return null;
    final params = <String, String>{};
    if (cfg['sni'] != null) params['sni'] = cfg['sni'].toString();
    if (cfg['skip-cert-verify'] == true) params['insecure'] = '1';
    if (cfg['obfs'] != null) params['obfs'] = cfg['obfs'].toString();
    if (cfg['obfs-password'] != null) {
      params['obfs-password'] = cfg['obfs-password'].toString();
    }
    final qs = _encodeQuery(params);
    return 'hysteria2://${Uri.encodeComponent(password)}@$host:$port${qs.isEmpty ? '' : '?$qs'}#$frag';
  }
  if (type == 'tuic') {
    final uuid = cfg['uuid']?.toString() ?? '';
    final password = cfg['password']?.toString() ?? '';
    if (uuid.isEmpty) return null;
    final params = <String, String>{};
    if (cfg['sni'] != null) params['sni'] = cfg['sni'].toString();
    if (cfg['congestion-controller'] != null) {
      params['congestion_control'] = cfg['congestion-controller'].toString();
    }
    if (cfg['udp-relay-mode'] != null) {
      params['udp_relay_mode'] = cfg['udp-relay-mode'].toString();
    }
    if (cfg['skip-cert-verify'] == true) params['allow_insecure'] = '1';
    final qs = _encodeQuery(params);
    return 'tuic://${Uri.encodeComponent(uuid)}:${Uri.encodeComponent(password)}@$host:$port${qs.isEmpty ? '' : '?$qs'}#$frag';
  }
  if (type == 'ss') {
    final cipher = cfg['cipher']?.toString() ?? '';
    final password = cfg['password']?.toString() ?? '';
    if (cipher.isEmpty || password.isEmpty) return null;
    final userinfo = base64UrlEncode(
      utf8.encode('$cipher:$password'),
    ).replaceAll('=', '');
    return 'ss://$userinfo@$host:$port#$frag';
  }
  if (type == 'vmess') {
    final wsOpts = cfg['ws-opts'] is Map ? cfg['ws-opts'] as Map : const {};
    final headers = wsOpts['headers'] is Map
        ? wsOpts['headers'] as Map
        : const {};
    final payload = {
      'v': '2',
      'ps': node.name,
      'add': server,
      'port': port.toString(),
      'id': cfg['uuid']?.toString() ?? '',
      'aid': (cfg['alterId'] ?? 0).toString(),
      'scy': cfg['cipher']?.toString() ?? 'auto',
      'net': cfg['network']?.toString() ?? 'tcp',
      'type': 'none',
      'host': headers['Host']?.toString() ?? '',
      'path': wsOpts['path']?.toString() ?? '',
      'tls': cfg['tls'] == true ? 'tls' : '',
      'sni': cfg['servername']?.toString() ?? '',
    };
    return 'vmess://${base64Encode(utf8.encode(jsonEncode(payload)))}';
  }
  if (type == 'socks5' || type == 'http') {
    final scheme = type == 'socks5'
        ? 'socks5'
        : (cfg['tls'] == true ? 'https' : 'http');
    final u = cfg['username']?.toString() ?? '';
    final p = cfg['password']?.toString() ?? '';
    final auth = u.isNotEmpty
        ? '${Uri.encodeComponent(u)}:${Uri.encodeComponent(p)}@'
        : '';
    return '$scheme://$auth$host:$port#$frag';
  }
  return null;
}

Map<String, String> _buildTlsQuery(
  Map<String, dynamic> cfg, {
  bool isTrojan = false,
}) {
  final params = <String, String>{};
  final reality = cfg['reality-opts'];
  if (reality is Map &&
      (reality['public-key']?.toString().isNotEmpty ?? false)) {
    params['security'] = 'reality';
    params['pbk'] = reality['public-key'].toString();
    if (reality['short-id']?.toString().isNotEmpty ?? false) {
      params['sid'] = reality['short-id'].toString();
    }
  } else if (cfg['tls'] == true || isTrojan) {
    params['security'] = 'tls';
  }
  final sni = cfg['sni']?.toString() ?? cfg['servername']?.toString() ?? '';
  if (sni.isNotEmpty) params['sni'] = sni;
  if (cfg['client-fingerprint'] != null) {
    params['fp'] = cfg['client-fingerprint'].toString();
  }
  if (cfg['skip-cert-verify'] == true) params['insecure'] = '1';
  if (cfg['alpn'] is List && (cfg['alpn'] as List).isNotEmpty) {
    params['alpn'] = (cfg['alpn'] as List).join(',');
  }
  return params;
}

void _appendTransportQuery(
  Map<String, dynamic> cfg,
  Map<String, String> params,
) {
  final net = cfg['network']?.toString();
  if (net == null || net.isEmpty || net == 'tcp') return;
  params['type'] = net;
  if (net == 'ws' && cfg['ws-opts'] is Map) {
    final ws = cfg['ws-opts'] as Map;
    if (ws['path'] != null) params['path'] = ws['path'].toString();
    if (ws['headers'] is Map && (ws['headers'] as Map)['Host'] != null) {
      params['host'] = (ws['headers'] as Map)['Host'].toString();
    }
  } else if (net == 'grpc' && cfg['grpc-opts'] is Map) {
    final g = cfg['grpc-opts'] as Map;
    if (g['grpc-service-name'] != null) {
      params['serviceName'] = g['grpc-service-name'].toString();
    }
  }
}

String _encodeQuery(Map<String, String> params) {
  return params.entries
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
      )
      .join('&');
}
