import 'dart:convert';

import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/services/flowz_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('looksLikeFlowZBackup & parseFlowZBackup', () {
    test('parses modern wrapped FlowZ backup with all protocols and sections', () {
      final sample = jsonEncode({
        'version': '1.0',
        'appVersion': '4.3.3',
        'platform': 'darwin',
        'exportedAt': '2026-04-01T10:00:00.000Z',
        'config': {
          'selectedServerId': 'srv-anytls',
          'servers': [
            {
              'id': 'srv-anytls',
              'name': 'JP AnyTLS REALITY',
              'protocol': 'anytls',
              'address': 'jp.example.com',
              'port': 443,
              'password': 'secret',
              'security': 'reality',
              'tlsSettings': {
                'serverName': 'www.apple.com',
                'fingerprint': 'chrome',
                'alpn': ['h2'],
              },
              'realitySettings': {'publicKey': 'pubkey123', 'shortId': 'ab12'},
              'anyTlsSettings': {
                'idleSessionCheckInterval': '30s',
                'idleSessionTimeout': '45s',
                'minIdleSession': 2,
              },
            },
            {
              'id': 'srv-ss-stls',
              'name': 'SG ShadowTLS',
              'protocol': 'shadowsocks',
              'address': 'sg.example.com',
              'port': 8443,
              'detour': 'srv-anytls',
              'shadowsocksSettings': {
                'method': '2022-blake3-aes-128-gcm',
                'password': 'sspwd',
              },
              'shadowTlsSettings': {
                'sni': 'www.microsoft.com',
                'password': 'stlspwd',
                'fingerprint': 'firefox',
              },
            },
            {
              'id': 'srv-warp',
              'name': 'Cloudflare WARP',
              'protocol': 'wireguard',
              'address': 'engage.cloudflareclient.com',
              'port': 2408,
              'wireguardSettings': {
                'privateKey': 'priv',
                'peerPublicKey': 'pub',
                'localAddress': ['172.16.0.2/32', '2606:4700::2/128'],
                'mtu': 1280,
                'reserved': [1, 2, 3],
                'warpDevice': {'deviceId': 'dev-1', 'token': 'tok-1'},
              },
            },
            {
              'id': 'srv-ts',
              'name': 'My Tailnet',
              'protocol': 'tailscale',
              'address': '',
              'port': 0,
              'tailscaleSettings': {
                'hostname': 'my-win-pc',
                'controlUrl': 'https://headscale.example.com',
                'acceptRoutes': true,
                'exitNode': '100.64.0.10',
                'exitNodeAllowLanAccess': true,
              },
            },
            {
              'id': 'srv-sub-1',
              'name': 'US Sub Node',
              'protocol': 'vless',
              'address': 'us.example.com',
              'port': 443,
              'subscriptionId': 'sub-1',
              'uuid': '11111111-2222-3333-4444-555555555555',
              'flow': 'xtls-rprx-vision',
              'security': 'tls',
              'tlsSettings': {'serverName': 'us.example.com'},
            },
          ],
          'subscriptions': [
            {
              'id': 'sub-1',
              'name': 'Airport A',
              'url': 'https://sub.example.com/clash',
              'autoUpdate': true,
              'updateViaProxy': true,
              'createdAt': '2026-01-01T00:00:00.000Z',
            },
          ],
          'customRules': [
            {
              'id': 'rule-1',
              'type': 'domainSuffix',
              'values': ['example.org'],
              'conditions': [
                {
                  'type': 'domainSuffix',
                  'values': ['example.org'],
                },
                {
                  'type': 'port',
                  'values': ['443'],
                },
              ],
              'combineMode': 'and',
              'action': 'proxy',
              'targetServerId': 'srv-anytls',
              'enabled': true,
              'bypassFakeIP': true,
              'remarks': 'Multi cond',
            },
            {
              'id': 'rule-mac-proc',
              'type': 'processName',
              'values': ['Safari'],
              'action': 'direct',
              'enabled': true,
              'remarks': 'macOS proc',
            },
          ],
          'ruleResources': [
            {
              'id': 'geosite-openai',
              'name': 'OpenAI',
              'category': 'geosite',
              'sourceUrl':
                  'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo/geosite/openai.srs',
              'fileName': 'geosite-openai.srs',
              'format': 'binary',
              'size': 2048,
              'downloadedAt': '2026-03-01T00:00:00.000Z',
            },
          ],
          'appRoutingEnabled': true,
          'appRules': [
            {
              'appId': 'youtube',
              'action': 'proxy',
              'enabled': true,
              'targetServerId': 'srv-anytls',
            },
            {'appId': 'custom-my-app', 'action': 'direct', 'enabled': true},
          ],
          'customAppPresets': [
            {
              'id': 'custom-my-app',
              'name': 'My Local Tool',
              'emoji': '🛠️',
              'geositeTags': ['private'],
              'processNames': ['mytool.exe'],
              'category': 'tools',
            },
          ],
          'regionRouting': {'enabled': true, 'region': 'cn', 'reverse': true},
          'bypassLAN': false,
          'ghProxyPrefix': 'https://gh-proxy.org/',
          'ruleResourceAutoUpdate': true,
          'ruleResourceUpdateIntervalHours': 12,
          'subscriptionProxyPolicy': 'proxy',
          'speedTestUrl': 'https://cp.cloudflare.com/generate_204',
          'mixedPort': 7897,
          'allowLan': true,
        },
      });

      expect(looksLikeFlowZBackup(sample), isTrue);
      final parsed = parseFlowZBackup(sample, currentPlatform: 'win32');

      expect(parsed.appVersion, '4.3.3');
      expect(parsed.platform, 'darwin');
      expect(parsed.manualNodes.length, 2);
      expect(parsed.meshNodes.length, 1);
      expect(parsed.tailscaleConfig, isNotNull);
      expect(parsed.subscriptions.length, 1);
      expect(parsed.subscriptionNodes.length, 1);

      final anytls = parsed.manualNodes.firstWhere((n) => n.id == 'srv-anytls');
      expect(anytls.protocol, 'anytls');
      expect(anytls.config['reality-opts']['public-key'], 'pubkey123');
      expect(anytls.config['reality-opts']['short-id'], 'ab12');
      expect(anytls.config['idle-session-check-interval'], 30);
      expect(anytls.config['idle-session-timeout'], 45);
      expect(anytls.config['min-idle-session'], 2);

      final stls = parsed.manualNodes.firstWhere((n) => n.id == 'srv-ss-stls');
      expect(stls.detourId, 'srv-anytls');
      expect(stls.config['plugin'], 'shadow-tls');
      expect(stls.config['plugin-opts']['host'], 'www.microsoft.com');

      final warp = parsed.meshNodes.first;
      expect(warp.meshKind, MeshKind.warp);
      expect(warp.warpMeta?.deviceId, 'dev-1');
      expect(warp.warpMeta?.accessToken, 'tok-1');
      expect(warp.config['ip'], '172.16.0.2/32');
      expect(warp.config['ipv6'], '2606:4700::2/128');

      expect(parsed.tailscaleConfig!.hostname, 'my-win-pc');
      expect(parsed.tailscaleConfig!.exitNode, '100.64.0.10');

      expect(parsed.rules.length, 2);
      expect(parsed.rules.first.logic, FlowRuleLogic.and);
      expect(parsed.rules.first.bypassFakeIp, isTrue);
      expect(parsed.rules[1].enabled, isFalse);
      expect(parsed.disabledCrossPlatformRuleCount, 1);

      expect(parsed.ruleResources.length, 1);
      expect(
        parsed.ruleResources.first.sourceUrl,
        'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/openai.mrs',
      );
      expect(parsed.ruleResources.first.format, RuleResourceFormat.mrs);
    });

    test('parses legacy raw UserConfig and legacy domain rules', () {
      final legacy = jsonEncode({
        'servers': [
          {
            'id': 's1',
            'name': 'HK Trojan',
            'protocol': 'trojan',
            'address': 'hk.example.com',
            'port': 443,
            'password': 'pw',
          },
        ],
        'customRules': [
          {
            'id': 'old-1',
            'domains': ['foo.com', 'bar.com'],
            'ipCidr': ['1.1.1.0/24'],
            'action': 'direct',
            'enabled': true,
          },
        ],
      });

      expect(looksLikeFlowZBackup(legacy), isTrue);
      final parsed = parseFlowZBackup(legacy);
      expect(parsed.isLegacy, isTrue);
      expect(parsed.manualNodes.length, 1);
      expect(parsed.rules.length, 1);
      expect(parsed.rules.first.conditions.length, 2);
    });

    test(
      'selective category restore skips empty categories in replace mode',
      () {
        const existingManual = ManagedNode(
          id: 'keep-me',
          name: 'Existing Manual',
          config: {
            'name': 'Existing Manual',
            'type': 'trojan',
            'server': 'old.example.com',
            'port': 443,
            'password': 'x',
          },
          source: NodeSource.manual,
        );
        final current = WorkspaceState.initial(
          loaded: true,
        ).copyWith(nodes: [existingManual], selectedNodeId: 'keep-me');

        final backupOnlyRules = parseFlowZBackup(
          jsonEncode({
            'version': '1.0',
            'config': {
              'servers': <dynamic>[],
              'customRules': [
                {
                  'id': 'r-bare-ip',
                  'type': 'ipCidr',
                  'values': ['45.207.153.181'],
                  'action': 'proxy',
                  'enabled': true,
                },
              ],
              'bypassLAN': false,
            },
          }),
        );

        final merged = mergeFlowZBackup(
          current: current,
          backup: backupOnlyRules,
          categories: FlowZBackupCategory.values.toSet(),
          replaceMode: true,
        );

        expect(merged.state.manualNodes.length, 1);
        expect(merged.state.manualNodes.first.id, 'keep-me');
        expect(merged.state.bypassLan, isTrue);
        expect(merged.state.rules.first.conditions.first.values, [
          '45.207.153.181/32',
        ]);
      },
    );

    test(
      'converts naive natively and preserves hysteria2 string hop-interval',
      () {
        final parsed = parseFlowZBackup(
          jsonEncode({
            'version': '1.0',
            'config': {
              'servers': [
                {
                  'id': 'n1',
                  'name': 'Naive Node',
                  'protocol': 'naive',
                  'address': 'naive.example.com',
                  'port': 443,
                  'username': 'u',
                  'password': 'p',
                  'naiveSettings': {'quic': true},
                  'tlsSettings': {'serverName': 'naive.example.com'},
                },
                {
                  'id': 'h1',
                  'name': 'HY2 Node',
                  'protocol': 'hysteria2',
                  'address': 'hy2.example.com',
                  'port': 443,
                  'password': 'secret',
                  'hysteria2Settings': {'hopInterval': '30s'},
                },
              ],
            },
          }),
        );

        final naive = parsed.manualNodes.firstWhere((n) => n.id == 'n1');
        expect(naive.config['type'], 'naive');
        expect(naive.config['quic'], isTrue);
        expect(naive.config['sni'], 'naive.example.com');

        final hy2 = parsed.manualNodes.firstWhere((n) => n.id == 'h1');
        expect(hy2.config['hop-interval'], '30s');
      },
    );

    test('rewrites SagerNet and MetaCubeX sing .srs URLs to meta .mrs', () {
      expect(
        rewriteFlowZRuleUrl(
          'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-netflix.srs',
        ),
        'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/netflix.mrs',
      );
      expect(
        rewriteFlowZRuleUrl(
          'https://raw.githubusercontent.com/SagerNet/sing-geoip/refs/heads/rule-set/geoip-telegram.srs',
        ),
        'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip/telegram.mrs',
      );
    });
  });
}
