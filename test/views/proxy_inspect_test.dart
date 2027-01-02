import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_quality_text.dart';
import 'package:fl_clash/features/ip_quality/ip_score.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/config_info_sheet.dart';
import 'package:fl_clash/views/proxies/inspect_sheet.dart';
import 'package:fl_clash/views/proxies/purity_sheet.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/misc.dart' show Override;

import '../helpers/answered_probes.dart';
import '../helpers/context_menu.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/shown_quality.dart';
import '../helpers/test_app.dart';

const _view = Size(500, 2400);

const _sampleIp = '1.1.1.1';

const _quality = IpQuality(
  ip: _sampleIp,
  type: IpType.residential,
  reports: [
    IpSourceReport(
      source: IpQualitySource.ipApiIs,
      vpn: false,
      proxy: false,
      tor: false,
    ),
  ],
  organization: 'Example Org',
  asn: 64500,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() => mocks = coreMocks());

  Future<void> pumpSheet(
    WidgetTester tester,
    Widget sheet, {
    bool hasCore = true,
    bool hideIp = false,
    List<Group> groups = const [],
    List<Override> extraOverrides = const [],
  }) async {
    setTestView(tester, _view);
    await tester.pumpWidget(
      TestApp(
        locale: const Locale('en'),
        overrides: [
          viewSizeProvider.overrideWithBuild((_, _) => _view),
          appSettingProvider.overrideWithBuild(
            (_, _) => AppSettingProps(hideIp: hideIp),
          ),
          coreHandlerProvider.overrideWithValue(mocks.controller),
          coreHasConfigProvider.overrideWithValue(hasCore),
          groupsProvider.overrideWithValue(groups),
          ...extraOverrides,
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

  group('ProxyConfigInfoSheet', () {
    testWidgets('opens collapsed hiding YAML, link and QR; reveals on tap and '
        'confirms before copying YAML or link', (tester) async {
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      const definition = {'name': 'Node', 'type': 'ss', 'server': '1.1.1.1'};
      final expectedYaml = writeYaml(definition);
      when(
        () => mocks.api.proxyDefinition('Node'),
      ).thenAnswer((_) async => definition);
      when(
        () => mocks.api.encodeLinks(any()),
      ).thenAnswer((_) async => ['ss://secret@1.1.1.1:443#Node']);

      await pumpSheet(tester, const ProxyConfigInfoSheet(proxyName: 'Node'));

      final l10n = currentAppLocalizations;
      expect(find.text('YAML'), findsNothing);
      expect(find.text(l10n.preview), findsNothing);
      expect(find.text('ss://secret@1.1.1.1:443#Node'), findsNothing);
      expect(find.byType(QrCodeView), findsNothing);
      expect(values(tester), contains(l10n.kirz_proxyShareLinkTapToReveal));

      await tester.tap(find.text(l10n.kirz_proxyShareLinkTapToReveal));
      await tester.pumpAndSettle();

      expect(values(tester), contains(l10n.preview));
      expect(values(tester), contains('YAML'));
      expect(values(tester), contains('ss://secret@1.1.1.1:443#Node'));
      expect(find.text('${l10n.qrcode} · URI'), findsOneWidget);
      expect(
        tester.widget<QrCodeView>(find.byType(QrCodeView)).data,
        'ss://secret@1.1.1.1:443#Node',
      );

      final copyYamlRow = find.ancestor(
        of: find.text(l10n.copy),
        matching: find.byType(ProxyInspectRow),
      );
      await tester.tap(copyYamlRow);
      await tester.pumpAndSettle();
      expect(find.text(l10n.kirz_proxyYamlCopyWarning), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(copied, isEmpty);

      await tester.tap(copyYamlRow);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(l10n.copy),
        ),
      );
      await tester.pumpAndSettle();
      expect(copied, [expectedYaml]);

      await tester.tap(find.text('ss://secret@1.1.1.1:443#Node'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.kirz_proxyShareLinkCopyWarning), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(copied, [expectedYaml]);

      await tester.tap(find.text('ss://secret@1.1.1.1:443#Node'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(l10n.copy),
        ),
      );
      await tester.pumpAndSettle();
      expect(copied, [expectedYaml, 'ss://secret@1.1.1.1:443#Node']);

      await tester.tap(find.text(l10n.hide));
      await tester.pumpAndSettle();
      expect(find.text('YAML'), findsNothing);
      expect(find.text(l10n.preview), findsNothing);
      expect(find.text('ss://secret@1.1.1.1:443#Node'), findsNothing);
      expect(find.byType(QrCodeView), findsNothing);
    });

    testWidgets(
      'hides YAML preview, copy, link and QR when hideIp is enabled',
      (tester) async {
        when(
          () => mocks.api.proxyDefinition('Node'),
        ).thenAnswer((_) async => {'name': 'Node', 'type': 'ss'});
        when(
          () => mocks.api.encodeLinks(any()),
        ).thenAnswer((_) async => ['ss://secret@1.1.1.1:443#Node']);

        await pumpSheet(
          tester,
          const ProxyConfigInfoSheet(proxyName: 'Node'),
          hideIp: true,
        );

        final l10n = currentAppLocalizations;
        expect(find.text('YAML'), findsNothing);
        expect(find.text(l10n.preview), findsNothing);
        expect(find.text(l10n.copy), findsNothing);
        expect(find.text('ss://secret@1.1.1.1:443#Node'), findsNothing);
        expect(find.byType(QrCodeView), findsNothing);
        expect(find.text(l10n.kirz_proxyShareLinkTapToReveal), findsNothing);
        expect(values(tester), contains(IpQualityText.mask));
        expect(find.text(l10n.kirz_proxyShareLinkHidden), findsOneWidget);
      },
    );

    testWidgets('falls back QR to YAML when share URI is unsupported, but '
        'reports real encode errors without fallback QR', (tester) async {
      const definition = {'name': 'Node', 'type': 'tailscale'};
      when(
        () => mocks.api.proxyDefinition('Node'),
      ).thenAnswer((_) async => definition);
      when(() => mocks.api.encodeLinks(any())).thenAnswer((_) async => ['']);

      await pumpSheet(tester, const ProxyConfigInfoSheet(proxyName: 'Node'));

      final l10n = currentAppLocalizations;
      expect(find.byType(QrCodeView), findsNothing);
      await tester.tap(find.text(l10n.kirz_proxyShareLinkTapToReveal));
      await tester.pumpAndSettle();

      expect(values(tester), contains(l10n.kirz_proxyShareLinkUnavailable));
      expect(find.text('${l10n.qrcode} · YAML'), findsOneWidget);
      expect(
        tester.widget<QrCodeView>(find.byType(QrCodeView)).data,
        writeYaml(definition),
      );

      when(
        () => mocks.api.encodeLinks(any()),
      ).thenThrow(StateError('encode failed'));

      await pumpSheet(
        tester,
        const ProxyConfigInfoSheet(key: ValueKey('err'), proxyName: 'Node'),
      );
      await tester.tap(find.text(l10n.kirz_proxyShareLinkTapToReveal));
      await tester.pumpAndSettle();

      expect(values(tester), contains('Bad state: encode failed'));
      expect(
        values(tester),
        isNot(contains(l10n.kirz_proxyShareLinkUnavailable)),
      );
      expect(find.byType(QrCodeView), findsNothing);
    });

    testWidgets('skips RPC when core has no config and ignores late results '
        'after dispose', (tester) async {
      await pumpSheet(
        tester,
        const ProxyConfigInfoSheet(proxyName: 'Node'),
        hasCore: false,
      );
      verifyNever(() => mocks.api.proxyDefinition(any()));
      expect(
        values(tester),
        contains(currentAppLocalizations.coreUnavailableTip),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      final pending = Completer<JsonMap?>();
      when(
        () => mocks.api.proxyDefinition('Node'),
      ).thenAnswer((_) => pending.future);
      setTestView(tester, _view);
      await tester.pumpWidget(
        TestApp(
          locale: const Locale('en'),
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => _view),
            appSettingProvider.overrideWithBuild(
              (_, _) => const AppSettingProps(),
            ),
            coreHandlerProvider.overrideWithValue(mocks.controller),
            coreHasConfigProvider.overrideWithValue(true),
          ],
          child: const HostScaffold(
            body: ProxyConfigInfoSheet(proxyName: 'Node'),
          ),
        ),
      );
      await tester.pump();
      verify(() => mocks.api.proxyDefinition('Node')).called(1);
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete({'name': 'Node', 'type': 'ss'});
      await tester.pump();
      verifyNever(() => mocks.api.encodeLinks(any()));
      expect(tester.takeException(), isNull);
    });
  });

  group('ProxyPuritySheet', () {
    test('validatePurityChains rejects empty and DIRECT routes', () {
      expect(
        validatePurityChains(proxyName: '', chains: const ['Node']),
        PurityChainRejection.emptyTarget,
      );
      expect(
        validatePurityChains(proxyName: 'DIRECT', chains: const ['DIRECT']),
        PurityChainRejection.directTarget,
      );
      expect(
        validatePurityChains(proxyName: 'Node', chains: const []),
        PurityChainRejection.emptyChains,
      );
      expect(
        validatePurityChains(proxyName: 'Node', chains: const ['']),
        PurityChainRejection.emptyChains,
      );
      expect(
        validatePurityChains(proxyName: 'Node', chains: const ['DIRECT']),
        PurityChainRejection.directFallback,
      );
      expect(
        validatePurityChains(
          proxyName: 'Node',
          chains: const ['DIRECT', 'Auto'],
        ),
        PurityChainRejection.directFallback,
      );
      expect(
        validatePurityChains(proxyName: 'Node', chains: const ['Node']),
        isNull,
      );
      expect(
        validatePurityChains(
          proxyName: 'Node',
          chains: const ['Relay', 'Node'],
        ),
        isNull,
      );
    });

    testWidgets('probes target node exit IP and scores that exact IP', (
      tester,
    ) async {
      final probedNodes = <String>[];
      final scoredIps = <String>[];
      final exits = AnsweredExits((target) {
        probedNodes.add(target);
        return foundExit(_sampleIp, 'US');
      });

      await pumpSheet(
        tester,
        const ProxyPuritySheet(proxyName: 'Node'),
        extraOverrides: [
          outboundIpProbeProvider.overrideWith(() => exits),
          ipQualityProvider.overrideWith2((ip) {
            scoredIps.add(ip);
            return ShownQuality(foundQuality(_quality));
          }),
        ],
      );

      expect(probedNodes, ['Node']);
      expect(scoredIps, [_sampleIp]);
      expect(
        values(tester),
        containsAll([
          _sampleIp,
          '${'US'.countryFlagEmoji} US',
          'Example Org',
          'AS64500',
        ]),
      );
      expect(
        tester.widget<IpScoreDial>(find.byType(IpScoreDial)).quality,
        _quality,
      );
    });

    testWidgets('masks outbound IP when hideIp is enabled', (tester) async {
      final exits = AnsweredExits((_) => foundExit(_sampleIp, 'US'));

      await pumpSheet(
        tester,
        const ProxyPuritySheet(proxyName: 'Node'),
        hideIp: true,
        extraOverrides: [
          outboundIpProbeProvider.overrideWith(() => exits),
          ipQualityProvider.overrideWith2(
            (_) => ShownQuality(foundQuality(_quality)),
          ),
        ],
      );

      expect(find.text(_sampleIp), findsNothing);
      expect(values(tester), contains(IpQualityText.mask));
    });

    testWidgets('blocks empty chains, DIRECT fallback, and stopped core', (
      tester,
    ) async {
      final probedNodes = <String>[];
      final scoredIps = <String>[];
      List<Override> probeOverrides() => [
        outboundIpProbeProvider.overrideWith(
          () => AnsweredExits((target) {
            probedNodes.add(target);
            return foundExit(_sampleIp, 'US');
          }),
        ),
        ipQualityProvider.overrideWith2((ip) {
          scoredIps.add(ip);
          return ShownQuality(foundQuality(_quality));
        }),
      ];

      final l10n = currentAppLocalizations;

      await pumpSheet(
        tester,
        const ProxyPuritySheet(proxyName: 'Node', chains: []),
        extraOverrides: probeOverrides(),
      );
      expect(values(tester), contains(l10n.kirz_proxyPurityEmptyChains));
      expect(probedNodes, isEmpty);
      expect(scoredIps, isEmpty);

      await pumpSheet(
        tester,
        const ProxyPuritySheet(proxyName: 'Node', chains: ['DIRECT']),
        extraOverrides: probeOverrides(),
      );
      expect(values(tester), contains(l10n.kirz_proxyPurityDirectBlocked));
      expect(probedNodes, isEmpty);
      expect(scoredIps, isEmpty);

      await pumpSheet(
        tester,
        const ProxyPuritySheet(proxyName: 'Node'),
        hasCore: false,
        extraOverrides: probeOverrides(),
      );
      expect(values(tester), contains(l10n.coreUnavailableTip));
      expect(probedNodes, isEmpty);
      expect(scoredIps, isEmpty);
    });

    testWidgets('unwatches target cleanly when closed mid-probe', (
      tester,
    ) async {
      final pending = Completer<ExitEntry>();
      var started = false;
      late AnsweredExits exits;

      setTestView(tester, _view);
      await tester.pumpWidget(
        TestApp(
          locale: const Locale('en'),
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => _view),
            appSettingProvider.overrideWithBuild(
              (_, _) => const AppSettingProps(),
            ),
            coreHasConfigProvider.overrideWithValue(true),
            groupsProvider.overrideWithValue(const []),
            outboundIpProbeProvider.overrideWith(
              () => exits = AnsweredExits((_) {
                started = true;
                return pending.future;
              }),
            ),
          ],
          child: const HostScaffold(body: ProxyPuritySheet(proxyName: 'Node')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
      expect(started, isTrue);
      expect(exits.watched, {'Node'});

      await tester.pumpWidget(const SizedBox.shrink());
      expect(exits.watched, isEmpty);
      pending.complete(foundExit(_sampleIp, 'US'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('ProxyCard inspect menu', () {
    testWidgets('disables config info and purity entries without core', (
      tester,
    ) async {
      setTestView(tester, const Size(500, 800));
      const proxy = Proxy(name: 'Node', type: 'Shadowsocks');
      await tester.pumpWidget(
        TestApp(
          locale: const Locale('en'),
          overrides: [
            noProfiles,
            viewSizeProvider.overrideWithBuild((_, _) => const Size(500, 800)),
            coreHasConfigProvider.overrideWithValue(false),
            groupsProvider.overrideWithValue(const []),
          ],
          child: const HostScaffold(
            body: SizedBox(
              width: 240,
              height: 88,
              child: ProxyCard(
                groupName: 'Proxy',
                testUrl: null,
                proxy: proxy,
                groupType: GroupType.Selector,
                type: ProxyCardType.compact,
                fillsDelay: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await rightClick(tester, find.byType(ProxyCard));
      await tester.pumpAndSettle();

      final l10n = currentAppLocalizations;
      expect(find.text(l10n.kirz_proxyConfigInfo), findsOneWidget);
      expect(find.text(l10n.kirz_proxyPurityCheck), findsOneWidget);

      await tester.tap(find.text(l10n.kirz_proxyConfigInfo));
      await tester.pumpAndSettle();
      expect(find.byType(ProxyConfigInfoSheet), findsNothing);
    });
  });
}
