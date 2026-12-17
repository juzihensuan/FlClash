import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('flag_detect', () {
    test('detects emoji regional indicators first', () {
      expect(detectCountryCode('🇺🇸 US Node'), 'us');
      expect(detectCountryCode('🇯🇵 Tokyo 01'), 'jp');
    });

    test('detects whether name already carries a flag emoji', () {
      expect(hasFlagEmoji('🇯🇵 日本 01'), isTrue);
      expect(hasFlagEmoji('🇭🇰 HK IPLC'), isTrue);
      expect(hasFlagEmoji('🇺🇸 US Node'), isTrue);
      expect(hasFlagEmoji('🏴󠁧󠁢󠁥󠁮󠁧󠁿 London'), isTrue);
      expect(hasFlagEmoji('日本东京 01'), isFalse);
      expect(hasFlagEmoji('HK-Node'), isFalse);
      expect(hasFlagEmoji('US Node'), isFalse);
    });

    test('detects Chinese and English regions without false positives', () {
      expect(detectCountryCode('香港 IPLC 01'), 'hk');
      expect(detectCountryCode('新加坡 02'), 'sg');
      expect(detectCountryCode('Russia Moscow 01'), 'ru');
      expect(detectCountryCode('Berlin DE 01'), 'de');
      expect(detectCountryCode('CN2 GIA 日本 东京'), 'jp');
      expect(detectCountryCode('印度尼西亚 雅加达'), 'id');
      expect(detectCountryCode('印度 孟买'), 'in');
    });

    test('formats localized country display names for ISO alpha-2 codes', () {
      expect(countryDisplayName('jp', chinese: true), '日本 (JP)');
      expect(countryDisplayName('US', chinese: false), 'United States (US)');
      expect(countryDisplayName('sg', chinese: false), 'Singapore (SG)');
      expect(countryDisplayName('zz', chinese: true), 'ZZ');
    });
  });
}
