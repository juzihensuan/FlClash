import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/parsers/singbox_xray_parser.dart';

class FlowZTailscaleRestore {
  const FlowZTailscaleRestore({
    required this.enable,
    this.hostname = '',
    this.authKey = '',
    this.controlUrl = '',
    this.ephemeral = false,
    this.acceptRoutes = false,
    this.exitNode = '',
    this.exitNodeAllowLanAccess = false,
  });

  final bool enable;
  final String hostname;
  final String authKey;
  final String controlUrl;
  final bool ephemeral;
  final bool acceptRoutes;
  final String exitNode;
  final bool exitNodeAllowLanAccess;
}

class FlowZServerConvertResult {
  const FlowZServerConvertResult({this.node, this.tailscale, this.warning});

  final ManagedNode? node;
  final FlowZTailscaleRestore? tailscale;
  final String? warning;
}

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

int? _parseSeconds(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s.endsWith('ms')) {
      final ms = int.tryParse(s.substring(0, s.length - 2));
      return ms == null ? null : (ms / 1000).ceil();
    }
    if (s.endsWith('m')) {
      final m = int.tryParse(s.substring(0, s.length - 1));
      return m == null ? null : m * 60;
    }
    if (s.endsWith('s')) {
      return int.tryParse(s.substring(0, s.length - 1));
    }
    return int.tryParse(s);
  }
  return null;
}

List<String> _strList(dynamic v) {
  if (v is List) return v.map(_str).whereType<String>().toList();
  final one = _str(v);
  return one == null ? const [] : [one];
}

Map<String, dynamic> _map(dynamic v) {
  return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
}

