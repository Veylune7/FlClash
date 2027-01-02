import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/connection/ip_info_lookup.dart';
import 'package:fl_clash/features/connection/ip_info_sheet.dart';
import 'package:fl_clash/features/ip_quality/ip_quality_text.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

const _ipQueryBody =
    '{"ip":"1.1.1.1","isp":{"asn":"AS13335","isp":"Example ISP"},'
    '"location":{"country":"Australia","country_code":"AU",'
    '"state":"Western Australia","city":"Perth"}}';

const _ipWhoIsBody =
    '{"ip":"1.1.1.1","success":true,"country":"Australia","country_code":"AU",'
    '"region":"Tokyo","city":"Tokyo","connection":{"asn":13335,"org":"Example Org"}}';

const _geoJsBody =
    '{"ip":"1.1.1.1","country":"Australia","country_code":"AU",'
    '"region":"Queensland","city":"Brisbane","asn":13335,'
    '"organization_name":"CloudflareNet"}';

class _FakeHttpHeaders extends Fake implements HttpHeaders {
  final values = <String, Object>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }
}

class _FakeHttpResponse extends Fake implements HttpClientResponse {
  _FakeHttpResponse(this._stream, {this.statusCode = HttpStatus.ok});

  final Stream<List<int>> _stream;

  @override
  final int statusCode;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

class _FakeHttpRequest extends Fake implements HttpClientRequest {
  _FakeHttpRequest(this._onClose);

  final Future<HttpClientResponse> Function() _onClose;

  @override
  final _FakeHttpHeaders headers = _FakeHttpHeaders();

  @override
  bool followRedirects = true;

  @override
  Future<HttpClientResponse> close() => _onClose();
}

class _FakeHttpClient extends Fake implements HttpClient {
  _FakeHttpClient(this._responder);

  final Future<HttpClientResponse> Function(Uri uri) _responder;
  final requestedUris = <Uri>[];
  final requests = <_FakeHttpRequest>[];
  var forcedCloses = 0;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requestedUris.add(url);
    final req = _FakeHttpRequest(() => _responder(url));
    requests.add(req);
    return req;
  }

  @override
  void close({bool force = false}) {
    if (force) forcedCloses++;
  }
}

