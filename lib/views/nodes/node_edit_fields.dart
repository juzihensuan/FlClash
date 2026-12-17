import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/parsers/wg_quick_parser.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/widgets.dart';
import 'package:yaml/yaml.dart';

const List<String> editableNodeProtocols = [
  'vless',
  'anytls',
  'trojan',
  'vmess',
  'ss',
  'hysteria2',
  'tuic',
  'wireguard',
  'snell',
  'ssh',
  'socks5',
  'http',
];

class NodeFormControllers {
  NodeFormControllers(Map<String, dynamic> initial) {
    loadFromConfig(initial);
  }

  final name = TextEditingController();
  final server = TextEditingController();
  final port = TextEditingController();
  final uuid = TextEditingController();
  final password = TextEditingController();
  final username = TextEditingController();
  final cipher = TextEditingController();
  final flow = TextEditingController();
  final alterId = TextEditingController();
  final sni = TextEditingController();
  final fingerprint = TextEditingController();
  final alpn = TextEditingController();
  final realityPublicKey = TextEditingController();
  final realityShortId = TextEditingController();
  final wsPath = TextEditingController();
  final wsHost = TextEditingController();
  final grpcService = TextEditingController();
  final obfs = TextEditingController();
  final obfsPassword = TextEditingController();
  final congestionControl = TextEditingController();
  final udpRelayMode = TextEditingController();
  final wgPrivateKey = TextEditingController();
  final wgPublicKey = TextEditingController();
  final wgPreSharedKey = TextEditingController();
  final wgIp = TextEditingController();
  final wgIpv6 = TextEditingController();
  final wgMtu = TextEditingController();
  final wgReserved = TextEditingController();
  final psk = TextEditingController();
  final snellVersion = TextEditingController();
  final anyTlsIdleCheck = TextEditingController();
  final anyTlsIdleTimeout = TextEditingController();
  final anyTlsMinIdle = TextEditingController();
  final rawYaml = TextEditingController();

  void loadFromConfig(Map<String, dynamic> cfg) {
    name.text = cfg['name']?.toString() ?? '';
    server.text = cfg['server']?.toString() ?? '';
    port.text = cfg['port']?.toString() ?? '443';
    uuid.text = cfg['uuid']?.toString() ?? '';
    password.text = cfg['password']?.toString() ?? '';
    username.text = cfg['username']?.toString() ?? '';
    cipher.text = cfg['cipher']?.toString() ?? '';
    flow.text = cfg['flow']?.toString() ?? '';
    alterId.text = cfg['alterId']?.toString() ?? '0';
    sni.text = (cfg['sni'] ?? cfg['servername'])?.toString() ?? '';
    fingerprint.text = cfg['client-fingerprint']?.toString() ?? 'chrome';
    alpn.text = cfg['alpn'] is List ? (cfg['alpn'] as List).join(', ') : '';

    final reality = cfg['reality-opts'] is Map
        ? cfg['reality-opts'] as Map
        : const {};
    realityPublicKey.text = reality['public-key']?.toString() ?? '';
    realityShortId.text = reality['short-id']?.toString() ?? '';

    final wsOpts = cfg['ws-opts'] is Map ? cfg['ws-opts'] as Map : const {};
    final wsHeaders = wsOpts['headers'] is Map
        ? wsOpts['headers'] as Map
        : const {};
    wsPath.text = wsOpts['path']?.toString() ?? '/';
    wsHost.text = wsHeaders['Host']?.toString() ?? '';

    final grpcOpts = cfg['grpc-opts'] is Map
        ? cfg['grpc-opts'] as Map
        : const {};
    grpcService.text = grpcOpts['grpc-service-name']?.toString() ?? '';

    obfs.text = cfg['obfs']?.toString() ?? '';
    obfsPassword.text = cfg['obfs-password']?.toString() ?? '';
    congestionControl.text = cfg['congestion-controller']?.toString() ?? 'bbr';
    udpRelayMode.text = cfg['udp-relay-mode']?.toString() ?? 'native';

    wgPrivateKey.text = cfg['private-key']?.toString() ?? '';
    wgPublicKey.text = cfg['public-key']?.toString() ?? '';
    wgPreSharedKey.text = cfg['pre-shared-key']?.toString() ?? '';
    wgIp.text = cfg['ip']?.toString() ?? '';
    wgIpv6.text = cfg['ipv6']?.toString() ?? '';
    wgMtu.text = cfg['mtu']?.toString() ?? '1280';
    wgReserved.text = cfg['reserved'] is List
        ? (cfg['reserved'] as List).join(', ')
        : '';

    psk.text = cfg['psk']?.toString() ?? '';
    snellVersion.text = cfg['version']?.toString() ?? '4';
    anyTlsIdleCheck.text = cfg['idle-session-check-interval']?.toString() ?? '';
    anyTlsIdleTimeout.text = cfg['idle-session-timeout']?.toString() ?? '';
    anyTlsMinIdle.text = cfg['min-idle-session']?.toString() ?? '';
    rawYaml.text = yaml.encode(cfg);
  }

