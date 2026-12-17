import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';

const warpApiBase = 'https://api.cloudflareclient.com';
const warpApiVersion = 'v0a2158';
const warpClientVersion = 'a-7.21-0721';
const warpUserAgent = 'okhttp/3.12.1';
const warpDefaultEndpointHost = 'engage.cloudflareclient.com';
const warpDefaultEndpointPort = 2408;
const warpDefaultMtu = 1280;

final BigInt _curveP = (BigInt.one << 255) - BigInt.from(19);
final BigInt _a24 = BigInt.from(121665);

Uint8List x25519ScalarMult(Uint8List scalar, Uint8List uCoord) {
  final kBytes = Uint8List.fromList(scalar);
  kBytes[0] &= 248;
  kBytes[31] &= 127;
  kBytes[31] |= 64;

  final uBytes = Uint8List.fromList(uCoord);
  uBytes[31] &= 127;

  final k = _decodeLittleEndian(kBytes);
  final x1 = _decodeLittleEndian(uBytes) % _curveP;

  var x2 = BigInt.one;
  var z2 = BigInt.zero;
  var x3 = x1;
  var z3 = BigInt.one;
  var swap = 0;

  for (var t = 254; t >= 0; t--) {
    final kt = ((k >> t) & BigInt.one).toInt();
    swap ^= kt;
    if (swap == 1) {
      final tx = x2;
      x2 = x3;
      x3 = tx;
      final tz = z2;
      z2 = z3;
      z3 = tz;
    }
    swap = kt;

    final a = (x2 + z2) % _curveP;
    final aa = (a * a) % _curveP;
    final b = (x2 - z2) % _curveP;
    final bb = (b * b) % _curveP;
    final e = (aa - bb) % _curveP;
    final c = (x3 + z3) % _curveP;
    final d = (x3 - z3) % _curveP;
    final da = (d * a) % _curveP;
    final cb = (c * b) % _curveP;
    final sum = (da + cb) % _curveP;
    final diff = (da - cb) % _curveP;
    x3 = (sum * sum) % _curveP;
    z3 = (x1 * ((diff * diff) % _curveP)) % _curveP;
    x2 = (aa * bb) % _curveP;
    z2 = (e * ((aa + (_a24 * e) % _curveP) % _curveP)) % _curveP;
  }

  if (swap == 1) {
    final tx = x2;
    x2 = x3;
    x3 = tx;
    final tz = z2;
    z2 = z3;
    z3 = tz;
  }

  final invZ2 = z2.modPow(_curveP - BigInt.two, _curveP);
  final out = (x2 * invZ2) % _curveP;
  return _encodeLittleEndian(out);
}

({String privateKey, String publicKey}) generateX25519KeyPair() {
  final rng = Random.secure();
  final privateBytes = Uint8List.fromList(
    List<int>.generate(32, (_) => rng.nextInt(256)),
  );
  final basePoint = Uint8List(32)..[0] = 9;
  final publicBytes = x25519ScalarMult(privateBytes, basePoint);
  return (
    privateKey: base64Encode(privateBytes),
    publicKey: base64Encode(publicBytes),
  );
}

List<int>? reservedFromClientId(String? clientId) {
  if (clientId == null || clientId.trim().isEmpty) return null;
  try {
    final bytes = base64Decode(clientId.trim());
    if (bytes.length < 3) return null;
    return [bytes[0], bytes[1], bytes[2]];
  } catch (_) {
    return null;
  }
}

({String host, int port}) splitWarpEndpoint(String? endpoint) {
  final e = (endpoint ?? '').trim();
  if (e.isEmpty) {
    return (host: warpDefaultEndpointHost, port: warpDefaultEndpointPort);
  }
  final v6 = RegExp(r'^\[(.+)\]:(\d+)$').firstMatch(e);
  if (v6 != null) {
    return (
      host: v6.group(1)!,
      port: int.tryParse(v6.group(2)!) ?? warpDefaultEndpointPort,
    );
  }
  final idx = e.lastIndexOf(':');
  if (idx > 0 && !e.substring(idx + 1).contains(':')) {
    final port = int.tryParse(e.substring(idx + 1));
    if (port != null && port > 0) {
      return (host: e.substring(0, idx), port: port);
    }
  }
  return (host: e, port: warpDefaultEndpointPort);
}

bool isWarpNode(ManagedNode node) {
  if (node.meshKind == MeshKind.warp || node.warpMeta != null) return true;
  if (node.protocol != 'wireguard') return false;
  return node.server.toLowerCase().contains('cloudflareclient.com');
}

class WarpService {
  const WarpService();

