import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_score.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/proxies/config_info_sheet.dart';
import 'package:fl_clash/views/proxies/connectivity_sheet.dart';
import 'package:fl_clash/views/proxies/inspect_sheet.dart';
import 'package:fl_clash/views/proxies/multiplier_badge.dart';
import 'package:fl_clash/views/proxies/purity_sheet.dart';
import 'package:fl_clash/views/proxies/speed_test_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/probe_dtos.dart';
import '../helpers/test_app.dart';

const _view = Size(500, 2400);

const _quality = IpQuality(
  ip: '203.0.113.7',
  type: IpType.residential,
  reports: [IpSourceReport(source: IpQualitySource.ipApiIs, vpn: false)],
  organization: 'Example Org',
  asn: 64500,
);

void main() {
  late CoreMocks mocks;

  setUp(() => mocks = coreMocks());

  Future<void> pumpSheet(WidgetTester tester, Widget sheet) async {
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
          coreHandlerProvider.overrideWithValue(mocks.controller),
          ipQualityProvider.overrideWith((_, _) => Future.value(_quality)),
        ],
        child: HostScaffold(body: sheet),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> values(WidgetTester tester) => [
    for (final row in tester.widgetList<ProxyInspectRow>(
      find.byType(ProxyInspectRow),
    ))
      row.value,
  ];

  testWidgets('the config sheet shows the share link and its QR code', (
    tester,
  ) async {
    when(
      () => mocks.api.proxyDefinition('Node'),
    ).thenAnswer((_) async => {'name': 'Node', 'type': 'ss'});
    when(
      () => mocks.api.encodeLinks(any()),
    ).thenAnswer((_) async => ['ss://home#Node']);
    await pumpSheet(tester, const ProxyConfigInfoSheet(proxyName: 'Node'));

    expect(values(tester), contains('ss://home#Node'));
    expect(
      tester.widget<QrCodeView>(find.byType(QrCodeView)).data,
      'ss://home#Node',
    );
  });

  testWidgets('a node without a share link still opens its YAML', (
    tester,
  ) async {
    when(
      () => mocks.api.proxyDefinition('Node'),
    ).thenAnswer((_) async => {'name': 'Node', 'type': 'tailscale'});
    when(() => mocks.api.encodeLinks(any())).thenAnswer((_) async => ['']);
    await pumpSheet(tester, const ProxyConfigInfoSheet(proxyName: 'Node'));

    final l10n = currentAppLocalizations;
    expect(values(tester), contains(l10n.preview));
    expect(values(tester), contains(l10n.proxyShareLinkUnavailable));
    expect(find.byType(QrCodeView), findsNothing);
  });

  testWidgets('a missing definition is said so', (tester) async {
    when(() => mocks.api.proxyDefinition('Node')).thenAnswer((_) async => null);
    await pumpSheet(tester, const ProxyConfigInfoSheet(proxyName: 'Node'));

    expect(
      values(tester),
      contains(currentAppLocalizations.proxyConfigUnavailable),
    );
  });

  testWidgets('the purity sheet scores the outbound IP of its node', (
    tester,
  ) async {
    final asked = <String>[];
    late List<String> urls;
    stubOutboundIp(mocks.api, (ask) async {
      asked.add(ask.proxy);
      urls = ask.urls;
      return outboundIpOf(
        url: 'http://ip-api.com/json?fields=status,query,countryCode',
        body: '{"status":"success","query":"203.0.113.7","countryCode":"JP"}',
        chains: const ['Node'],
      );
    });
    await pumpSheet(tester, const ProxyPuritySheet(proxyName: 'Node'));

    expect(asked, ['Node']);
    expect(
      urls.first,
      'http://ip-api.com/json?fields=status,query,countryCode',
    );
    expect(urls.last, 'https://www.cloudflare.com/cdn-cgi/trace');
    expect(
      values(tester),
      containsAll(['203.0.113.7', 'ip-api.com · JP', 'Example Org', 'AS64500']),
    );
    expect(
      tester.widget<IpScoreDial>(find.byType(IpScoreDial)).quality,
      _quality,
    );
  });

  testWidgets('the purity sheet falls back to cloudflare trace and shows chains', (
    tester,
  ) async {
    stubOutboundIp(
      mocks.api,
      (_) async => outboundIpOf(
        url: 'https://www.cloudflare.com/cdn-cgi/trace',
        body: 'ip=203.0.113.7\nloc=JP\n',
        chains: const ['Exit', 'Relay'],
      ),
    );
    await pumpSheet(tester, const ProxyPuritySheet(proxyName: 'Relay'));

    expect(
      values(tester),
      containsAll([
        '203.0.113.7',
        'www.cloudflare.com · JP',
        'Relay → Exit',
      ]),
    );
  });

  testWidgets('the purity sheet rejects a direct answer for a proxy node', (
    tester,
  ) async {
    stubOutboundIp(
      mocks.api,
      (_) async => outboundIpOf(
        url: 'http://ip-api.com/json?fields=status,query,countryCode',
        body: '{"status":"success","query":"203.0.113.7","countryCode":"CN"}',
        chains: const [directOutbound],
      ),
    );
    await pumpSheet(tester, const ProxyPuritySheet(proxyName: 'Node'));

    expect(
      values(tester),
      contains(currentAppLocalizations.proxyOutboundIpFailed),
    );
    expect(find.byType(IpScoreDial), findsNothing);
  });

  testWidgets('the purity sheet says when no outbound IP came back', (
    tester,
  ) async {
    stubOutboundIp(
      mocks.api,
      (_) async => outboundIpOf(error: probeErrorTimeout),
    );
    await pumpSheet(tester, const ProxyPuritySheet(proxyName: 'Node'));

    expect(values(tester), contains(currentAppLocalizations.timeout));
    expect(find.byType(IpScoreDial), findsNothing);
  });

  test('parsePurityOutboundIp handles ip-api status and rejects invalid JSON', () {
    final ok = parsePurityOutboundIp(
      const OutboundIpResult(
        url: 'http://ip-api.com/json?fields=status,query,countryCode',
        body: '{"status":"success","query":"198.51.100.9","countryCode":"US"}',
        chains: ['Node'],
      ),
      proxyName: 'Node',
    );
    expect(ok, const IpInfo(ip: '198.51.100.9', countryCode: 'US'));

    final failedStatus = parsePurityOutboundIp(
      const OutboundIpResult(
        url: 'http://ip-api.com/json?fields=status,query,countryCode',
        body: '{"status":"fail","query":"198.51.100.9"}',
        chains: ['Node'],
      ),
      proxyName: 'Node',
    );
    expect(failedStatus, isNull);

    final directChain = parsePurityOutboundIp(
      const OutboundIpResult(
        url: 'http://ip-api.com/json?fields=status,query,countryCode',
        body: '{"status":"success","query":"198.51.100.9","countryCode":"US"}',
        chains: [directOutbound],
      ),
      proxyName: 'Node',
    );
    expect(directChain, isNull);
  });

  testWidgets('the connectivity sheet checks every service through its node', (
    tester,
  ) async {
    final asked = <String>[];
    final proxies = <String>{};
    stubCheckServices(mocks.api, (sweep) async {
      proxies.add(sweep.proxy);
      asked.addAll(sweep.names);
      if (sweep.names.single == 'github') throw StateError('closed');
      return [serviceItem(sweep.names.single, region: 'jp', delay: 120)];
    });
    await pumpSheet(tester, const ProxyConnectivitySheet(proxyName: 'Node'));

    final l10n = currentAppLocalizations;
    expect(proxies, {'Node'});
    expect(asked, unorderedEquals(ServiceTarget.values.map((t) => t.id)));
    final shown = values(tester);
    expect(shown[1], '${l10n.serviceAvailable} · JP · 120 ms');
    expect(shown[2], l10n.serviceFailed);
    expect(shown, hasLength(ServiceTarget.values.length + 1));
  });

  Future<void> choose<T>(WidgetTester tester, T value) async {
    tester
        .widget<SegmentedControl<T>>(find.byType(SegmentedControl<T>))
        .onChanged(value);
    await tester.pumpAndSettle();
  }

  test('speed test providers, fuse defaults and progress', () {
    expect(
      SpeedTestProvider.values.map((p) => p.id),
      ['cloudflare', 'apple', 'speedtest'],
    );
    expect(
      SpeedTestDuration.values.map((d) => d.ms),
      [5000, 8000, 15000],
    );
    expect(SpeedTestStreams.values.map((s) => s.count), [1, 4]);
    expect(defaultSpeedTestFuseFor(null), SpeedTestFuse.mb200);
    expect(
      defaultSpeedTestFuseFor(parseProxyMultiplier('香港 2x')),
      SpeedTestFuse.mb200,
    );
    expect(
      defaultSpeedTestFuseFor(parseProxyMultiplier('香港 10x')),
      SpeedTestFuse.mb50,
    );

    final mult25 = parseProxyMultiplier('香港 25x');
    expect(
      formatTransferBytes(billedTrafficBytes(25 * 1024 * 1024, mult25)),
      '625 MB',
    );
    expect(
      formatTransferBytes(billedTrafficBytes(SpeedTestFuse.mb50.bytes, mult25)),
      '1.22 GB',
    );

    expect(formatSpeedMbps(0), '0.0 Mbps');
    expect(formatSpeedMbps(42.34), '42.3 Mbps');
    expect(formatSpeedMbps(128.6), '129 Mbps');
    expect(formatSpeedBytesPerSec(80), '10.0 MB/s');
    expect(formatTransferBytes(512 * 1024), '512 KB');
    expect(
      speedTestProgressOf(
        const SpeedTestEvent(
          phase: 'downloading',
          bytes: 10 * 1024 * 1024,
          totalBytes: 200 * 1024 * 1024,
          elapsedMs: 4000,
          instantMbps: 20,
          averageMbps: 20,
          done: false,
        ),
        duration: SpeedTestDuration.s8,
        fuse: SpeedTestFuse.mb200,
      ),
      closeTo(0.5, 0.001),
    );
  });

  testWidgets(
    'speed test sheet defaults to Cloudflare 8s 4-stream 200MB and handles events',
    (tester) async {
      final calls =
          <
            ({
              String proxy,
              String provider,
              int? maxBytes,
              int? durationMs,
              int? streams,
            })
          >[];
      final controllers = <StreamController<SpeedTestEvent>>[];
      var cancelledCount = 0;
      addTearDown(() async {
        for (final controller in controllers) {
          if (!controller.isClosed) {
            await controller.close();
          }
        }
      });

      when(
        () => mocks.api.speedTest(
          any(),
          provider: any(named: 'provider'),
          maxBytes: any(named: 'maxBytes'),
          durationMs: any(named: 'durationMs'),
          connectTimeoutMs: any(named: 'connectTimeoutMs'),
          stallTimeoutMs: any(named: 'stallTimeoutMs'),
          streams: any(named: 'streams'),
        ),
      ).thenAnswer((invocation) {
        calls.add((
          proxy: invocation.positionalArguments[0] as String,
          provider: invocation.namedArguments[#provider] as String,
          maxBytes: invocation.namedArguments[#maxBytes] as int?,
          durationMs: invocation.namedArguments[#durationMs] as int?,
          streams: invocation.namedArguments[#streams] as int?,
        ));
        final controller = StreamController<SpeedTestEvent>(
          onCancel: () => cancelledCount++,
        );
        controllers.add(controller);
        return controller.stream;
      });

      await pumpSheet(tester, const ProxySpeedTestSheet(proxyName: 'Node'));

      expect(calls, isEmpty);
      expect(find.text('开始测速'), findsOneWidget);

      await tester.tap(find.text('开始测速'));
      await tester.pump();

      expect(calls, hasLength(1));
      expect(calls.first.proxy, 'Node');
      expect(calls.first.provider, 'cloudflare');
      expect(calls.first.maxBytes, SpeedTestFuse.mb200.bytes);
      expect(calls.first.durationMs, 8000);
      expect(calls.first.streams, 4);

      controllers.first.add(
        const SpeedTestEvent(
          phase: 'downloading',
          bytes: 40 * 1024 * 1024,
          totalBytes: 200 * 1024 * 1024,
          elapsedMs: 2000,
          ttfbMs: 85,
          instantMbps: 168.0,
          averageMbps: 160.0,
          peakMbps: 168.0,
          url: 'https://speed.cloudflare.com/__down?bytes=26214400',
          server: 'speed.cloudflare.com',
          httpStatus: 200,
          chains: ['Node'],
          done: false,
        ),
      );
      await tester.pump();

      expect(find.text('168 Mbps'), findsWidgets);
      expect(values(tester), contains('85 ms'));
      expect(
        values(tester),
        contains('Cloudflare · speed.cloudflare.com（HTTP 200）'),
      );

      controllers.first.add(
        const SpeedTestEvent(
          phase: 'completed',
          bytes: 160 * 1024 * 1024,
          totalBytes: 200 * 1024 * 1024,
          elapsedMs: 8000,
          ttfbMs: 85,
          instantMbps: 160.0,
          averageMbps: 164.0,
          peakMbps: 168.0,
          url: 'https://speed.cloudflare.com/__down?bytes=26214400',
          server: 'speed.cloudflare.com',
          httpStatus: 200,
          chains: ['Node'],
          done: true,
          endReason: 'durationLimit',
        ),
      );
      await controllers.first.close();
      await tester.pumpAndSettle();

      expect(find.text('测速完成'), findsOneWidget);

      expect(
        values(tester),
        contains('Cloudflare · speed.cloudflare.com（HTTP 200）'),
      );

      await choose(tester, SpeedTestProvider.speedtest);
      await choose(tester, SpeedTestDuration.s15);
      await choose(tester, SpeedTestStreams.single);
      expect(calls, hasLength(1));
      await tester.tap(find.text('开始测速'));
      await tester.pump();

      expect(calls, hasLength(2));
      expect(calls.last.provider, 'speedtest');
      expect(calls.last.durationMs, 15000);
      expect(calls.last.streams, 1);

      await tester.tap(find.text('取消测速'));
      await tester.pump();
      expect(cancelledCount, 2);
      expect(find.text('已取消'), findsOneWidget);
    },
  );

  testWidgets(
    'high multiplier node defaults fuse to 50MB, allows manual 200MB and confirms',
    (tester) async {
      final maxBytesSent = <int?>[];
      when(
        () => mocks.api.speedTest(
          any(),
          provider: any(named: 'provider'),
          maxBytes: any(named: 'maxBytes'),
          durationMs: any(named: 'durationMs'),
          connectTimeoutMs: any(named: 'connectTimeoutMs'),
          stallTimeoutMs: any(named: 'stallTimeoutMs'),
          streams: any(named: 'streams'),
        ),
      ).thenAnswer((invocation) {
        maxBytesSent.add(invocation.namedArguments[#maxBytes] as int?);
        return const Stream<SpeedTestEvent>.empty();
      });

      await pumpSheet(tester, const ProxySpeedTestSheet(proxyName: '专线 25x'));

      expect(maxBytesSent, isEmpty);
      expect(values(tester).join('\n'), contains('50 MB'));
      expect(values(tester).join('\n'), contains('1.22 GB'));

      expect(values(tester).join('\n'), contains('50 MB × 25x'));

      await choose(tester, SpeedTestFuse.mb200);
      expect(values(tester).join('\n'), contains('200 MB × 25x'));
      expect(values(tester).join('\n'), contains('4.88 GB'));

      await tester.tap(find.text('开始测速'));
      await tester.pumpAndSettle();
      expect(find.text('高倍率节点测速确认'), findsOneWidget);
      expect(maxBytesSent, isEmpty);

      await tester.tap(find.text('继续测速'));
      await tester.pumpAndSettle();
      expect(maxBytesSent, [SpeedTestFuse.mb200.bytes]);
      expect(find.text('测速失败'), findsOneWidget);
    },
  );

  test('speed test source text and error text', () {
    expect(
      speedTestSourceText(SpeedTestProvider.apple, null),
      startsWith('Apple · '),
    );
    const event = SpeedTestEvent(
      bytes: 1,
      totalBytes: 2,
      elapsedMs: 1,
      instantMbps: 1,
      averageMbps: 1,
      server: 'ISP · Tokyo (JP)',
      done: true,
    );
    expect(
      speedTestSourceText(SpeedTestProvider.speedtest, event),
      'Speedtest · ISP · Tokyo (JP)',
    );
    expect(speedTestErrorText('HTTP 429'), contains('HTTP 429'));
    expect(speedTestErrorText('unexpected HTML response'), contains('网页'));
  });
}
