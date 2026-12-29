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
import 'package:fl_clash/views/proxies/purity_sheet.dart';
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
}
