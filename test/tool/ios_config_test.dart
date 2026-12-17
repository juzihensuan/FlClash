import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('iOS UI and Liquid Glass defaults', () {
    test('enables ultra Liquid Glass on iOS by default', () {
      expect(defaultLiquidGlassFor(isIOS: true), LiquidGlassMode.ultra);
      expect(defaultLiquidGlassFor(isIOS: false), LiquidGlassMode.none);
      expect(
        defaultThemePropsFor(isIOS: true).liquidGlass,
        LiquidGlassMode.ultra,
      );
      expect(
        defaultThemePropsFor(isIOS: false).liquidGlass,
        LiquidGlassMode.none,
      );
    });

    test(
      'includes iOS in mobile dashboard widgets and excludes desktop-only',
      () {
        expect(
          DashboardWidget.vpnButton.platforms,
          contains(SupportPlatform.IOS),
        );
        expect(
          DashboardWidget.networkTakeover.platforms,
          isNot(contains(SupportPlatform.IOS)),
        );
        expect(
          DashboardWidget.memoryInfo.platforms,
          contains(SupportPlatform.IOS),
        );
        expect(
          androidDefaultDashboardWidgets,
          containsAll([
            DashboardWidget.serviceStatus,
            DashboardWidget.profiles,
          ]),
        );
      },
    );
  });

  group('iOS Xcode project and Codemagic config', () {
    test('configures iOS Info.plist, Swift bridge, and bundle identifier', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('<string>$appName</string>'));
      expect(plist, contains('<string>flclash</string>'));
      expect(plist, contains('CADisableMinimumFrameDurationOnPhone'));

      final pbxproj = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(pbxproj, contains('PRODUCT_BUNDLE_IDENTIFIER = $packageName;'));
      expect(pbxproj, contains('IosServicePlugin.swift'));
      expect(pbxproj, contains('ConcordBridge.swift'));

      expect(File('ios/Shared/ConcordBridge.swift').existsSync(), isTrue);
      expect(File('ios/Runner/IosServicePlugin.swift').existsSync(), isTrue);
      expect(
        File('ios/PacketTunnel/PacketTunnelProvider.swift').existsSync(),
        isTrue,
      );
      expect(File('tool/ios/build_concord_ios.sh').existsSync(), isTrue);
      expect(File('tool/ios/configure_xcode.rb').existsSync(), isTrue);
    });

    test('codemagic.yaml pins Flutter 3.50.2 and iOS version v0.0.1Beta', () {
      final doc =
          loadYaml(File('codemagic.yaml').readAsStringSync()) as YamlMap;
      final workflows = doc['workflows'] as YamlMap;
      for (final name in const ['ios-beta-unsigned', 'ios-beta-signed']) {
        final workflow = workflows[name] as YamlMap;
        final env = workflow['environment'] as YamlMap;
        final vars = env['vars'] as YamlMap;
        expect(env['flutter'], '3.50.2', reason: name);
        expect(vars['RELEASE_TAG'], 'v0.0.1Beta', reason: name);
        expect(vars['IOS_BUILD_NAME'], '0.0.1', reason: name);
        expect(vars['IOS_BUNDLE_ID'], packageName, reason: name);
      }
    });
  });
}
