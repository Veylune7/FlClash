import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/speed_test.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/speed_test/speed_test_gauge.dart';
import 'package:fl_clash/views/speed_test/speed_test_page.dart';
import 'package:fl_clash/views/speed_test/speed_test_sheets.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

const _view = Size(500, 1200);

void main() {
  late CoreMocks mocks;
  late Directory tempDir;

  setUp(() async {
    mocks = coreMocks();
    tempDir = await Directory.systemTemp.createTemp('flclash_speed_test_');
    AppPath.supportDirectory = () async => tempDir;
    AppPath.temporaryDirectory = () async => tempDir;
    AppPath.cacheDirectory = () async => tempDir;
    AppPath.downloadDirectory = () async => tempDir;
    await appPath.rebind();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = _view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TestApp(
        overrides: [
          viewSizeProvider.overrideWithBuild((_, _) => _view),
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(),
          ),
          groupsProvider.overrideWithBuild((_, _) => const <Group>[]),
          coreHandlerProvider.overrideWithValue(mocks.controller),
        ],
        child: HostScaffold(body: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('speed test models, gauge math, billing and 14-day pruning', () {
    expect(
      SpeedTestProvider.values.map((p) => p.id),
      ['cloudflare', 'apple', 'speedtest'],
    );
    expect(speedTestDurations, [5, 10, 15, 20]);
    expect(speedTestStreamOptions, [1, 4, 8]);
    expect(
      SpeedTestFuse.values,
      [SpeedTestFuse.mb500, SpeedTestFuse.gb1, SpeedTestFuse.gb2],
    );
    expect(
      defaultSpeedTestFuseFor(isHighMultiplier: false),
      SpeedTestFuse.mb500,
    );
    expect(
      defaultSpeedTestFuseFor(isHighMultiplier: true),
      SpeedTestFuse.mb500,
    );
    expect(SpeedTestFuse.parse('mb50'), SpeedTestFuse.mb500);
    expect(SpeedTestFuse.parse('mb200'), SpeedTestFuse.mb500);
    expect(SpeedTestFuse.parse('gb2'), SpeedTestFuse.gb2);
    expect(
      formatTransferBytes(billedTrafficBytes(25 * 1024 * 1024, 25)),
      '625 MB',
    );
    expect(
      formatTransferBytes(billedTrafficBytes(SpeedTestFuse.mb500.bytes, 25)),
      '12.21 GB',
    );

    expect(speedGaugeFraction(0), 0);
    expect(speedGaugeFraction(100), closeTo(0.5, 0.001));
    expect(speedGaugeFraction(1500), 1);
    expect(formatSpeedValue(1250), '1.25');
    expect(formatSpeedUnit(1250), 'Gbps');
    expect(formatSpeedMbps(84.2), '84.2 Mbps');

    expect(
      validateCustomSpeedTestUrl('https://speed.cloudflare.com/__down?bytes=1'),
      isNull,
    );
    expect(validateCustomSpeedTestUrl('http://example.com/a'), isNotNull);
    expect(
      validateCustomSpeedTestUrl('https://u:p@example.com/a'),
      isNotNull,
    );
    expect(validateCustomSpeedTestUrl('https://127.0.0.1/a'), isNotNull);
    expect(validateCustomSpeedTestUrl('https://192.168.1.1/a'), isNotNull);
    expect(
      validateCustomSpeedTestUrl('https://169.254.169.254/latest/meta-data'),
      isNotNull,
    );
    expect(validateCustomSpeedTestUrl('https://localhost/a'), isNotNull);
    expect(validateCustomSpeedTestUrl('https://[::1]/a'), isNotNull);

    final now = DateTime(2026, 12, 29);
    final fresh = SpeedTestRecord(
      time: now.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
      proxy: 'HK-01',
      provider: SpeedTestProvider.cloudflare,
      downloadMbps: 120,
      uploadMbps: 40,
    );
    final stale = SpeedTestRecord(
      time: now.subtract(const Duration(days: 20)).millisecondsSinceEpoch,
      proxy: 'OLD',
      provider: SpeedTestProvider.apple,
      downloadMbps: 10,
    );
    final pruned = pruneSpeedTestRecords([stale, fresh], now: now);
    expect(pruned.map((r) => r.proxy), ['HK-01']);

    const settings = SpeedTestSettings(
      provider: SpeedTestProvider.speedtest,
      durationSec: 15,
      streams: 8,
      fuse: SpeedTestFuse.gb2,
      includeUpload: false,
      pinnedServer: SpeedTestServerNode(
        host: 'speed.tokyo.jp:8080',
        name: 'Tokyo',
        cc: 'JP',
        sponsor: 'ISP',
      ),
    );
    final roundTrip = SpeedTestSettings.fromJson(settings.toJson());
    expect(roundTrip.provider, SpeedTestProvider.speedtest);
    expect(roundTrip.durationSec, 15);
    expect(roundTrip.streams, 8);
    expect(roundTrip.fuse, SpeedTestFuse.gb2);
    expect(roundTrip.includeUpload, isFalse);
    expect(roundTrip.pinnedServer?.displayLabel, 'ISP · Tokyo (JP)');
  });

  testWidgets(
    'SpeedTestPage streams latency, download and upload and cancels cleanly on done',
    (tester) async {
      final calls =
          <
            ({
              String proxy,
              String? provider,
              int? maxBytes,
              int? durationMs,
              int? streams,
              bool? includeUpload,
            })
          >[];
      var cancelledCount = 0;
      final controller = StreamController<SpeedTestEvent>(
        onCancel: () => cancelledCount++,
      );
      addTearDown(() async {
        if (!controller.isClosed) {
          await controller.close();
        }
      });

      when(
        () => mocks.api.speedTest(
          any(),
          provider: any(named: 'provider'),
          urls: any(named: 'urls'),
          serverHost: any(named: 'serverHost'),
          serverName: any(named: 'serverName'),
          maxBytes: any(named: 'maxBytes'),
          durationMs: any(named: 'durationMs'),
          connectTimeoutMs: any(named: 'connectTimeoutMs'),
          stallTimeoutMs: any(named: 'stallTimeoutMs'),
          streams: any(named: 'streams'),
          includeUpload: any(named: 'includeUpload'),
        ),
      ).thenAnswer((invocation) {
        calls.add((
          proxy: invocation.positionalArguments[0] as String,
          provider: invocation.namedArguments[#provider] as String?,
          maxBytes: invocation.namedArguments[#maxBytes] as int?,
          durationMs: invocation.namedArguments[#durationMs] as int?,
          streams: invocation.namedArguments[#streams] as int?,
          includeUpload: invocation.namedArguments[#includeUpload] as bool?,
        ));
        return controller.stream;
      });

      await pumpPage(tester, const SpeedTestPage(initialProxy: 'Tokyo-01'));

      expect(calls, isEmpty);
      expect(find.text('开始测速'), findsOneWidget);
      expect(find.text('Tokyo-01'), findsOneWidget);

      await tester.tap(find.text('开始测速'));
      await tester.pump();

      expect(calls, hasLength(1));
      expect(calls.first.proxy, 'Tokyo-01');
      expect(calls.first.provider, 'cloudflare');
      expect(calls.first.durationMs, 10000);
      expect(calls.first.streams, 4);
      expect(calls.first.maxBytes, SpeedTestFuse.mb500.bytes);
      expect(calls.first.includeUpload, isTrue);

      controller.add(
        const SpeedTestEvent(
          phase: 'latency',
          progress: 0.5,
          bytes: 0,
          totalBytes: 500 * 1024 * 1024,
          elapsedMs: 500,
          latencyMs: 28.0,
          jitterMs: 2.3,
          instantMbps: 0,
          averageMbps: 0,
          server: 'speed.cloudflare.com (NRT)',
          chains: ['Tokyo-01'],
          done: false,
        ),
      );
      await tester.pump();
      expect(find.textContaining('28'), findsWidgets);

      controller.add(
        const SpeedTestEvent(
          phase: 'downloading',
          progress: 0.5,
          bytes: 40 * 1024 * 1024,
          totalBytes: 500 * 1024 * 1024,
          elapsedMs: 5000,
          latencyMs: 28.0,
          jitterMs: 2.3,
          instantMbps: 180.0,
          averageMbps: 172.0,
          peakMbps: 185.0,
          downloadMbps: 172.0,
          server: 'speed.cloudflare.com (NRT)',
          httpStatus: 200,
          chains: ['Tokyo-01'],
          done: false,
        ),
      );
      await tester.pump();
      expect(find.text('180'), findsWidgets);

      controller.add(
        const SpeedTestEvent(
          phase: 'completed',
          progress: 1.0,
          bytes: 120 * 1024 * 1024,
          totalBytes: 500 * 1024 * 1024,
          elapsedMs: 10000,
          latencyMs: 28.0,
          jitterMs: 2.3,
          instantMbps: 172.0,
          averageMbps: 172.0,
          peakMbps: 185.0,
          downloadMbps: 172.0,
          uploadMbps: 64.5,
          server: 'speed.cloudflare.com (NRT)',
          httpStatus: 200,
          chains: ['Tokyo-01'],
          done: true,
          endReason: 'completed',
        ),
      );
      await tester.pumpAndSettle();

      expect(cancelledCount, 1);
      expect(find.text('测速完成'), findsOneWidget);
      expect(find.text('重新测速'), findsOneWidget);
    },
  );

  testWidgets(
    'high multiplier node drops fuse to 500MB, allows cycling to 1GB and confirms',
    (tester) async {
      final maxBytesSent = <int?>[];
      when(
        () => mocks.api.speedTest(
          any(),
          provider: any(named: 'provider'),
          urls: any(named: 'urls'),
          serverHost: any(named: 'serverHost'),
          serverName: any(named: 'serverName'),
          maxBytes: any(named: 'maxBytes'),
          durationMs: any(named: 'durationMs'),
          connectTimeoutMs: any(named: 'connectTimeoutMs'),
          stallTimeoutMs: any(named: 'stallTimeoutMs'),
          streams: any(named: 'streams'),
          includeUpload: any(named: 'includeUpload'),
        ),
      ).thenAnswer((invocation) {
        maxBytesSent.add(invocation.namedArguments[#maxBytes] as int?);
        return const Stream<SpeedTestEvent>.empty();
      });

      await pumpPage(tester, const SpeedTestPage(initialProxy: '专线 25x'));

      expect(maxBytesSent, isEmpty);
      expect(find.textContaining('字节保险丝 500 MB'), findsOneWidget);
      expect(find.textContaining('12.21 GB'), findsOneWidget);

      await tester.tap(find.textContaining('字节保险丝 500 MB'));
      await tester.pumpAndSettle();
      expect(find.textContaining('字节保险丝 1 GB'), findsOneWidget);

      await tester.tap(find.text('开始测速'));
      await tester.pumpAndSettle();
      expect(find.text('高倍率节点测速确认'), findsOneWidget);
      expect(maxBytesSent, isEmpty);

      await tester.tap(find.text('继续测速'));
      await tester.pumpAndSettle();
      expect(maxBytesSent, [SpeedTestFuse.gb1.bytes]);
    },
  );

  test('gauge arc gradient keeps round caps away from the 0/2pi seam', () {
    const startColor = Color(0xFFAA3344);
    const endColor = Color(0xFFFF4466);
    final gradient = buildSpeedGaugeArcGradient(
      startColor: startColor,
      endColor: endColor,
    );
    final rotation = gradient.transform! as GradientRotation;
    expect(rotation.radians, closeTo(math.pi * 0.5, 1e-9));
    expect(gradient.startAngle, closeTo(math.pi * 0.25, 1e-9));
    expect(gradient.endAngle, closeTo(math.pi * 1.75, 1e-9));

    const capProtrusion = 0.2;
    final startCapLocal =
        (speedGaugeStartAngle - capProtrusion - rotation.radians) %
        (math.pi * 2);
    final endCapLocal =
        (speedGaugeStartAngle +
            speedGaugeSweepAngle +
            capProtrusion -
            rotation.radians) %
        (math.pi * 2);
    expect(startCapLocal, greaterThan(0));
    expect(startCapLocal, lessThan(gradient.startAngle));
    expect(endCapLocal, greaterThan(gradient.endAngle));
    expect(endCapLocal, lessThan(math.pi * 2));
  });

  testWidgets('SpeedTestEntryItem shows title only without subtitle', (
    tester,
  ) async {
    await pumpPage(tester, const SpeedTestEntryItem());
    final texts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(SpeedTestEntryItem),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .toList();
    expect(texts, ['网络测速']);
  });

  test('GaugeScaleLabelCache lays out once and reuses painters across frames', () {
    final cache = GaugeScaleLabelCache();
    addTearDown(cache.dispose);
    const style = TextStyle(fontSize: 10, color: Color(0xFF888888));
    const passed = Color(0xFF111111);
    const scaler = TextScaler.noScaling;

    cache.ensure(style: style, passedColor: passed, textScaler: scaler);
    expect(cache.buildCount, 1);
    expect(cache.normal, hasLength(speedTestGaugeMarks.length));
    expect(cache.passed, hasLength(speedTestGaugeMarks.length));
    final firstNormal = cache.normal.first;

    cache.ensure(style: style, passedColor: passed, textScaler: scaler);
    expect(cache.buildCount, 1);
    expect(cache.normal.first, same(firstNormal));

    cache.ensure(
      style: style,
      passedColor: const Color(0xFF222222),
      textScaler: scaler,
    );
    expect(cache.buildCount, 2);
  });

  testWidgets(
    'popping SpeedTestPage cancels active subscription immediately on pop start and wraps gauge in RepaintBoundary',
    (tester) async {
      var cancelledCount = 0;
      final controller = StreamController<SpeedTestEvent>(
        onCancel: () => cancelledCount++,
      );
      addTearDown(() async {
        if (!controller.isClosed) {
          await controller.close();
        }
      });

      when(
        () => mocks.api.speedTest(
          any(),
          provider: any(named: 'provider'),
          urls: any(named: 'urls'),
          serverHost: any(named: 'serverHost'),
          serverName: any(named: 'serverName'),
          maxBytes: any(named: 'maxBytes'),
          durationMs: any(named: 'durationMs'),
          connectTimeoutMs: any(named: 'connectTimeoutMs'),
          stallTimeoutMs: any(named: 'stallTimeoutMs'),
          streams: any(named: 'streams'),
          includeUpload: any(named: 'includeUpload'),
        ),
      ).thenAnswer((_) => controller.stream);

      tester.view.physicalSize = _view;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      late BuildContext rootContext;
      await tester.pumpWidget(
        TestApp(
          liquidGlass: LiquidGlassQuality.standard,
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => _view),
            appSettingProvider.overrideWithBuild(
              (_, _) => const AppSettingProps(),
            ),
            groupsProvider.overrideWithBuild((_, _) => const <Group>[]),
            coreHandlerProvider.overrideWithValue(mocks.controller),
          ],
          child: Builder(
            builder: (context) {
              rootContext = context;
              return const Scaffold(title: '代理', body: SizedBox.shrink());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(
        Navigator.of(rootContext).push<void>(
          CardPageRoute<void>(
            builder: (_) => const SpeedTestPage(initialProxy: 'Tokyo-01'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(SpeedTestGauge),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('开始测速'));
      await tester.pump();
      expect(cancelledCount, 0);

      Navigator.of(tester.element(find.byType(SpeedTestPage))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(cancelledCount, 1);

      final barButtonGlass = TonalButtonTheme.glassOf(
        tester.element(find.text('代理')),
      );
      expect(barButtonGlass, isFalse);

      await tester.pumpAndSettle();
      expect(
        TonalButtonTheme.glassOf(tester.element(find.text('代理'))),
        isTrue,
      );
    },
  );

  testWidgets(
    'Speedtest settings rows get full rounded startAndEnd cards with aligned segments and last footer',
    (tester) async {
      tester.view.physicalSize = _view;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      late BuildContext sheetHost;
      await tester.pumpWidget(
        TestApp(
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => _view),
            appSettingProvider.overrideWithBuild(
              (_, _) => const AppSettingProps(),
            ),
            coreHandlerProvider.overrideWithValue(mocks.controller),
          ],
          child: HostScaffold(
            body: Builder(
              builder: (context) {
                sheetHost = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(
        showSpeedTestSettingsSheet(
          sheetHost,
          settings: const SpeedTestSettings(
            provider: SpeedTestProvider.speedtest,
            pinnedServer: SpeedTestServerNode(
              host: 'speed.tokyo.example:8080',
              name: 'Tokyo Metropolitan',
              cc: 'JP',
              sponsor: 'Example Fiber Backbone',
            ),
          ),
          proxy: 'Tokyo-01',
          api: mocks.api,
        ),
      );
      await tester.pumpAndSettle();

      final titleFinder = find.text('Speedtest 服务器');
      expect(titleFinder, findsOneWidget);
      expect(
        find.text('Example Fiber Backbone · Tokyo Metropolitan (JP)'),
        findsOneWidget,
      );
      final serverPos = tester.widget<ItemPositionProvider>(
        find
            .ancestor(
              of: titleFinder,
              matching: find.byType(ItemPositionProvider),
            )
            .first,
      );
      expect(serverPos.position, ItemPosition.startAndEnd);

      final subtitleWidget = tester.widget<EmojiText>(
        find.ancestor(
          of: find.text('Example Fiber Backbone · Tokyo Metropolitan (JP)'),
          matching: find.byType(EmojiText),
        ),
      );
      expect(subtitleWidget.maxLines, isNull);

      final uploadTitleFinder = find.text('同时测试上传速度');
      expect(uploadTitleFinder, findsOneWidget);
      final uploadPos = tester.widget<ItemPositionProvider>(
        find
            .ancestor(
              of: uploadTitleFinder,
              matching: find.byType(ItemPositionProvider),
            )
            .first,
      );
      expect(uploadPos.position, ItemPosition.startAndEnd);

      final segmentRect = tester.getRect(
        find.byType(SegmentedControl<SpeedTestProvider>),
      );
      final serverCardRect = tester.getRect(
        find
            .ancestor(of: titleFinder, matching: find.byType(DecorationListItem))
            .first,
      );
      expect(segmentRect.left, closeTo(serverCardRect.left, 1.0));
      expect(segmentRect.right, closeTo(serverCardRect.right, 1.0));

      final footerWidget = tester.widget<ListFooter>(find.byType(ListFooter));
      expect(footerWidget.last, isTrue);

      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    },
  );

  testWidgets('generateGroup assigns ItemPosition only to contiguous row runs', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        child: HostScaffold(
          body: generateGroup([
            const Padding(padding: EdgeInsets.all(4), child: Text('seg')),
            const ListItem(title: Text('solo')),
            const Padding(padding: EdgeInsets.all(4), child: Text('buttons')),
            const ListItem(title: Text('first')),
            const ListItem(title: Text('second')),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    ItemPosition positionOf(String text) => tester
        .widget<ItemPositionProvider>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(ItemPositionProvider),
              )
              .first,
        )
        .position;

    expect(positionOf('solo'), ItemPosition.startAndEnd);
    expect(positionOf('first'), ItemPosition.start);
    expect(positionOf('second'), ItemPosition.end);
  });
}
