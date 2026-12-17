import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/services/rule_resource_service.dart';
import 'package:fl_clash/features/workspace/workspace_compiler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('workspace_compiler', () {
    test('compiles nodes, proxy chains, cycle guard, and rules', () {
      const nodeA = ManagedNode(
        id: 'a',
        name: 'Node A',
        config: {
          'name': 'Node A',
          'type': 'vless',
          'server': 'a.example.com',
          'port': 443,
          'uuid': 'u1',
        },
      );
      const nodeB = ManagedNode(
        id: 'b',
        name: 'Node A',
        detourId: 'a',
        config: {
          'name': 'Node A',
          'type': 'anytls',
          'server': 'b.example.com',
          'port': 443,
          'password': 'p1',
        },
      );
      const nodeC = ManagedNode(
        id: 'c',
        name: 'Loop1',
        detourId: 'd',
        config: {
          'name': 'Loop1',
          'type': 'trojan',
          'server': 'c.example.com',
          'port': 443,
          'password': 'p2',
        },
      );
      const nodeD = ManagedNode(
        id: 'd',
        name: 'Loop2',
        detourId: 'c',
        config: {
          'name': 'Loop2',
          'type': 'trojan',
          'server': 'd.example.com',
          'port': 443,
          'password': 'p3',
        },
      );

      final state = WorkspaceState.initial(loaded: true).copyWith(
        nodes: const [nodeA, nodeB, nodeC, nodeD],
        selectedNodeId: 'b',
        appRoutingEnabled: true,
        rules: const [
          FlowRule(
            id: 'r1',
            logic: FlowRuleLogic.and,
            action: FlowRuleAction.proxy,
            targetNodeId: 'a',
            bypassFakeIp: true,
            conditions: [
              FlowRuleCondition(
                type: FlowConditionType.domainSuffix,
                values: ['example.com'],
              ),
              FlowRuleCondition(type: FlowConditionType.port, values: ['443']),
            ],
          ),
          FlowRule(
            id: 'r2',
            action: FlowRuleAction.block,
            conditions: [
              FlowRuleCondition(
                type: FlowConditionType.ipCidr,
                values: ['1.2.3.0/24', '2001:db8::/32'],
              ),
            ],
          ),
        ],
      );

      final compiled = compileWorkspaceConfig(
        state,
        tailscaleEnabled: true,
        ruleResourcesDir: '/tmp/rr',
        fileExists: (path) => path.endsWith('geosite-cn.mrs'),
      );

      expect(compiled.rawConfig['unified-delay'], isTrue);
      expect(compiled.rawConfig['tcp-concurrent'], isTrue);
      expect(compiled.nodeIdToCompiledName['a'], 'Node A');
      expect(compiled.nodeIdToCompiledName['b'], 'Node A #2');
      expect(compiled.selectedProxyName, 'Node A #2');

      final proxies = compiled.rawConfig['proxies'] as List;
      final compiledB = proxies[1] as Map;
      expect(compiledB['dialer-proxy'], 'Node A');
      final compiledC = proxies[2] as Map;
      expect(compiledC.containsKey('dialer-proxy'), isFalse);

      final rules = compiled.rawConfig['rules'] as List<String>;
      expect(
        rules,
        contains('AND,((DOMAIN-SUFFIX,example.com),(DST-PORT,443)),Node A'),
      );
      expect(rules, contains('IP-CIDR,1.2.3.0/24,REJECT,no-resolve'));
      expect(rules, contains('IP-CIDR6,2001:db8::/32,REJECT,no-resolve'));
      expect(rules, contains('RULE-SET,geosite-cn,DIRECT'));
      expect(rules, contains('GEOIP,cn,DIRECT,no-resolve'));
      expect(rules.last, 'MATCH,PROXY');
      expect(compiled.ruleProviders.containsKey('geosite-cn'), isTrue);
      expect(compiled.extraFakeIpFilters, contains('+.example.com'));
    });

    test('supports reverse region routing mode (Return Home)', () {
      final state = WorkspaceState.initial(loaded: true).copyWith(
        appRoutingEnabled: false,
        regionRouting: const RegionRoutingConfig(
          enabled: true,
          region: RegionId.cn,
          reverse: true,
        ),
      );
      final compiled = compileWorkspaceConfig(
        state,
        tailscaleEnabled: false,
        ruleResourcesDir: '/tmp/rr',
        fileExists: (_) => false,
      );
      final rules = compiled.rawConfig['rules'] as List<String>;
      expect(rules, contains('GEOSITE,cn,PROXY'));
      expect(rules, contains('GEOIP,cn,PROXY,no-resolve'));
      expect(rules, contains('GEOSITE,geolocation-!cn,DIRECT'));
      expect(rules.last, 'MATCH,DIRECT');
    });

    test('counts resource references across rules, apps, and region routing', () {
      final state = WorkspaceState.initial(loaded: true);
      final cnRefs = enumerateResourceRefs('builtin:geosite-cn', state);
      expect(cnRefs.any((r) => r.kind == ResourceRefKind.system), isTrue);

      final ytRefs = enumerateResourceRefs('builtin:geosite-youtube', state);
      expect(
        ytRefs.any((r) => r.kind == ResourceRefKind.app && r.id == 'youtube'),
        isTrue,
      );

      expect(
        applyGithubMirror(
          'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/cn.mrs',
          'https://gh-proxy.org/',
        ),
        'https://gh-proxy.org/https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/cn.mrs',
      );
    });

    test(
      'normalizes bare IPs, port ranges, and skips invalid rules/proxies',
      () {
        const brokenProxy = ManagedNode(
          id: 'broken',
          name: 'Broken VLESS',
          config: {
            'name': 'Broken VLESS',
            'type': 'vless',
            'server': 'bad.example.com',
            'port': 443,
            'uuid': '',
          },
        );
        const hy2Node = ManagedNode(
          id: 'hy2',
          name: 'Good HY2',
          config: {
            'name': 'Good HY2',
            'type': 'hysteria2',
            'server': 'hy2.example.com',
            'port': 443,
            'password': 'secret',
            'hop-interval': 30,
            'reality-opts': {'public-key': 'ignored'},
          },
        );
        final state = WorkspaceState.initial(loaded: true).copyWith(
          nodes: const [brokenProxy, hy2Node],
          selectedNodeId: 'hy2',
          rules: const [
            FlowRule(
              id: 'bare-ip',
              action: FlowRuleAction.proxy,
              conditions: [
                FlowRuleCondition(
                  type: FlowConditionType.ipCidr,
                  values: ['45.207.153.181', '2001:db8::1', 'not-an-ip'],
                ),
                FlowRuleCondition(
                  type: FlowConditionType.port,
                  values: ['1000:2000', 'bad-port'],
                ),
              ],
            ),
          ],
        );

        final compiled = compileWorkspaceConfig(
          state,
          tailscaleEnabled: false,
          ruleResourcesDir: '/tmp/rr',
          fileExists: (_) => false,
        );

        final proxies = compiled.rawConfig['proxies'] as List;
        expect(proxies.length, 1);
        final hy2 = proxies.first as Map;
        expect(hy2['hop-interval'], '30');
        expect(hy2.containsKey('reality-opts'), isFalse);

        final rules = compiled.rawConfig['rules'] as List<String>;
        expect(rules, contains('IP-CIDR,45.207.153.181/32,PROXY,no-resolve'));
        expect(rules, contains('IP-CIDR6,2001:db8::1/128,PROXY,no-resolve'));
        expect(rules, contains('DST-PORT,1000-2000,PROXY'));
        expect(rules.any((r) => r.contains('not-an-ip')), isFalse);
        expect(rules.any((r) => r.contains('bad-port')), isFalse);
      },
    );
  });
}
