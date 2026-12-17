import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/workspace/data/latency_presets.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/features/workspace/workspace_storage.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/views/config/latency_test_url.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

void main() {
  group('latency test URL validation', () {
    test('accepts http and https URLs with host', () {
      expect(
        isValidLatencyTestUrl('https://cp.cloudflare.com/generate_204'),
        isTrue,
      );
      expect(
        isValidLatencyTestUrl(
          'http://connectivitycheck.gstatic.com/generate_204',
        ),
        isTrue,
      );
    });

    test('rejects invalid schemes, empty strings, and spaces', () {
      expect(isValidLatencyTestUrl(''), isFalse);
      expect(isValidLatencyTestUrl('ftp://example.com'), isFalse);
      expect(isValidLatencyTestUrl('example.com/204'), isFalse);
      expect(isValidLatencyTestUrl('https://example.com/a b'), isFalse);
      expect(isValidLatencyTestUrl('https://'), isFalse);
    });

    test(
      'visibleCustomTestUrls deduplicates and excludes built-in presets',
      () {
        final result = visibleCustomTestUrls([
          'https://www.gstatic.com/generate_204',
          'https://custom.example.com/204',
          'https://custom.example.com/204',
        ], 'https://selected.example.com/ping');
        expect(result, [
          'https://custom.example.com/204',
          'https://selected.example.com/ping',
        ]);
      },
    );
  });

  group('LatencyTestUrlView widget', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('flclash-latency-url-');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('selects preset and updates patchClashConfigProvider.testUrl', (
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

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(
            locale: Locale('zh'),
            child: LatencyTestUrlView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('内置测速端点'), findsOneWidget);
      expect(find.text('自定义测速端点'), findsOneWidget);

      const targetUrl = 'https://cp.cloudflare.com/generate_204';
      await tester.tap(find.text(targetUrl));
      await tester.pumpAndSettle();

      final cfg = container.read(patchClashConfigProvider);
      expect(cfg.testUrl, targetUrl);
      expect(cfg.generalOverrideKeys, contains(GeneralOverrideKey.testUrl));
    });
  });
}
