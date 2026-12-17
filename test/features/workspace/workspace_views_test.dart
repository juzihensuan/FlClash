import 'dart:io';

import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/services/flowz_backup_service.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/features/workspace/workspace_storage.dart';
import 'package:fl_clash/views/flowz_restore_sheet.dart';
import 'package:fl_clash/views/nodes/node_card.dart';
import 'package:fl_clash/views/nodes/node_edit_sheet.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/views/nodes/nodes_view.dart';
import 'package:fl_clash/views/routing/app_routing_view.dart';
import 'package:fl_clash/views/routing/rule_resources_view.dart';
import 'package:fl_clash/views/routing/rules_view.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('flclash-ws-ui-');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<void> pumpView(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        locale: const Locale('zh'),
        overrides: [
          workspaceStorageProvider.overrideWithValue(
            WorkspaceStorage(baseDirOverride: tempDir.path),
          ),
        ],
        child: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('NodesView renders tabs and empty state', (tester) async {
    await pumpView(tester, const NodesView());
    expect(find.text('自建节点 (0)'), findsOneWidget);
    expect(find.text('组网 (0)'), findsOneWidget);
    expect(find.text('手动添加节点'), findsOneWidget);
  });

  testWidgets('RulesView renders horizontal category tabs and region routing', (
    tester,
  ) async {
    await pumpView(tester, const RulesView());
    expect(find.text('全部 (0)'), findsOneWidget);
    expect(find.text('代理 (0)'), findsOneWidget);
    expect(find.text('直连 (0)'), findsOneWidget);
    expect(find.text('阻止 (0)'), findsOneWidget);
    expect(find.text('地区分流'), findsOneWidget);
    expect(find.text('反向模式（回国）'), findsOneWidget);
    expect(find.textContaining('匹配优先级'), findsOneWidget);
  });

  testWidgets('AppRoutingView renders built-in presets', (tester) async {
    await pumpView(tester, const AppRoutingView());
    expect(find.text('启用应用分流'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets(
    'RuleResourcesView renders table columns and built-in resources',
    (tester) async {
      await pumpView(tester, const RuleResourcesView());
      expect(find.text('GitHub 加速镜像'), findsOneWidget);
      expect(find.text('自动更新周期'), findsOneWidget);
      expect(find.text('名称'), findsOneWidget);
      expect(find.text('分类'), findsOneWidget);
      expect(find.text('大小'), findsOneWidget);
      expect(find.text('更新于'), findsOneWidget);
      expect(find.text('引用'), findsOneWidget);
      expect(find.text('操作'), findsOneWidget);
    },
  );

  testWidgets('RulesView renders table headers when custom rules exist', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        workspaceStorageProvider.overrideWithValue(
          WorkspaceStorage(baseDirOverride: tempDir.path),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(workspaceProvider.notifier)
        .upsertRule(
          const FlowRule(
            id: 'r1',
            remarks: 'OpenAI',
            action: FlowRuleAction.proxy,
            conditions: [
              FlowRuleCondition(
                type: FlowConditionType.domainSuffix,
                values: ['openai.com'],
              ),
            ],
          ),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('zh'), child: RulesView()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已开启'), findsOneWidget);
    expect(find.text('名称'), findsOneWidget);
    expect(find.text('分类'), findsOneWidget);
    expect(find.text('策略'), findsOneWidget);
    expect(find.text('操作'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RulesView reorder mode fits all four buttons without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        workspaceStorageProvider.overrideWithValue(
          WorkspaceStorage(baseDirOverride: tempDir.path),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(workspaceProvider.notifier)
      ..upsertRule(
        const FlowRule(
          id: 'r1',
          remarks: 'First',
          action: FlowRuleAction.proxy,
          conditions: [
            FlowRuleCondition(
              type: FlowConditionType.domainSuffix,
              values: ['a.test'],
            ),
          ],
        ),
      )
      ..upsertRule(
        const FlowRule(
          id: 'r2',
          remarks: 'Second',
          action: FlowRuleAction.direct,
          conditions: [
            FlowRuleCondition(
              type: FlowConditionType.domainSuffix,
              values: ['b.test'],
            ),
          ],
        ),
      );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('zh'), child: RulesView()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('调整顺序'));
    await tester.pumpAndSettle();
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('NodeEditSheet renders EmojiText for detour node with flag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const frontNode = ManagedNode(
      id: 'front-1',
      name: '🇯🇵 Tokyo Relay',
      config: {
        'name': '🇯🇵 Tokyo Relay',
        'type': 'vless',
        'server': 'jp.test',
        'port': 443,
        'uuid': 'u1',
      },
    );
    const exitNode = ManagedNode(
      id: 'exit-1',
      name: '🇺🇸 US Landing',
      detourId: 'front-1',
      config: {
        'name': '🇺🇸 US Landing',
        'type': 'vless',
        'server': 'us.test',
        'port': 443,
        'uuid': 'u2',
      },
    );

    final container = ProviderContainer(
      overrides: [
        workspaceStorageProvider.overrideWithValue(
          WorkspaceStorage(baseDirOverride: tempDir.path),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(workspaceProvider.notifier)
      ..upsertNode(frontNode)
      ..upsertNode(exitNode);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('zh'),
          child: NodeEditSheet(existing: exitNode),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('链式代理（前置节点）'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is EmojiText && w.text == '🇯🇵 Tokyo Relay',
      ),
      findsOneWidget,
    );
  });

  testWidgets('FlowZRestoreSheet omits general settings category', (
    tester,
  ) async {
    final parsed = parseFlowZBackup(
      '{"version":"1.0","appVersion":"4.3.3","platform":"win32","config":{"servers":[{"id":"s1","name":"JP","protocol":"vless","address":"jp.test","port":443,"uuid":"u"}],"speedTestUrl":"https://cp.cloudflare.com/generate_204"}}',
    );
    await pumpView(tester, FlowZRestoreSheet(backup: parsed));
    expect(find.text('从 FlowZ 备份恢复'), findsOneWidget);
    expect(find.text('4.3.3'), findsOneWidget);
    expect(find.text('手动节点 (1)'), findsOneWidget);
    expect(find.text('通用设置'), findsNothing);
  });

  testWidgets(
    'NodeRow hides duplicate flag badge and allows editing sub node',
    (tester) async {
      var edited = false;
      final actions = NodeActions(
        onSelect: () {},
        onTestLatency: () {},
        onCopyShareLink: () {},
        onCloneToManual: () {},
        onEdit: () => edited = true,
        onDelete: () {},
      );
      const subNodeWithFlag = ManagedNode(
        id: 'sub-1',
        name: '🇯🇵 Tokyo 01',
        source: NodeSource.subscription,
        subscriptionId: 'airport-1',
        config: {
          'name': '🇯🇵 Tokyo 01',
          'type': 'vless',
          'server': 'jp.test',
          'port': 443,
          'uuid': 'u',
        },
      );
      await pumpView(
        tester,
        NodeRow(
          node: subNodeWithFlag,
          isActive: false,
          delayMs: 42,
          testing: false,
          multiSelectMode: false,
          isChecked: false,
          actions: actions,
        ),
      );
      expect(find.byType(NodeFlagBadge), findsNothing);
      await tester.tap(find.byTooltip('编辑'));
      await tester.pump();
      expect(edited, isTrue);
    },
  );
}
