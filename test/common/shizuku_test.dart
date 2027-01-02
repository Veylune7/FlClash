import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/common/shizuku.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/config/shizuku_keep_alive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/preferences.dart';
import '../helpers/test_app.dart';

void main() {
  group('ShizukuEnvironment', () {
    test('maps connection states and 4 readback status labels', () {
      final cases =
          <(Object?, ShizukuConnectionState, String, String, String, bool)>[
            (
              'notInstalled',
              ShizukuConnectionState.notInstalled,
              '未安装',
              '未安装',
              '未授权',
              false,
            ),
            (
              'notRunning',
              ShizukuConnectionState.notRunning,
              '未运行',
              '未运行',
              '未授权',
              false,
            ),
            (
              'unauthorized',
              ShizukuConnectionState.unauthorized,
              '未授权',
              '已运行',
              '未授权',
              false,
            ),
            (
              'ready',
              ShizukuConnectionState.ready,
              '已就绪',
              '已运行',
              '已授权',
              true,
            ),
            (
              'unknown_state',
              ShizukuConnectionState.notInstalled,
              '未安装',
              '未安装',
              '未授权',
              false,
            ),
            (
              null,
              ShizukuConnectionState.notInstalled,
              '未安装',
              '未安装',
              '未授权',
              false,
            ),
          ];

      for (final (
            rawState,
            expectedState,
            expectedLabel,
            expectedRunning,
            expectedPerm,
            expectedReady,
          )
          in cases) {
        final env = ShizukuEnvironment.fromMap(<Object?, Object?>{
          'state': rawState,
          'installed': rawState != 'notInstalled' && rawState != null,
          'binderAlive': rawState == 'unauthorized' || rawState == 'ready',
          'permissionGranted': rawState == 'ready',
          'shizukuUid': rawState == 'ready' ? 2000 : -1,
          'shizukuVersion': rawState == 'ready' ? 13 : -1,
          'packageName': 'com.follow.clash.fork',
          'isIgnoringBatteryOptimizations': true,
          'manufacturer': 'vivo',
          'brand': 'iQOO',
          'model': 'iQOO Neo10',
          'sdkInt': 35,
        });

        expect(env.state, expectedState, reason: '$rawState');
        expect(env.stateLabel, expectedLabel, reason: '$rawState');
        expect(env.runningStatusLabel, expectedRunning, reason: '$rawState');
        expect(env.permissionStatusLabel, expectedPerm, reason: '$rawState');
        expect(env.isReady, expectedReady, reason: '$rawState');
        expect(env.isVivoOrIqoo, isTrue);
        expect(env.packageName, 'com.follow.clash.fork');
        expect(env.isIgnoringBatteryOptimizations, isTrue);
        if (expectedReady) {
          expect(env.versionStatusLabel, 'v13（UID 2000）');
        } else {
          expect(env.versionStatusLabel, '未知');
        }
      }
    });

    test('returns false for isVivoOrIqoo on non-vivo devices', () {
      final env = ShizukuEnvironment.fromMap(const <Object?, Object?>{
        'state': 'ready',
        'shizukuVersion': 13,
        'manufacturer': 'Google',
        'brand': 'google',
        'model': 'Pixel 9',
      });
      expect(env.isVivoOrIqoo, isFalse);
      expect(env.shizukuUid, -1);
      expect(env.versionStatusLabel, 'v13');
    });
  });

  group('KeepAliveReport & service status label', () {
    test('counts 4/4 verified items and formats verified service status', () {
      final report = KeepAliveReport.fromMap(const <Object?, Object?>{
        'ok': true,
        'error': '',
        'uid': 2000,
        'packageName': 'com.follow.clash.fork',
        'items': <Object?>[
          <Object?, Object?>{
            'id': 'deviceidle',
            'applied': true,
            'verified': true,
            'rawValue': '已加入白名单',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'runInBackground',
            'applied': true,
            'verified': true,
            'rawValue': 'allow',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'runAnyInBackground',
            'applied': true,
            'verified': true,
            'rawValue': 'allow',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'standbyBucket',
            'applied': true,
            'verified': true,
            'rawValue': 'active (10)',
            'error': '',
          },
        ],
        'environment': <Object?, Object?>{
          'state': 'ready',
          'installed': true,
          'binderAlive': true,
          'permissionGranted': true,
          'shizukuUid': 2000,
          'shizukuVersion': 13,
        },
      });

      expect(report.ok, isTrue);
      expect(report.uid, 2000);
      expect(report.totalCount, 4);
      expect(report.verifiedCount, 4);
      expect(report.unknownCount, 0);
      expect(report.allVerified, isTrue);
      expect(report.summaryLabel, '全部生效（4/4）');
      expect(
        report.itemOf(KeepAliveItemId.standbyBucket)?.rawValue,
        'active (10)',
      );
      expect(
        keepAliveServiceStatusLabel(report.environment!, report),
        '已验证（UID 2000 · 4/4 项生效）',
      );
      expect(
        keepAliveServiceStatusLabel(report.environment!, null),
        '就绪（按需拉起，用完即退出）',
      );
    });

    test('filters unknown item ids and reports partial status', () {
      final report = KeepAliveReport.fromMap(const <Object?, Object?>{
        'ok': true,
        'error': '',
        'uid': 2000,
        'packageName': 'com.follow.clash.fork',
        'items': <Object?>[
          <Object?, Object?>{
            'id': 'deviceidle',
            'applied': true,
            'verified': true,
            'rawValue': '已加入白名单',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'runInBackground',
            'applied': true,
            'verified': true,
            'rawValue': 'allow',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'runAnyInBackground',
            'applied': false,
            'verified': false,
            'rawValue': 'ignore',
            'error': '退出码 1',
          },
          <Object?, Object?>{
            'id': 'standbyBucket',
            'applied': true,
            'verified': false,
            'rawValue': 'rare (40)',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'future_item',
            'applied': true,
            'verified': true,
            'rawValue': 'ok',
            'error': '',
          },
        ],
      });

      expect(report.items.length, 4);
      expect(report.verifiedCount, 2);
      expect(report.unknownCount, 0);
      expect(report.allVerified, isFalse);
      expect(report.summaryLabel, '部分生效（2/4）');
      expect(
        report.itemOf(KeepAliveItemId.runAnyInBackground)?.error,
        '退出码 1',
      );
    });

    test('surfaces unknown items when output was truncated', () {
      final report = KeepAliveReport.fromMap(const <Object?, Object?>{
        'ok': true,
        'error': '',
        'uid': 2000,
        'packageName': 'com.follow.clash.fork',
        'items': <Object?>[
          <Object?, Object?>{
            'id': 'deviceidle',
            'applied': true,
            'verified': false,
            'unknown': true,
            'rawValue': '未知',
            'error': '白名单输出过长被截断，无法确认',
          },
          <Object?, Object?>{
            'id': 'runInBackground',
            'applied': true,
            'verified': true,
            'rawValue': 'allow',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'runAnyInBackground',
            'applied': true,
            'verified': true,
            'rawValue': 'allow',
            'error': '',
          },
          <Object?, Object?>{
            'id': 'standbyBucket',
            'applied': true,
            'verified': true,
            'rawValue': 'active (10)',
            'error': '',
          },
        ],
      });

      final idle = report.itemOf(KeepAliveItemId.deviceidle)!;
      expect(idle.verified, isFalse);
      expect(idle.unknown, isTrue);
      expect(idle.rawValue, '未知');
      expect(report.verifiedCount, 3);
      expect(report.unknownCount, 1);
      expect(report.allVerified, isFalse);
      expect(report.summaryLabel, '部分生效（3/4，含 1 项未知）');
    });

    test('degrades cleanly when unauthorized or stopped', () {
      final report = KeepAliveReport.fromMap(const <Object?, Object?>{
        'ok': false,
        'error': 'Shizuku 未授权或授权已被撤销，请重新授权',
        'uid': -1,
        'packageName': 'com.follow.clash.fork',
        'items': <Object?>[],
        'environment': <Object?, Object?>{
          'state': 'unauthorized',
          'installed': true,
          'binderAlive': true,
          'permissionGranted': false,
        },
      });

      expect(report.ok, isFalse);
      expect(report.verifiedCount, 0);
      expect(report.allVerified, isFalse);
      expect(
        keepAliveServiceStatusLabel(report.environment!, report),
        '未授权（授权后按需拉起）',
      );
    });
  });

  group('ShizukuPermissionResult, SettingsJumpResult & toggle persistence', () {
    test('parses permission and settings jump fallback payloads', () {
      final perm = ShizukuPermissionResult.fromMap(const <Object?, Object?>{
        'granted': false,
        'error': '等待 Shizuku 授权超时',
        'environment': <Object?, Object?>{'state': 'unauthorized'},
      });
      expect(perm.granted, isFalse);
      expect(perm.error, '等待 Shizuku 授权超时');
      expect(perm.environment?.state, ShizukuConnectionState.unauthorized);

      final jump = SettingsJumpResult.fromMap(const <Object?, Object?>{
        'opened': true,
        'fallback': true,
        'message': '当前 OriginOS 版本限制直达耗电页，已回退打开应用详情',
      });
      expect(jump.opened, isTrue);
      expect(jump.fallback, isTrue);
      expect(jump.message, contains('回退打开应用详情'));
    });

    test('persists Shizuku keep-alive toggle in SharedPreferences', () async {
      await mockPreferences();

      expect(await preferences.getShizukuKeepAliveEnabled(), isFalse);
      await preferences.setShizukuKeepAliveEnabled(true);
      expect(await preferences.getShizukuKeepAliveEnabled(), isTrue);
      await preferences.setShizukuKeepAliveEnabled(false);
      expect(await preferences.getShizukuKeepAliveEnabled(), isFalse);
    });

    testWidgets('ShizukuKeepAliveEntryItem shows title only without subtitle', (
      tester,
    ) async {
      const view = Size(500, 800);
      setTestView(tester, view);
      await tester.pumpWidget(
        TestApp(
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => view),
            appSettingProvider.overrideWithBuild(
              (_, _) => const AppSettingProps(),
            ),
          ],
          child: const HostScaffold(body: ShizukuKeepAliveEntryItem()),
        ),
      );
      await tester.pumpAndSettle();

      final texts = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(ShizukuKeepAliveEntryItem),
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data)
          .toList();
      expect(texts, ['Shizuku 后台保活']);
    });
  });
}
