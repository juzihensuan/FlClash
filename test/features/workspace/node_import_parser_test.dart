import 'dart:convert';

import 'package:fl_clash/features/workspace/parsers/node_import_parser.dart';
import 'package:fl_clash/features/workspace/parsers/share_link_parser.dart';
import 'package:fl_clash/features/workspace/parsers/wg_quick_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('node_import_parser', () {
    test('parses wg-quick conf into Concord wireguard config', () {
      const conf = '''
[Interface]
PrivateKey = privKey123=
Address = 172.16.0.2/32, 2606:4700:110::1/128
MTU = 1280

[Peer]
PublicKey = pubKey456=
Endpoint = engage.cloudflareclient.com:2408
AllowedIPs = 0.0.0.0/0, ::/0
''';
      final parsed = parseWgQuickConf(conf);
      expect(parsed, isNotNull);
      expect(parsed!.config['type'], 'wireguard');
      expect(parsed.config['server'], 'engage.cloudflareclient.com');
      expect(parsed.config['port'], 2408);
      expect(parsed.config['private-key'], 'privKey123=');
      expect(parsed.config['public-key'], 'pubKey456=');
      expect(parsed.config['ip'], '172.16.0.2');
      expect(parsed.config['ipv6'], '2606:4700:110::1');
      expect(parsed.config['mtu'], 1280);
    });

    test('parses sing-box JSON including AnyTLS+REALITY and WireGuard', () {
      final jsonStr = jsonEncode({
        'outbounds': [
          {'type': 'direct', 'tag': 'direct'},
          {
            'type': 'anytls',
            'tag': 'Tokyo AnyTLS',
            'server': 'jp.example.com',
            'server_port': 443,
            'password': 'secret',
            'tls': {
              'enabled': true,
              'server_name': 'www.apple.com',
              'utls': {'enabled': true, 'fingerprint': 'chrome'},
              'reality': {
                'enabled': true,
                'public_key': 'pubkey-xyz',
                'short_id': 'abcd',
              },
            },
          },
        ],
        'endpoints': [
          {
            'type': 'wireguard',
            'tag': 'Home WG',
            'private_key': 'priv',
            'address': ['10.0.0.2/32'],
            'peers': [
              {
                'address': '1.2.3.4',
                'port': 51820,
                'public_key': 'peerpub',
                'reserved': [1, 2, 3],
              },
            ],
          },
        ],
      });

      final res = parseImportContent(jsonStr);
      expect(res.format, ImportFormat.singbox);
      expect(res.nodes.length, 2);
      final anytls = res.nodes[0];
      expect(anytls.protocol, 'anytls');
      expect(anytls.config['sni'], 'www.apple.com');
      expect(
        (anytls.config['reality-opts'] as Map)['public-key'],
        'pubkey-xyz',
      );
      expect((anytls.config['reality-opts'] as Map)['short-id'], 'abcd');
      final wg = res.nodes[1];
      expect(wg.protocol, 'wireguard');
      expect(wg.config['reserved'], [1, 2, 3]);
    });

    test('parses Xray JSON outbounds', () {
      final jsonStr = jsonEncode({
        'outbounds': [
          {'protocol': 'freedom', 'tag': 'direct'},
          {
            'protocol': 'vless',
            'tag': 'US Reality',
            'settings': {
              'vnext': [
                {
                  'address': 'us.example.com',
                  'port': 443,
                  'users': [
                    {
                      'id': '11111111-1111-1111-1111-111111111111',
                      'flow': 'xtls-rprx-vision',
                    },
                  ],
                },
              ],
            },
            'streamSettings': {
              'network': 'tcp',
              'security': 'reality',
              'realitySettings': {
                'serverName': 'www.microsoft.com',
                'publicKey': 'pk123',
                'shortId': '01',
                'fingerprint': 'chrome',
              },
            },
          },
        ],
      });
      final res = parseImportContent(jsonStr);
      expect(res.format, ImportFormat.xray);
      expect(res.nodes.length, 1);
      expect(res.nodes.first.protocol, 'vless');
      expect(res.nodes.first.config['flow'], 'xtls-rprx-vision');
      expect(
        (res.nodes.first.config['reality-opts'] as Map)['public-key'],
        'pk123',
      );
    });

    test('parses Clash YAML with both proxies and proxy-providers', () {
      const yamlStr = '''
proxies:
  - name: HK-01
    type: trojan
    server: hk.example.com
    port: 443
    password: pass
proxy-providers:
  airportA:
    type: http
    url: https://sub.example.com/clash.yaml
    filter: HK|JP
''';
      final res = parseImportContent(yamlStr);
      expect(res.format, ImportFormat.clash);
      expect(res.nodes.length, 1);
      expect(res.nodes.first.name, 'HK-01');
      expect(res.subscriptions.length, 1);
      expect(res.subscriptions.first.name, 'airportA');
      expect(res.subscriptions.first.filter, 'HK|JP');
    });

    test('parses base64 share links including AnyTLS+REALITY and bare IPv6', () {
      final rawLinks = [
        'anytls://mypass@jp.example.com:443?security=reality&sni=www.apple.com&pbk=PUBKEY&sid=12ab&fp=chrome#JP%20AnyTLS',
        'vless://11111111-1111-1111-1111-111111111111@2001:db8::1:443?security=tls&sni=v6.example.com#IPv6Node',
        'hysteria2://hy2pass@sg.example.com:8443?sni=sg.example.com&obfs=salamander&obfs-password=obfspw#SG%20HY2',
      ].join('\n');
      final b64 = base64Encode(utf8.encode(rawLinks));

      final res = parseImportContent(b64);
      expect(res.format, ImportFormat.links);
      expect(res.nodes.length, 3);
      expect(res.nodes[0].protocol, 'anytls');
      expect(
        (res.nodes[0].config['reality-opts'] as Map)['public-key'],
        'PUBKEY',
      );
      expect(res.nodes[1].server, '2001:db8::1');
      expect(res.nodes[1].port, 443);
      expect(res.nodes[2].config['obfs'], 'salamander');

      final encoded = encodeManagedNodeShareLink(res.nodes[0]);
      expect(encoded, isNotNull);
      expect(encoded, contains('anytls://'));
      expect(encoded, contains('security=reality'));
      expect(encoded, contains('pbk=PUBKEY'));
    });
  });
}