  Map<String, dynamic> buildConfig({
    required String protocol,
    required String network,
    required bool tlsEnabled,
    required bool realityEnabled,
    required bool skipCertVerify,
    required bool udpEnabled,
  }) {
    final resolvedName = name.text.trim().isEmpty
        ? '${customProxyTypeLabel(protocol)} ${server.text.trim()}'
        : name.text.trim();
    final portNum = int.tryParse(port.text.trim()) ?? 443;
    final map = <String, dynamic>{
      'name': resolvedName,
      'type': protocol,
      'server': server.text.trim(),
      'port': portNum,
      if (udpEnabled) 'udp': true,
    };

    switch (protocol) {
      case 'vless':
        map['uuid'] = uuid.text.trim();
        if (flow.text.trim().isNotEmpty) map['flow'] = flow.text.trim();
        _applyTlsAndReality(
          map,
          tlsEnabled: tlsEnabled,
          realityEnabled: realityEnabled,
          skipCertVerify: skipCertVerify,
          sniKey: 'servername',
        );
        _applyTransport(map, network);
      case 'vmess':
        map['uuid'] = uuid.text.trim();
        map['alterId'] = int.tryParse(alterId.text.trim()) ?? 0;
        map['cipher'] = cipher.text.trim().isEmpty
            ? 'auto'
            : cipher.text.trim();
        _applyTlsAndReality(
          map,
          tlsEnabled: tlsEnabled,
          realityEnabled: false,
          skipCertVerify: skipCertVerify,
          sniKey: 'servername',
        );
        _applyTransport(map, network);
      case 'trojan':
        map['password'] = password.text.trim();
        _applyTlsAndReality(
          map,
          tlsEnabled: true,
          realityEnabled: realityEnabled,
          skipCertVerify: skipCertVerify,
          sniKey: 'sni',
          omitTlsFlag: true,
        );
        _applyTransport(map, network);
      case 'anytls':
        map['password'] = password.text.trim();
        _applyTlsAndReality(
          map,
          tlsEnabled: true,
          realityEnabled: realityEnabled,
          skipCertVerify: skipCertVerify,
          sniKey: 'sni',
          omitTlsFlag: true,
        );
        _putIntIfPositive(
          map,
          'idle-session-check-interval',
          anyTlsIdleCheck.text,
        );
        _putIntIfPositive(map, 'idle-session-timeout', anyTlsIdleTimeout.text);
        _putIntIfPositive(map, 'min-idle-session', anyTlsMinIdle.text);
      case 'ss':
        map['cipher'] = cipher.text.trim().isEmpty
            ? 'aes-256-gcm'
            : cipher.text.trim();
        map['password'] = password.text.trim();
      case 'hysteria2':
        map['password'] = password.text.trim();
        if (sni.text.trim().isNotEmpty) map['sni'] = sni.text.trim();
        if (skipCertVerify) map['skip-cert-verify'] = true;
        if (obfs.text.trim().isNotEmpty) {
          map['obfs'] = obfs.text.trim();
          if (obfsPassword.text.trim().isNotEmpty) {
            map['obfs-password'] = obfsPassword.text.trim();
          }
        }
      case 'tuic':
        map['uuid'] = uuid.text.trim();
        if (password.text.trim().isNotEmpty) {
          map['password'] = password.text.trim();
        }
        if (sni.text.trim().isNotEmpty) map['sni'] = sni.text.trim();
        if (skipCertVerify) map['skip-cert-verify'] = true;
        if (congestionControl.text.trim().isNotEmpty) {
          map['congestion-controller'] = congestionControl.text.trim();
        }
        if (udpRelayMode.text.trim().isNotEmpty) {
          map['udp-relay-mode'] = udpRelayMode.text.trim();
        }
      case 'wireguard':
        map['private-key'] = wgPrivateKey.text.trim();
        map['public-key'] = wgPublicKey.text.trim();
        if (wgPreSharedKey.text.trim().isNotEmpty) {
          map['pre-shared-key'] = wgPreSharedKey.text.trim();
        }
        if (wgIp.text.trim().isNotEmpty) map['ip'] = wgIp.text.trim();
        if (wgIpv6.text.trim().isNotEmpty) map['ipv6'] = wgIpv6.text.trim();
        _putIntIfPositive(map, 'mtu', wgMtu.text);
        final res = wgReserved.text
            .split(',')
            .map((e) => int.tryParse(e.trim()))
            .whereType<int>()
            .toList();
        if (res.length == 3) map['reserved'] = res;
        map['remote-dns-resolve'] = true;
      case 'snell':
        map['psk'] = psk.text.trim();
        map['version'] = int.tryParse(snellVersion.text.trim()) ?? 4;
      case 'ssh':
        if (username.text.trim().isNotEmpty) {
          map['username'] = username.text.trim();
        }
        if (password.text.trim().isNotEmpty) {
          map['password'] = password.text.trim();
        }
        if (wgPrivateKey.text.trim().isNotEmpty) {
          map['private-key'] = wgPrivateKey.text.trim();
        }
      case 'socks5':
      case 'http':
        if (username.text.trim().isNotEmpty) {
          map['username'] = username.text.trim();
        }
        if (password.text.trim().isNotEmpty) {
          map['password'] = password.text.trim();
        }
        if (tlsEnabled) map['tls'] = true;
        if (skipCertVerify) map['skip-cert-verify'] = true;
    }
    return map;
  }

