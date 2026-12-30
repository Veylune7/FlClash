import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/connection/ip_info_lookup.dart';
import 'package:fl_clash/features/connection/ip_info_sheet.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/preferences.dart';
import '../helpers/test_app.dart';

final _ipQuery = jsonEncode({
  'ip': '1.1.1.1',
  'isp': {'asn': 'AS13335', 'org': 'Example Org', 'isp': 'Example ISP'},
  'location': {'country': 'Australia', 'country_code': 'AU', 'city': 'Perth'},
});

final _ipWhoIs = jsonEncode({
  'ip': '1.1.1.1',
  'success': true,
  'country': 'Australia',
  'country_code': 'AU',
  'city': 'Sydney',
  'connection': {'asn': 13335, 'org': 'Example Org', 'isp': ''},
});

void main() {
  test('an address is read out of an endpoint and never out of a name', () {
    expect(ipOfEndpoint('1.1.1.1'), '1.1.1.1');
    expect(ipOfEndpoint('1.1.1.1:443'), '1.1.1.1');
    expect(ipOfEndpoint('2606:4700::1111'), '2606:4700::1111');
    expect(ipOfEndpoint('[2606:4700::1111]:443'), '2606:4700::1111');
    expect(ipOfEndpoint('example.com'), isNull);
    expect(ipOfEndpoint('example.com:443'), isNull);
  });

  test('only public addresses count as public', () {
    for (final ip in ['1.1.1.1', '2606:4700::1111', '::ffff:1.1.1.1']) {
      expect(isPublicIp(ip), isTrue, reason: ip);
    }
    for (final ip in [
      '10.0.0.1',
      '127.0.0.1',
      '100.100.1.1',
      '172.16.0.1',
      '192.168.1.1',
      '198.18.0.1',
      '::1',
      'fd00::1',
      'fe80::1',
      'example.com',
    ]) {
      expect(isPublicIp(ip), isFalse, reason: ip);
    }
  });

  test('what the Core knows splits the ASN from its organization', () {
    final known = IpDetails.known(['us'], '15169 Example Org');
    expect(known.region, 'US');
    expect(known.asn, 'AS15169');
    expect(known.isp, 'Example Org');
    expect(IpDetails.known(const [], '').isEmpty, isTrue);
  });

  test('an answer is kept until it ages out', () async {
    final asked = <Uri>[];
    var now = DateTime(2026);
    final lookup = IpInfoLookup((uri) async {
      asked.add(uri);
      return _ipQuery;
    }, now: () => now);

    final [first, second] = await Future.wait([
      lookup.lookup('1.1.1.1'),
      lookup.lookup('1.1.1.1'),
    ]);
    expect(first?.region, 'Australia (AU)');
    expect(first?.city, 'Perth');
    expect(first?.asn, 'AS13335');
    expect(first?.isp, 'Example ISP');
    expect(second, same(first));
    expect(await lookup.lookup('1.1.1.1'), same(first));
    expect(asked, hasLength(1));
    expect(asked.single.path, '/1.1.1.1');
    expect(asked.single.queryParameters, {'format': 'json'});

    now = now.add(const Duration(hours: 2));
    await lookup.lookup('1.1.1.1');
    expect(asked, hasLength(2));
  });

  test('the next source answers for one that failed', () async {
    var calls = 0;
    final lookup = IpInfoLookup((uri) async {
      calls++;
      if (calls == 1) return '<html>';
      return _ipWhoIs;
    });
    expect(await lookup.lookup('192.168.1.1'), isNull);
    expect(calls, 0);
    final details = await lookup.lookup('1.1.1.1');
    expect(details?.city, 'Sydney');
    expect(details?.asn, 'AS13335');
    expect(details?.isp, 'Example Org');
  });

  test('the cache drops its oldest address when full', () async {
    final lookup = IpInfoLookup((_) async => _ipQuery, capacity: 1);
    await lookup.lookup('1.1.1.1');
    await lookup.lookup('8.8.8.8');
    expect(lookup.cached('1.1.1.1'), isNull);
    expect(lookup.cached('8.8.8.8'), isNotNull);
  });

  Future<void> pumpSheet(
    WidgetTester tester,
    String ip,
    IpInfoLookup lookup, {
    bool? onlineLookupEnabled,
  }) async {
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        homeBuilder: (child) => HostScaffold(body: child),
        child: IpInfoSheet(
          key: ValueKey(ip),
          ip: ip,
          endpoint: '$ip:443',
          known: const IpDetails(region: 'AU', asn: 'AS13335'),
          lookup: lookup,
          onlineLookupEnabled: onlineLookupEnabled,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('online lookup defaults to off and only uses local GeoIP until enabled', (
    tester,
  ) async {
    await mockPreferences();
    var calls = 0;
    final lookup = IpInfoLookup((_) async {
      calls++;
      return _ipQuery;
    });
    await pumpSheet(tester, '1.1.1.1', lookup);
    expect(calls, 0);
    expect(find.text('AU'), findsOneWidget);
    expect(find.text('AS13335'), findsOneWidget);
    expect(find.text('在线查询 IP 详情'), findsOneWidget);

    await tester.tap(find.text('在线查询 IP 详情'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Australia (AU)'), findsOneWidget);
    expect(find.text('Perth'), findsOneWidget);
    expect(find.text('Example ISP'), findsOneWidget);
  });

  testWidgets('a failed lookup keeps what is known and marks the rest', (
    tester,
  ) async {
    final lookup = IpInfoLookup((_) => Future.error(StateError('offline')));
    await pumpSheet(tester, '1.1.1.1', lookup, onlineLookupEnabled: true);
    final l10n = currentAppLocalizations;
    expect(find.text('AU'), findsOneWidget);
    expect(find.text('AS13335'), findsOneWidget);
    expect(find.text(l10n.ipInfoUnavailable), findsNWidgets(2));
    expect(find.text(l10n.ipInfoFailed), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l10n.ipInfoRegion)).dy,
      lessThan(tester.getTopLeft(find.text('AU')).dy),
    );
  });

  testWidgets('a lookup fills the sheet', (tester) async {
    await pumpSheet(
      tester,
      '1.1.1.1',
      IpInfoLookup((_) async => _ipQuery),
      onlineLookupEnabled: true,
    );
    expect(find.text('Australia (AU)'), findsOneWidget);
    expect(find.text('Perth'), findsOneWidget);
    expect(find.text('Example ISP'), findsOneWidget);
  });

  testWidgets('a local address is not looked up', (tester) async {
    var calls = 0;
    final lookup = IpInfoLookup((_) async {
      calls++;
      return _ipQuery;
    });
    await pumpSheet(tester, '192.168.1.2', lookup, onlineLookupEnabled: true);
    expect(calls, 0);
    expect(find.text(currentAppLocalizations.ipInfoLocal), findsOneWidget);
  });
}