  Future<ManagedNode> register({
    String? licenseKey,
    String nodeName = 'Cloudflare WARP',
  }) async {
    final keys = generateX25519KeyPair();
    const base = '$warpApiBase/$warpApiVersion';
    final now = DateTime.now().toUtc().toIso8601String();
    final body = jsonEncode({
      'key': keys.publicKey,
      'install_id': '',
      'fcm_token': '',
      'tos': now,
      'model': 'PC',
      'type': 'Android',
      'locale': 'en_US',
    });

    final regJson = await _requestJson(
      'POST',
      Uri.parse('$base/reg'),
      body: body,
    );

    final deviceId = regJson['id']?.toString() ?? '';
    final token = regJson['token']?.toString() ?? '';
    final config = regJson['config'] is Map
        ? Map<String, dynamic>.from(regJson['config'] as Map)
        : <String, dynamic>{};
    final peers = config['peers'];
    final peer = peers is List && peers.isNotEmpty && peers.first is Map
        ? Map<String, dynamic>.from(peers.first as Map)
        : <String, dynamic>{};
    final peerPublicKey = peer['public_key']?.toString() ?? '';
    final endpointRaw = peer['endpoint'] is Map
        ? (peer['endpoint'] as Map)['host']?.toString()
        : null;
    final iface = config['interface'] is Map
        ? Map<String, dynamic>.from(config['interface'] as Map)
        : <String, dynamic>{};
    final addrs = iface['addresses'] is Map
        ? Map<String, dynamic>.from(iface['addresses'] as Map)
        : <String, dynamic>{};
    final v4 = addrs['v4']?.toString();
    final v6 = addrs['v6']?.toString();
    if (peerPublicKey.isEmpty || (v4 == null && v6 == null)) {
      throw const FormatException('WARP registration missing peer or address');
    }

    var accountType = 'free';
    var effectiveLicense =
        (regJson['account'] is Map
            ? (regJson['account'] as Map)['license']?.toString()
            : null) ??
        '';
    if (regJson['account'] is Map &&
        (regJson['account'] as Map)['warp_plus'] == true) {
      accountType = 'plus';
    }

    final trimmedLicense = licenseKey?.trim() ?? '';
    if (trimmedLicense.isNotEmpty && deviceId.isNotEmpty && token.isNotEmpty) {
      try {
        final applied = await applyLicense(
          deviceId: deviceId,
          accessToken: token,
          licenseKey: trimmedLicense,
        );
        accountType = applied.isPlus ? 'plus' : accountType;
        effectiveLicense = applied.license;
      } catch (_) {
        // Registration succeeded; keep free account if license upgrade fails.
      }
    }

    final ep = splitWarpEndpoint(endpointRaw);
    final clientId = config['client_id']?.toString() ?? '';
    final reserved = reservedFromClientId(clientId);
    final wgConfig = <String, dynamic>{
      'name': nodeName,
      'type': 'wireguard',
      'server': ep.host,
      'port': ep.port,
      'private-key': keys.privateKey,
      'public-key': peerPublicKey,
      if (v4 != null && v4.isNotEmpty) 'ip': v4,
      if (v6 != null && v6.isNotEmpty) 'ipv6': v6,
      'reserved': ?reserved,
      'mtu': warpDefaultMtu,
      'udp': true,
      'remote-dns-resolve': true,
    };

    return ManagedNode(
      id: 'node_$uniqueId',
      name: nodeName,
      config: wgConfig,
      source: NodeSource.mesh,
      meshKind: MeshKind.warp,
      warpMeta: WarpMeta(
        deviceId: deviceId,
        accessToken: token,
        clientId: clientId,
        endpoint: '${ep.host}:${ep.port}',
        createdAt: now,
        licenseKey: effectiveLicense.isEmpty ? null : effectiveLicense,
        accountType: accountType,
        ipv4: v4,
        ipv6: v6,
      ),
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<({bool isPlus, String license})> applyLicense({
    required String deviceId,
    required String accessToken,
    required String licenseKey,
  }) async {
    final trimmed = licenseKey.trim();
    if (deviceId.isEmpty || accessToken.isEmpty || trimmed.isEmpty) {
      throw ArgumentError('WARP device credentials and license are required');
    }
    final uri = Uri.parse('$warpApiBase/$warpApiVersion/reg/$deviceId/account');
    final resp = await _requestJson(
      'PUT',
      uri,
      accessToken: accessToken,
      body: jsonEncode({'license': trimmed}),
    );
    return (
      isPlus: resp['warp_plus'] == true,
      license: resp['license']?.toString() ?? trimmed,
    );
  }

  Future<bool> unregister({
    required String deviceId,
    required String accessToken,
  }) async {
    if (deviceId.isEmpty || accessToken.isEmpty) return true;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$warpApiBase/$warpApiVersion/reg/$deviceId');
      final req = await client.deleteUrl(uri);
      _applyHeaders(req, accessToken: accessToken);
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain<void>();
      return resp.statusCode == 204 ||
          resp.statusCode == 200 ||
          resp.statusCode == 404;
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    Uri uri, {
    String? accessToken,
    String? body,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.openUrl(method, uri);
      _applyHeaders(req, accessToken: accessToken);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(body);
      }
      final resp = await req.close().timeout(const Duration(seconds: 15));
      final text = await utf8.decodeStream(resp);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final snippet = text.length > 200 ? text.substring(0, 200) : text;
        throw HttpException('WARP API ${resp.statusCode}: $snippet', uri: uri);
      }
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        throw const FormatException('WARP API returned non-object JSON');
      }
      return Map<String, dynamic>.from(decoded);
    } finally {
      client.close();
    }
  }

  void _applyHeaders(HttpClientRequest req, {String? accessToken}) {
    req.headers.set(HttpHeaders.userAgentHeader, warpUserAgent);
    req.headers.set('CF-Client-Version', warpClientVersion);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (accessToken != null && accessToken.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
    }
  }
}

BigInt _decodeLittleEndian(Uint8List bytes) {
  var result = BigInt.zero;
  for (var i = bytes.length - 1; i >= 0; i--) {
    result = (result << 8) | BigInt.from(bytes[i]);
  }
  return result;
}

Uint8List _encodeLittleEndian(BigInt value) {
  final out = Uint8List(32);
  var v = value;
  for (var i = 0; i < 32; i++) {
    out[i] = (v & BigInt.from(0xFF)).toInt();
    v >>= 8;
  }
  return out;
}

const warpService = WarpService();