FlowZServerConvertResult convertFlowZServer(Map<String, dynamic> raw) {
  final proto = (_str(raw['protocol']) ?? '').toLowerCase();
  final id = _str(raw['id']) ?? 'node_$uniqueId';
  final name = _str(raw['name']) ?? 'Imported Node';
  final address = _str(raw['address']) ?? '';
  final port = _num(raw['port']) ?? 443;
  final subscriptionId = _str(raw['subscriptionId']);
  final providerName = _str(raw['providerName']);
  final detourId = _str(raw['detour']);
  final createdAt = _str(raw['createdAt']);
  final updatedAt = _str(raw['updatedAt']);

  if (proto == 'tailscale') {
    final ts = _map(raw['tailscaleSettings']);
    return FlowZServerConvertResult(
      tailscale: FlowZTailscaleRestore(
        enable: true,
        hostname: _str(ts['hostname']) ?? '',
        authKey: _str(ts['authKey']) ?? '',
        controlUrl: _str(ts['controlUrl']) ?? '',
        ephemeral: ts['ephemeral'] == true,
        acceptRoutes: ts['acceptRoutes'] == true,
        exitNode: _str(ts['exitNode']) ?? '',
        exitNodeAllowLanAccess: ts['exitNodeAllowLanAccess'] == true,
      ),
    );
  }

  if (proto == 'custom') {
    return _convertCustomServer(
      raw,
      id: id,
      name: name,
      subscriptionId: subscriptionId,
      providerName: providerName,
      detourId: detourId,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  if (address.isEmpty && proto != 'wireguard') {
    return FlowZServerConvertResult(
      warning: 'Skipped "$name": missing server address',
    );
  }

  final config = <String, dynamic>{
    'name': name,
    'server': address,
    'port': port,
    'udp': true,
  };

  NodeSource source = subscriptionId != null
      ? NodeSource.subscription
      : NodeSource.manual;
  MeshKind? meshKind;
  WarpMeta? warpMeta;
  String? warning;

  switch (proto) {
    case 'vless':
      _fillVless(config, raw);
    case 'vmess':
      _fillVmess(config, raw);
    case 'trojan':
      _fillTrojan(config, raw);
    case 'anytls':
      _fillAnyTls(config, raw);
    case 'shadowsocks':
      _fillShadowsocks(config, raw);
    case 'hysteria2':
      _fillHysteria2(config, raw);
    case 'tuic':
      _fillTuic(config, raw);
    case 'wireguard':
      final wg = _fillWireGuard(
        config,
        raw,
        address: address,
        port: port,
        createdAt: createdAt,
      );
      if (subscriptionId == null) {
        source = NodeSource.mesh;
        meshKind = wg.isWarp ? MeshKind.warp : MeshKind.wireguard;
      }
      warpMeta = wg.warpMeta;
    case 'snell':
      _fillSnell(config, raw);
    case 'ssh':
      _fillSsh(config, raw);
    case 'socks':
      config['type'] = 'socks5';
      if (_str(raw['username']) case final u?) config['username'] = u;
      if (_str(raw['password']) case final p?) config['password'] = p;
    case 'http':
      config['type'] = 'http';
      if (_str(raw['username']) case final u?) config['username'] = u;
      if (_str(raw['password']) case final p?) config['password'] = p;
      _applyTls(
        config,
        raw,
        sniKey: 'sni',
        forceTls: false,
        allowReality: false,
      );
    case 'naive':
      _fillNaive(config, raw);
    default:
      return FlowZServerConvertResult(
        warning: 'Unsupported FlowZ protocol "$proto" on "$name"',
      );
  }

  return FlowZServerConvertResult(
    node: ManagedNode(
      id: id,
      name: name,
      config: config,
      source: source,
      meshKind: meshKind,
      subscriptionId: subscriptionId,
      providerName: providerName,
      detourId: detourId,
      warpMeta: warpMeta,
      createdAt: createdAt,
      updatedAt: updatedAt,
    ),
    warning: warning,
  );
}

FlowZServerConvertResult _convertCustomServer(
  Map<String, dynamic> raw, {
  required String id,
  required String name,
  required String? subscriptionId,
  required String? providerName,
  required String? detourId,
  required String? createdAt,
  required String? updatedAt,
}) {
  final cs = _map(raw['customSettings']);
  final outbound = _map(cs['outbound']);
  if (outbound.isEmpty || _str(outbound['type']) == null) {
    return FlowZServerConvertResult(
      warning: 'Skipped custom node "$name": empty outbound',
    );
  }
  outbound['tag'] ??= name;
  final parsed = parseSingBoxConfig({
    'outbounds': [outbound],
  });
  if (parsed.nodes.isNotEmpty) {
    final converted = parsed.nodes.first;
    final cfg = Map<String, dynamic>.from(converted.config)..['name'] = name;
    return FlowZServerConvertResult(
      node: ManagedNode(
        id: id,
        name: name,
        config: cfg,
        source: subscriptionId != null
            ? NodeSource.subscription
            : NodeSource.manual,
        subscriptionId: subscriptionId,
        providerName: providerName,
        detourId: detourId,
        rawCustom: true,
        createdAt: createdAt,
        updatedAt: updatedAt,
      ),
    );
  }
  return FlowZServerConvertResult(
    node: ManagedNode(
      id: id,
      name: name,
      config: {...outbound, 'name': name},
      source: subscriptionId != null
          ? NodeSource.subscription
          : NodeSource.manual,
      subscriptionId: subscriptionId,
      providerName: providerName,
      detourId: detourId,
      rawCustom: true,
      createdAt: createdAt,
      updatedAt: updatedAt,
    ),
    warning: 'Kept custom outbound "$name" as raw config',
  );
}

void _fillVless(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  cfg['type'] = 'vless';
  cfg['uuid'] = _str(raw['uuid']) ?? '';
  if (_str(raw['flow']) case final flow?) cfg['flow'] = flow;
  if (_str(raw['encryption']) case final enc? when enc != 'none') {
    cfg['encryption'] = enc;
  }
  if (_str(raw['packetEncoding']) case final pe?) cfg['packet-encoding'] = pe;
  _applyTls(cfg, raw, sniKey: 'servername', forceTls: false);
  _applyTransport(cfg, raw);
}

void _fillVmess(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  cfg['type'] = 'vmess';
  cfg['uuid'] = _str(raw['uuid']) ?? '';
  cfg['alterId'] = _num(raw['alterId']) ?? 0;
  cfg['cipher'] =
      _str(raw['vmessSecurity']) ?? _str(raw['encryption']) ?? 'auto';
  _applyTls(cfg, raw, sniKey: 'servername', forceTls: false);
  _applyTransport(cfg, raw);
}

void _fillTrojan(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  cfg['type'] = 'trojan';
  cfg['password'] = _str(raw['password']) ?? '';
  _applyTls(cfg, raw, sniKey: 'sni', forceTls: true, omitTlsFlag: true);
  _applyTransport(cfg, raw);
}

void _fillAnyTls(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  cfg['type'] = 'anytls';
  cfg['password'] = _str(raw['password']) ?? '';
  _applyTls(cfg, raw, sniKey: 'sni', forceTls: true, omitTlsFlag: true);
  final any = _map(raw['anyTlsSettings']);
  final check = _parseSeconds(any['idleSessionCheckInterval']);
  if (check != null && check > 0) cfg['idle-session-check-interval'] = check;
  final timeout = _parseSeconds(any['idleSessionTimeout']);
  if (timeout != null && timeout > 0) cfg['idle-session-timeout'] = timeout;
  final minIdle = _num(any['minIdleSession']);
  if (minIdle != null && minIdle > 0) cfg['min-idle-session'] = minIdle;
}

void _fillShadowsocks(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  final ss = _map(raw['shadowsocksSettings']);
  cfg['type'] = 'ss';
  cfg['cipher'] =
      _str(ss['method']) ?? _str(raw['encryption']) ?? 'aes-256-gcm';
  cfg['password'] = _str(ss['password']) ?? _str(raw['password']) ?? '';

  final stls = _map(raw['shadowTlsSettings']);
  if (_str(stls['password']) case final stlsPwd?) {
    cfg['plugin'] = 'shadow-tls';
    cfg['plugin-opts'] = <String, dynamic>{
      'host': _str(stls['sni']) ?? '',
      'password': stlsPwd,
      'version': 3,
    };
    if (_str(stls['fingerprint']) case final fp?) {
      cfg['client-fingerprint'] = fp;
    }
  } else if (_str(ss['plugin']) case final plugin?) {
    cfg['plugin'] = plugin;
    if (_str(ss['pluginOptions']) case final opts?) {
      cfg['plugin-opts'] = _parsePluginOpts(opts);
    }
  }
}

void _fillHysteria2(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  final hy2 = _map(raw['hysteria2Settings']);
  cfg['type'] = 'hysteria2';
  cfg['password'] = _str(raw['password']) ?? '';
  _applyTls(
    cfg,
    raw,
    sniKey: 'sni',
    forceTls: true,
    omitTlsFlag: true,
    allowReality: false,
  );
  final up = _num(hy2['upMbps']);
  if (up != null && up > 0) cfg['up'] = '$up Mbps';
  final down = _num(hy2['downMbps']);
  if (down != null && down > 0) cfg['down'] = '$down Mbps';
  final obfs = _map(hy2['obfs']);
  if (_str(obfs['type']) case final obfsType?) {
    cfg['obfs'] = obfsType;
    if (_str(obfs['password']) case final obfsPwd?) {
      cfg['obfs-password'] = obfsPwd;
    }
  }
  if (_str(hy2['serverPorts']) case final ports?) {
    cfg['ports'] = ports.replaceAll(':', '-');
  }
  final hop = _str(hy2['hopInterval']);
  if (hop != null) cfg['hop-interval'] = hop;
}

void _fillTuic(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  final tuic = _map(raw['tuicSettings']);
  cfg['type'] = 'tuic';
  cfg['uuid'] = _str(raw['uuid']) ?? '';
  if (_str(raw['password']) case final pwd?) cfg['password'] = pwd;
  _applyTls(
    cfg,
    raw,
    sniKey: 'sni',
    forceTls: true,
    omitTlsFlag: true,
    allowReality: false,
  );
  if (_str(tuic['congestionControl']) case final cc?) {
    cfg['congestion-controller'] = cc;
  }
  if (_str(tuic['udpRelayMode']) case final mode?) {
    cfg['udp-relay-mode'] = mode;
  }
  if (tuic['zeroRttHandshake'] == true) cfg['reduce-rtt'] = true;
}

void _fillNaive(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  final naive = _map(raw['naiveSettings']);
  cfg['type'] = 'naive';
  if (_str(raw['username']) ?? _str(naive['username']) case final u?) {
    cfg['username'] = u;
  }
  if (_str(raw['password']) ?? _str(naive['password']) case final p?) {
    cfg['password'] = p;
  }
  if (naive['quic'] == true ||
      (_str(naive['protocol'])?.toLowerCase() == 'quic')) {
    cfg['quic'] = true;
  }
  if (_num(naive['insecureConcurrency']) case final c? when c > 0) {
    cfg['insecure-concurrency'] = c;
  }
  if (_str(naive['quicCongestionControl']) case final cc?) {
    cfg['quic-congestion-control'] = cc;
  }
  _applyTls(
    cfg,
    raw,
    sniKey: 'sni',
    forceTls: true,
    omitTlsFlag: true,
    allowReality: false,
  );
}

({bool isWarp, WarpMeta? warpMeta}) _fillWireGuard(
  Map<String, dynamic> cfg,
  Map<String, dynamic> raw, {
  required String address,
  required int port,
  required String? createdAt,
}) {
  final wg = _map(raw['wireguardSettings']);
  cfg['type'] = 'wireguard';
  cfg['private-key'] = _str(wg['privateKey']) ?? '';
  cfg['public-key'] = _str(wg['peerPublicKey']) ?? '';
  if (_str(wg['preSharedKey']) case final psk?) cfg['pre-shared-key'] = psk;
  final addrs = _strList(wg['localAddress']);
  String? ipv4;
  String? ipv6;
  for (final addr in addrs) {
    if (addr.contains(':')) {
      ipv6 ??= addr;
    } else {
      ipv4 ??= addr;
    }
  }
  if (ipv4 != null) cfg['ip'] = ipv4;
  if (ipv6 != null) cfg['ipv6'] = ipv6;
  final mtu = _num(wg['mtu']);
  if (mtu != null && mtu > 0) cfg['mtu'] = mtu;
  if (wg['reserved'] is List) {
    final res = (wg['reserved'] as List).map(_num).whereType<int>().toList();
    if (res.length == 3) cfg['reserved'] = res;
  }
  cfg['remote-dns-resolve'] = true;

  final warpDev = _map(wg['warpDevice']);
  final isWarp =
      warpDev.isNotEmpty || address.toLowerCase().contains('cloudflareclient');
  WarpMeta? warpMeta;
  if (isWarp && _str(warpDev['deviceId']) != null) {
    warpMeta = WarpMeta(
      deviceId: _str(warpDev['deviceId']) ?? '',
      accessToken: _str(warpDev['token']) ?? _str(warpDev['accessToken']) ?? '',
      clientId: _str(warpDev['clientId']) ?? '',
      endpoint: address.isNotEmpty ? '$address:$port' : '',
      createdAt: createdAt ?? DateTime.now().toIso8601String(),
      licenseKey: _str(warpDev['licenseKey']),
      accountType: _str(warpDev['accountType']) ?? 'free',
      ipv4: ipv4,
      ipv6: ipv6,
    );
  }
  return (isWarp: isWarp, warpMeta: warpMeta);
}

void _fillSnell(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  final snell = _map(raw['snellSettings']);
  cfg['type'] = 'snell';
  cfg['psk'] = _str(raw['password']) ?? '';
  final version = _num(snell['version']) ?? 4;
  cfg['version'] = version;
  if (snell['reuse'] == true) cfg['reuse'] = true;
  if (version == 6) {
    if (_str(snell['mode']) case final mode?) cfg['mode'] = mode;
    if (_str(snell['userkey']) case final userkey?) cfg['userkey'] = userkey;
  }
  final obfsMode = _str(snell['obfsMode']);
  if (obfsMode != null && obfsMode != 'none') {
    cfg['obfs-opts'] = <String, dynamic>{
      'mode': obfsMode,
      'host': ?_str(snell['obfsHost']),
    };
  }
}

void _fillSsh(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  final ssh = _map(raw['sshSettings']);
  cfg['type'] = 'ssh';
  cfg['username'] = _str(ssh['user']) ?? _str(raw['username']) ?? 'root';
  if (_str(ssh['password']) ?? _str(raw['password']) case final pwd?) {
    cfg['password'] = pwd;
  }
  if (_str(ssh['privateKey']) case final pk?) cfg['private-key'] = pk;
  if (_str(ssh['privateKeyPassphrase']) case final pass?) {
    cfg['private-key-passphrase'] = pass;
  }
  final hostKey = _strList(ssh['hostKey']);
  if (hostKey.isNotEmpty) cfg['host-key'] = hostKey;
  final algos = _strList(ssh['hostKeyAlgorithms']);
  if (algos.isNotEmpty) cfg['host-key-algorithms'] = algos;
}

void _applyTls(
  Map<String, dynamic> cfg,
  Map<String, dynamic> raw, {
  required String sniKey,
  required bool forceTls,
  bool omitTlsFlag = false,
  bool allowReality = true,
}) {
  final security = (_str(raw['security']) ?? '').toLowerCase();
  final tls = _map(raw['tlsSettings']);
  final reality = _map(raw['realitySettings']);
  final rawPubKey = _str(reality['publicKey']);
  final isReality =
      allowReality && (security == 'reality' || rawPubKey != null);
  final isTls = forceTls || security == 'tls' || isReality;
  if (!isTls) return;

  if (!omitTlsFlag) cfg['tls'] = true;
  if (_str(tls['serverName']) case final sni?) cfg[sniKey] = sni;
  if (tls['allowInsecure'] == true) cfg['skip-cert-verify'] = true;
  if (_str(tls['fingerprint']) case final fp?) cfg['client-fingerprint'] = fp;
  final alpn = _strList(tls['alpn']);
  if (alpn.isNotEmpty) cfg['alpn'] = alpn;
  if (isReality && rawPubKey != null) {
    final normalizedPubKey = rawPubKey
        .replaceAll('+', '-')
        .replaceAll('/', '_')
        .replaceAll('=', '');
    final rawSid = _str(reality['shortId']) ?? '';
    final validSid =
        rawSid.isNotEmpty &&
        rawSid.length <= 16 &&
        rawSid.length.isEven &&
        RegExp(r'^[0-9a-fA-F]+$').hasMatch(rawSid);
    cfg['reality-opts'] = <String, dynamic>{
      'public-key': normalizedPubKey,
      if (validSid) 'short-id': rawSid,
    };
  }
}

void _applyTransport(Map<String, dynamic> cfg, Map<String, dynamic> raw) {
  final net = (_str(raw['network']) ?? 'tcp').toLowerCase();
  if (net == 'ws') {
    final ws = _map(raw['wsSettings']);
    cfg['network'] = 'ws';
    cfg['ws-opts'] = <String, dynamic>{
      'path': _str(ws['path']) ?? '/',
      if (ws['headers'] is Map && (ws['headers'] as Map).isNotEmpty)
        'headers': Map<String, dynamic>.from(ws['headers'] as Map),
    };
  } else if (net == 'grpc') {
    final grpc = _map(raw['grpcSettings']);
    cfg['network'] = 'grpc';
    cfg['grpc-opts'] = <String, dynamic>{
      'grpc-service-name': _str(grpc['serviceName']) ?? '',
    };
  } else if (net == 'http' || net == 'h2') {
    final http = _map(raw['httpSettings']);
    cfg['network'] = 'h2';
    cfg['h2-opts'] = <String, dynamic>{
      'path': _str(http['path']) ?? '/',
      if (_strList(http['host']) case final hosts when hosts.isNotEmpty)
        'host': hosts,
    };
  } else if (net == 'httpupgrade') {
    final ws = _map(raw['wsSettings']);
    cfg['network'] = 'ws';
    cfg['ws-opts'] = <String, dynamic>{
      'path': _str(ws['path']) ?? '/',
      'v2ray-http-upgrade': true,
      if (ws['headers'] is Map && (ws['headers'] as Map).isNotEmpty)
        'headers': Map<String, dynamic>.from(ws['headers'] as Map),
    };
  }
}

Map<String, dynamic> _parsePluginOpts(String raw) {
  final out = <String, dynamic>{};
  for (final pair in raw.split(';')) {
    final idx = pair.indexOf('=');
    if (idx <= 0) continue;
    final key = pair.substring(0, idx).trim();
    final value = pair.substring(idx + 1).trim();
    if (key.isNotEmpty) out[key] = value;
  }
  return out;
}
