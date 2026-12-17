import 'package:fl_clash/common/app_update.dart';
import 'package:fl_clash/common/release_version.dart';
import 'package:flutter_test/flutter_test.dart';

ReleaseVersion _v(String tag) => ReleaseVersion.tryParse(tag)!;

void main() {
  group('ReleaseVersion', () {
    test('orders prereleases numerically and below their release', () {
      final ordered = [
        'v1.1.9',
        'v1.2.0-pre.1',
        'v1.2.0-pre.2',
        'v1.2.0-pre.10',
        'v1.2.0',
        'v1.2.1-pre.1',
        'v1.10.0',
      ];
      final shuffled = [...ordered.reversed]..shuffle();
      expect((shuffled..sort((a, b) => _v(a).compareTo(_v(b)))), ordered);
    });

    test('ranks a rebuild above its prerelease and below the next one', () {
      expect(_v('v1.2.0-pre.2+1'), greaterThan(_v('v1.2.0-pre.2')));
      expect(_v('v1.2.0-pre.2+2'), greaterThan(_v('v1.2.0-pre.2+1')));
      expect(_v('v1.2.0-pre.2+9'), lessThan(_v('v1.2.0-pre.3')));
      expect(_v('v1.2.0-pre.2+9'), lessThan(_v('v1.2.0')));
      expect(_v('v1.2.0-pre.2+1').comparePrecedence(_v('v1.2.0-pre.2')), 0);
    });

    test('orders rs prereleases the same way', () {
      expect(_v('v1.2.0-rs.2'), lessThan(_v('v1.2.0-rs.10')));
      expect(_v('v1.2.0-rs.2+1'), greaterThan(_v('v1.2.0-rs.2')));
      expect(_v('v1.2.0-rs.10'), lessThan(_v('v1.2.1-rs.1')));
    });

    test('follows semver for identifiers of mixed kinds', () {
      expect(_v('v1.0.0-alpha'), lessThan(_v('v1.0.0-alpha.1')));
      expect(_v('v1.0.0-1'), lessThan(_v('v1.0.0-alpha')));
      expect(_v('v1.0.0-alpha.beta'), lessThan(_v('v1.0.0-beta')));
    });

    test('ranks an identifier of more than digits as alphanumeric', () {
      expect(_v('v1.0.0-pre.20'), lessThan(_v('v1.0.0-pre.0x10')));
      expect(_v('v1.0.0-pre.1'), lessThan(_v('v1.0.0-pre.-1')));
      expect(
        _v('v1.0.0-pre.9223372036854775807'),
        lessThan(_v('v1.0.0-pre.99999999999999999999')),
      );
    });

    test('publishes only a release and a numbered pre', () {
      expect(_v('v1.2.0').isPublished, isTrue);
      expect(_v('v1.2.0-pre.1').isPublished, isTrue);
      expect(_v('v1.2.0-pre.1+2').isPublished, isTrue);
      for (final tag in [
        'v1.2.0+1',
        'v1.2.0-rs.1',
        'v1.2.0-rs.1+2',
        'v1.2.0-pre',
        'v1.2.0-pre.x',
        'v1.2.0-pre.1.2',
        'v1.2.0-beta.1',
        'v1.2.0-nightly.20261106.394f5bb',
      ]) {
        expect(_v(tag).isPublished, isFalse, reason: tag);
      }
      expect(_v('v1.2.0-pre.1').isPrerelease, isTrue);
      expect(_v('v1.2.0').isPrerelease, isFalse);
    });

    test('accepts a version without the v and rejects what is no tag', () {
      expect(_v('1.2.3').compareTo(_v('v1.2.3')), 0);
      expect(ReleaseVersion.tryParse('latest'), isNull);
      expect(ReleaseVersion.tryParse('v1.2'), isNull);
      expect(ReleaseVersion.tryParse('v1.2.3+build.1'), isNull);
      expect(ReleaseVersion.tryParse(''), isNull);
    });

    test('prints back the tag it was read from', () {
      for (final tag in [
        'v1.2.3',
        'v0.9.6.1',
        'v1.2.3-pre.4',
        'v1.2.3-rs.1+2',
      ]) {
        expect(_v(tag).toString(), tag);
      }
    });

    test('parses and orders four-segment versions', () {
      final v096 = _v('v0.9.6');
      final v0961 = _v('v0.9.6.1');
      final v0962 = _v('v0.9.6.2');
      final v097 = _v('v0.9.7');
      expect(v0961.revision, 1);
      expect(v0961.isPublished, isTrue);
      expect(v096, lessThan(v0961));
      expect(v0961, lessThan(v0962));
      expect(v0962, lessThan(v097));
    });
  });

  group('releaseTagsNewestFirst', () {
    const tags = [
      'v1.2.0',
      'v1.2.1-rs.3',
      'v1.2.1-pre.2',
      'v1.2.1-pre.10',
      'nightly',
      'v1.2.1-pre.2+4',
    ];

    test('orders by version, not by listing', () {
      expect(releaseTagsNewestFirst(tags), [
        'v1.2.1-pre.10',
        'v1.2.1-pre.2+4',
        'v1.2.1-pre.2',
        'v1.2.0',
      ]);
    });

    test('skips the -rs.N tags of the Concord preview', () {
      expect(releaseTagsNewestFirst(['v0.9.5-rs.3', 'v0.9.6-pre.1']), [
        'v0.9.6-pre.1',
      ]);
      expect(releaseTagsNewestFirst(['v0.9.5-rs.1', 'v0.9.4']), ['v0.9.4']);
      expect(releaseTagsNewestFirst(['v1.2.0-rs.1']), isEmpty);
    });
  });

  group('installedReleaseVersion', () {
    test('prefers the tag the build was made from', () {
      expect(
        installedReleaseVersion('1.2.0', builtTag: 'v1.2.0-pre.3+1').toString(),
        'v1.2.0-pre.3+1',
      );
    });

    test('falls back to the version name of an untagged build', () {
      expect(
        installedReleaseVersion('1.2.0', builtTag: '').toString(),
        'v1.2.0',
      );
    });

    test('a prerelease install is offered its release and a rebuild', () {
      final installed = installedReleaseVersion(
        '1.2.0',
        builtTag: 'v1.2.0-pre.3',
      );
      expect(_v('v1.2.0'), greaterThan(installed));
      expect(_v('v1.2.0-pre.3+1'), greaterThan(installed));
      expect(_v('v1.2.0-pre.2'), lessThan(installed));
    });
  });

  group('installedVersionLabel', () {
    test('names a prerelease by the tag it was built from', () {
      expect(
        installedVersionLabel('1.2.0', builtTag: 'v1.2.0-pre.3+1'),
        'v1.2.0-pre.3+1',
      );
    });

    test('names an untagged build by its version name', () {
      expect(installedVersionLabel('1.2.0', builtTag: ''), 'v1.2.0');
    });
  });

  test('the update card names a prerelease by its tag, as About does', () {
    expect(
      installedVersionName('0.9.4', builtTag: 'v0.9.4-pre.2+1'),
      '0.9.4-pre.2+1',
    );
    expect(installedVersionName('0.9.4', builtTag: ''), '0.9.4');
  });

  group('iOS beta release tag', () {
    test('defaults to v0.0.1Beta on iOS and keeps v0.9.6.1 elsewhere', () {
      expect(defaultReleaseTagFor(isIOS: true), 'v0.0.1Beta');
      expect(defaultReleaseTagFor(isIOS: false), 'v0.9.6.1');
    });

    test('preserves v0.0.1Beta verbatim in installed labels', () {
      expect(
        installedVersionLabel('0.0.1', builtTag: 'v0.0.1Beta'),
        'v0.0.1Beta',
      );
      expect(
        installedVersionName('0.0.1', builtTag: 'v0.0.1Beta'),
        '0.0.1Beta',
      );
      expect(
        installedReleaseVersion('0.0.1', builtTag: 'v0.0.1Beta').toString(),
        'v0.0.1',
      );
    });
  });
}