HttpClientResponse _jsonResponse(
  String body, {
  int statusCode = HttpStatus.ok,
}) => _FakeHttpResponse(
  Stream<List<int>>.value(utf8.encode(body)),
  statusCode: statusCode,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  test('ipOfEndpoint strips ports and rejects hostnames', () {
    expect(ipOfEndpoint('1.1.1.1:443'), '1.1.1.1');
    expect(ipOfEndpoint('1.1.1.1'), '1.1.1.1');
    expect(ipOfEndpoint('[2606:4700:4700::1111]:443'), '2606:4700:4700::1111');
    expect(ipOfEndpoint('2606:4700:4700::1111'), '2606:4700:4700::1111');
    expect(ipOfEndpoint('example.com:443'), isNull);
    expect(ipOfEndpoint('example.com'), isNull);
    expect(ipOfEndpoint('fe80::1%eth0'), isNull);
  });

  test(
    'classifyIp and isPublicIp separate public, TUN, local, and invalid',
    () {
      for (final ip in [
        '1.1.1.1',
        '8.8.8.8',
        '2606:4700:4700::1111',
        '2001:4860:4860::8888',
        '::ffff:1.1.1.1',
      ]) {
        expect(classifyIp(ip), IpCategory.public, reason: ip);
        expect(isPublicIp(ip), isTrue, reason: ip);
      }

      for (final ip in [
        '198.18.0.1',
        '198.19.255.254',
        '198.51.100.1',
        'fdfe:dcba:9876::1',
      ]) {
        expect(classifyIp(ip), IpCategory.tun, reason: ip);
        expect(isPublicIp(ip), isFalse, reason: ip);
      }

      for (final ip in [
        '0.0.0.0',
        '10.0.0.1',
        '100.64.0.1',
        '127.0.0.1',
        '169.254.1.1',
        '172.16.0.1',
        '192.0.0.1',
        '192.0.2.1',
        '192.0.2.254',
        '192.88.99.1',
        '192.168.1.1',
        '203.0.113.1',
        '224.0.0.1',
        '255.255.255.255',
        '::',
        '::1',
        'fc00::1',
        'fd00::1',
        'fe80::1',
        'ff02::1',
        '2001:db8::1',
        '2001:db8:abcd::1',
        '2002::1',
        '2002:c000:0201::1',
        '2001::1',
        '::ffff:10.0.0.1',
        '::ffff:192.0.2.1',
      ]) {
        expect(classifyIp(ip), IpCategory.local, reason: ip);
        expect(isPublicIp(ip), isFalse, reason: ip);
      }

      for (final invalid in [
        'example.com',
        '010.0.0.1',
        '1.1.1.1:443',
        'fe80::1%eth0',
      ]) {
        expect(classifyIp(invalid), isNull, reason: invalid);
        expect(isPublicIp(invalid), isFalse, reason: invalid);
      }
    },
  );

  test(
    'fetchIpInfo rejects non-HTTPS and disallowed hosts before dialing',
    () async {
      var created = 0;
      HttpClient factory() {
        created++;
        return _FakeHttpClient((_) async => _jsonResponse(_ipQueryBody));
      }

      await expectLater(
        fetchIpInfo(
          Uri.parse('http://api.ipquery.io/1.1.1.1?format=json'),
          clientFactory: factory,
        ),
        throwsArgumentError,
      );
      await expectLater(
        fetchIpInfo(
          Uri.parse('http://ip-api.com/json/1.1.1.1'),
          clientFactory: factory,
        ),
        throwsArgumentError,
      );
      await expectLater(
        fetchIpInfo(
          Uri.parse('https://example.com/1.1.1.1'),
          clientFactory: factory,
        ),
        throwsArgumentError,
      );
      expect(created, 0);
    },
  );

  test(
    'IpInfoLookup blocks private, TUN, and RFC doc ranges with zero calls',
    () async {
      var calls = 0;
      final lookup = IpInfoLookup.withHttpClient(() {
        calls++;
        return _FakeHttpClient((_) async => _jsonResponse(_ipQueryBody));
      });

      for (final blocked in [
        '192.168.1.1',
        '198.18.0.1',
        '192.0.2.1',
        '2001:db8::1',
        '2002::1',
        'fdfe:dcba:9876::1',
        'example.com',
      ]) {
        expect(await lookup.lookup(blocked), isNull);
      }
      expect(calls, 0);
    },
  );

  test(
    'IpInfoLookup falls back across all HTTPS sources including geojs',
    () async {
      final asked = <Uri>[];
      var now = DateTime(2026);
      var responseIndex = 0;
      final lookup = IpInfoLookup.withHttpClient(() {
        return _FakeHttpClient((uri) async {
          asked.add(uri);
          responseIndex++;
          if (responseIndex <= 2 || responseIndex == 4) {
            return _jsonResponse('<html>');
          }
          if (uri.host == 'get.geojs.io') return _jsonResponse(_geoJsBody);
          return _jsonResponse(_ipWhoIsBody);
        });
      }, now: () => now);

      final [first, second] = await Future.wait([
        lookup.lookup('1.1.1.1'),
        lookup.lookup('1.1.1.1'),
      ]);
      expect(first?.locationLabel, 'Queensland · Brisbane');
      expect(first?.asn, 'AS13335');
      expect(first?.isp, 'CloudflareNet');
      expect(second, same(first));
      expect(asked.map((uri) => uri.host), [
        'api.ipquery.io',
        'ipwho.is',
        'get.geojs.io',
      ]);
      expect(asked.every((uri) => uri.scheme == 'https'), isTrue);

      now = now.add(const Duration(hours: 2));
      final refreshed = await lookup.lookup('1.1.1.1');
      expect(refreshed?.locationLabel, 'Tokyo');
    },
  );

  Future<void> pumpSheet(
    WidgetTester tester, {
    required String ip,
    required IpInfoLookup lookup,
    bool hideIp = false,
  }) async {
    setTestView(tester, const Size(500, 1200));
    await tester.pumpWidget(
      TestApp(
        locale: const Locale('en'),
        overrides: [
          viewSizeProvider.overrideWithBuild((_, _) => const Size(500, 1200)),
          appSettingProvider.overrideWithBuild(
            (_, _) => AppSettingProps(hideIp: hideIp),
          ),
        ],
        homeBuilder: (child) => HostScaffold(body: child),
        child: IpInfoSheet(
          key: ValueKey('$ip-$hideIp'),
          ip: ip,
          endpoint: '$ip:443',
          known: const IpDetails(
            countryCode: 'AU',
            region: 'AU',
            asn: 'AS13335',
          ),
          lookup: lookup,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('makes zero external requests until online button is tapped', (
    tester,
  ) async {
    final requested = <Uri>[];
    final clients = <_FakeHttpClient>[];
    final lookup = IpInfoLookup.withHttpClient(() {
      final client = _FakeHttpClient((uri) async {
        requested.add(uri);
        return _jsonResponse(_ipQueryBody);
      });
      clients.add(client);
      return client;
    });

    await pumpSheet(tester, ip: '1.1.1.1', lookup: lookup);

    final l10n = currentAppLocalizations;
    expect(requested, isEmpty);
    expect(clients, isEmpty);
    expect(find.text('1.1.1.1'), findsOneWidget);
    expect(find.text('${'AU'.countryFlagEmoji} AU'), findsOneWidget);
    expect(find.text('AS13335'), findsOneWidget);
    expect(find.text(l10n.kirz_ipInfoOnlineLookup), findsOneWidget);
    expect(find.text(l10n.kirz_ipInfoOnlineLookupNotice), findsOneWidget);

    await tester.tap(find.text(l10n.kirz_ipInfoOnlineLookup));
    await tester.pumpAndSettle();

    expect(requested, hasLength(1));
    expect(requested.single.scheme, 'https');
    expect(requested.single.host, 'api.ipquery.io');
    expect(requested.single.path, '/1.1.1.1');
    expect(clients.single.requests.single.followRedirects, isFalse);
    expect(
      find.text('${'AU'.countryFlagEmoji} Australia (AU)'),
      findsOneWidget,
    );
    expect(find.text('Western Australia · Perth'), findsOneWidget);
    expect(find.text('Example ISP'), findsOneWidget);
  });

  testWidgets('masks IP when hideIp is enabled while showing local GeoIP', (
    tester,
  ) async {
    var calls = 0;
    final lookup = IpInfoLookup.withHttpClient(() {
      calls++;
      return _FakeHttpClient((_) async => _jsonResponse(_ipQueryBody));
    });

    await pumpSheet(tester, ip: '1.1.1.1', lookup: lookup, hideIp: true);

    expect(calls, 0);
    expect(find.text('1.1.1.1'), findsNothing);
    expect(find.text(IpQualityText.mask), findsOneWidget);
    expect(find.text('${'AU'.countryFlagEmoji} AU'), findsOneWidget);
    expect(find.text('AS13335'), findsOneWidget);
  });

  testWidgets('blocks online lookup for local, RFC doc, and TUN addresses', (
    tester,
  ) async {
    var calls = 0;
    final lookup = IpInfoLookup.withHttpClient(() {
      calls++;
      return _FakeHttpClient((_) async => _jsonResponse(_ipQueryBody));
    });

    final l10n = currentAppLocalizations;
    for (final ip in ['192.168.1.2', '192.0.2.1', '2001:db8::1', '2002::1']) {
      await pumpSheet(tester, ip: ip, lookup: lookup);
      expect(calls, 0, reason: ip);
      expect(find.text(l10n.kirz_ipInfoOnlineLookup), findsNothing, reason: ip);
      expect(find.text(l10n.kirz_ipInfoLocal), findsOneWidget, reason: ip);
    }
    for (final ip in ['198.18.0.1', 'fdfe:dcba:9876::1']) {
      await pumpSheet(tester, ip: ip, lookup: lookup);
      expect(calls, 0, reason: ip);
      expect(find.text(l10n.kirz_ipInfoOnlineLookup), findsNothing, reason: ip);
      expect(find.text(l10n.kirz_ipInfoTun), findsOneWidget, reason: ip);
    }
  });

  testWidgets('cancels in-flight HTTP request when sheet closes', (
    tester,
  ) async {
    final pending = Completer<HttpClientResponse>();
    final clients = <_FakeHttpClient>[];
    final lookup = IpInfoLookup.withHttpClient(() {
      final client = _FakeHttpClient((_) => pending.future);
      clients.add(client);
      return client;
    });

    await pumpSheet(tester, ip: '1.1.1.1', lookup: lookup);
    await tester.tap(
      find.text(currentAppLocalizations.kirz_ipInfoOnlineLookup),
    );
    await tester.pump();

    expect(clients, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(clients.single.forcedCloses, greaterThanOrEqualTo(1));

    pending.completeError(const SocketException('aborted'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps known local GeoIP and shows error when lookup fails', (
    tester,
  ) async {
    final lookup = IpInfoLookup.withHttpClient(
      () => _FakeHttpClient(
        (_) => Future<HttpClientResponse>.error(const SocketException('down')),
      ),
    );

    await pumpSheet(tester, ip: '1.1.1.1', lookup: lookup);
    final l10n = currentAppLocalizations;
    await tester.tap(find.text(l10n.kirz_ipInfoOnlineLookup));
    await tester.pumpAndSettle();

    expect(find.text('${'AU'.countryFlagEmoji} AU'), findsOneWidget);
    expect(find.text('AS13335'), findsOneWidget);
    expect(find.text(l10n.kirz_ipInfoUnavailable), findsNWidgets(2));
    expect(find.text(l10n.kirz_ipInfoFailed), findsOneWidget);
    expect(find.byTooltip(l10n.retry), findsOneWidget);
  });
}