  void _applyTlsAndReality(
    Map<String, dynamic> map, {
    required bool tlsEnabled,
    required bool realityEnabled,
    required bool skipCertVerify,
    required String sniKey,
    bool omitTlsFlag = false,
  }) {
    if (!tlsEnabled && !realityEnabled) return;
    if (!omitTlsFlag) map['tls'] = true;
    if (sni.text.trim().isNotEmpty) map[sniKey] = sni.text.trim();
    if (skipCertVerify) map['skip-cert-verify'] = true;
    if (fingerprint.text.trim().isNotEmpty) {
      map['client-fingerprint'] = fingerprint.text.trim();
    }
    final alpnList = alpn.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (alpnList.isNotEmpty) map['alpn'] = alpnList;
    if (realityEnabled) {
      map['reality-opts'] = <String, dynamic>{
        if (realityPublicKey.text.trim().isNotEmpty)
          'public-key': realityPublicKey.text.trim(),
        if (realityShortId.text.trim().isNotEmpty)
          'short-id': realityShortId.text.trim(),
      };
    }
  }

  void _applyTransport(Map<String, dynamic> map, String network) {
    if (network == 'ws') {
      map['network'] = 'ws';
      map['ws-opts'] = <String, dynamic>{
        'path': wsPath.text.trim().isEmpty ? '/' : wsPath.text.trim(),
        if (wsHost.text.trim().isNotEmpty)
          'headers': {'Host': wsHost.text.trim()},
      };
    } else if (network == 'grpc') {
      map['network'] = 'grpc';
      map['grpc-opts'] = <String, dynamic>{
        'grpc-service-name': grpcService.text.trim(),
      };
    }
  }

  void _putIntIfPositive(Map<String, dynamic> map, String key, String raw) {
    final v = int.tryParse(raw.trim());
    if (v != null && v > 0) map[key] = v;
  }

  bool tryFillFromWgQuick(String raw) {
    final parsed = parseWgQuickConf(raw, fallbackName: name.text.trim());
    if (parsed == null) return false;
    loadFromConfig(parsed.config);
    return true;
  }

  void dispose() {
    name.dispose();
    server.dispose();
    port.dispose();
    uuid.dispose();
    password.dispose();
    username.dispose();
    cipher.dispose();
    flow.dispose();
    alterId.dispose();
    sni.dispose();
    fingerprint.dispose();
    alpn.dispose();
    realityPublicKey.dispose();
    realityShortId.dispose();
    wsPath.dispose();
    wsHost.dispose();
    grpcService.dispose();
    obfs.dispose();
    obfsPassword.dispose();
    congestionControl.dispose();
    udpRelayMode.dispose();
    wgPrivateKey.dispose();
    wgPublicKey.dispose();
    wgPreSharedKey.dispose();
    wgIp.dispose();
    wgIpv6.dispose();
    wgMtu.dispose();
    wgReserved.dispose();
    psk.dispose();
    snellVersion.dispose();
    anyTlsIdleCheck.dispose();
    anyTlsIdleTimeout.dispose();
    anyTlsMinIdle.dispose();
    rawYaml.dispose();
  }
}

Map<String, dynamic>? parseRawNodeMapping(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  try {
    final dynamic decoded = trimmed.startsWith('{')
        ? jsonDecode(trimmed)
        : loadYaml(trimmed);
    final plain = _toPlain(decoded);
    if (plain is Map<String, dynamic> && plain['type'] is String) {
      return plain;
    }
  } catch (_) {
    return null;
  }
  return null;
}

dynamic _toPlain(dynamic value) {
  if (value is YamlMap) {
    return {for (final e in value.entries) e.key.toString(): _toPlain(e.value)};
  }
  if (value is YamlList) return value.map(_toPlain).toList();
  if (value is Map) {
    return {for (final e in value.entries) e.key.toString(): _toPlain(e.value)};
  }
  if (value is List) return value.map(_toPlain).toList();
  return value;
}

String describeDetourName(List<ManagedNode> allNodes, String? detourId) {
  if (detourId == null || detourId.isEmpty) return '';
  for (final n in allNodes) {
    if (n.id == detourId) return n.name;
  }
  return '';
}
