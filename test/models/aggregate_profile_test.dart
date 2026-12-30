import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/aggregate_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Aggregate short tag validation and defaults', () {
    test('generates unique safe default tags', () {
      expect(defaultAggregateTag(1), 'S1');
      expect(defaultAggregateTag(1, taken: {'S1', 's2'}), 'S3');
      expect(validateAggregateTag('S1'), isNull);
      expect(validateAggregateTag('主用'), isNull);
    });

    test('rejects domains, ad words, regions, multipliers and duplicates', () {
      expect(validateAggregateTag(''), isNotNull);
      expect(validateAggregateTag('a b'), isNotNull);
      expect(validateAggregateTag('sub.example.com'), isNotNull);
      expect(validateAggregateTag('主力机场'), isNotNull);
      expect(validateAggregateTag('备用订阅'), isNotNull);
      expect(validateAggregateTag('HK1'), isNotNull);
      expect(validateAggregateTag('日本线'), isNotNull);
      expect(validateAggregateTag('2x'), isNotNull);
      expect(validateAggregateTag('x2'), isNotNull);
      expect(validateAggregateTag('[1.5]'), isNotNull);
      expect(validateAggregateTag('S1', existingTags: {'s1'}), isNotNull);
    });
  });

  group('mergeAggregateSources', () {
    test(
      'merges inline proxies, preserves short-id strings, dedupes names and strips untrusted fields',
      () {
        const subA = '''
mixed-port: 7890
external-controller: 0.0.0.0:9090
dns:
  enable: true
  nameserver:
    - 223.5.5.5
proxies:
  - name: "香港 01"
    type: vless
    server: hk1.example.com
    port: 443
    reality-opts:
      public-key: "abc"
      short-id: "0123"
  - name: "香港 01"
    type: vless
    server: hk2.example.com
    port: 443
    reality-opts:
      public-key: "def"
      short-id: "00"
''';
        const subB = '''
proxies:
  - name: "香港 01 2x"
    type: ss
    server: hk-b.example.com
    port: 8388
''';
        final outcome = mergeAggregateSources(
          sources: const [
            AggregateSourceInput(
              profileId: 10,
              label: 'SubA',
              tag: 'S1',
              normalizedYaml: subA,
            ),
            AggregateSourceInput(
              profileId: 20,
              label: 'SubB',
              tag: 'S2',
              normalizedYaml: subB,
            ),
          ],
          enablePrefix: true,
          excludeAdNodes: false,
        );

        expect(outcome.hasProxies, isTrue);
        expect(outcome.report.totalProxies, 3);
        expect(outcome.report.perSourceCounts, {10: 2, 20: 1});
        expect(outcome.report.privateDnsSources, isEmpty);
        expect(outcome.report.hostsSources, isEmpty);

        final doc = loadPlainYaml(outcome.yamlText!) as Map;
        expect(doc.containsKey('mixed-port'), isFalse);
        expect(doc.containsKey('external-controller'), isFalse);
        expect(doc.containsKey('dns'), isFalse);

        final proxies = (doc['proxies'] as List).cast<Map>();
        expect(proxies.map((p) => p['name']).toList(), [
          'S1 香港 01',
          'S1 香港 01 #2',
          'S2 香港 01 2x',
        ]);
        expect((proxies[0]['reality-opts'] as Map)['short-id'], '0123');
        expect((proxies[1]['reality-opts'] as Map)['short-id'], '00');

        final groups = (doc['proxy-groups'] as List).cast<Map>();
        expect(groups.single['name'], 'Proxy');
        expect(groups.single['type'], 'select');
        expect(groups.single['proxies'], hasLength(3));
        expect(doc['rules'], ['MATCH,Proxy']);
      },
    );

    test(
      'remaps same-source dialer-proxy and strips unresolved dialer-proxy while keeping the node',
      () {
        const sub = '''
proxy-groups:
  - name: "FrontGroup"
    type: select
    proxies: ["Relay"]
proxies:
  - name: "Relay"
    type: ss
    server: relay.example.com
    port: 8388
  - name: "LandingOK"
    type: vless
    server: landing.example.com
    port: 443
    dialer-proxy: "Relay"
  - name: "LandingBadGroup"
    type: vless
    server: bad1.example.com
    port: 443
    dialer-proxy: "FrontGroup"
  - name: "LandingTransitive"
    type: vless
    server: bad2.example.com
    port: 443
    dialer-proxy: "LandingBadGroup"
''';
        final outcome = mergeAggregateSources(
          sources: const [
            AggregateSourceInput(
              profileId: 1,
              label: 'ChainSub',
              tag: 'S1',
              normalizedYaml: sub,
            ),
          ],
          enablePrefix: true,
          excludeAdNodes: false,
        );

        expect(outcome.hasProxies, isTrue);
        expect(outcome.report.totalProxies, 4);
        expect(outcome.report.droppedDialerCount, 1);
        final doc = loadPlainYaml(outcome.yamlText!) as Map;
        final proxies = (doc['proxies'] as List).cast<Map>();
        expect(proxies[0]['name'], 'S1 Relay');
        expect(proxies[1]['name'], 'S1 LandingOK');
        expect(proxies[1]['dialer-proxy'], 'S1 Relay');
        expect(proxies[2]['name'], 'S1 LandingBadGroup');
        expect(proxies[2].containsKey('dialer-proxy'), isFalse);
        expect(proxies[3]['name'], 'S1 LandingTransitive');
        expect(proxies[3]['dialer-proxy'], 'S1 LandingBadGroup');
      },
    );

    test(
      'detects private dns, hosts, skipped proxy-providers and keeps failed source isolated',
      () {
        const privateDnsSub = '''
hosts:
  "node.internal": 10.0.0.8
dns:
  enable: true
  proxy-server-nameserver:
    - "https://dns.shanhai.private/dns-query"
proxy-providers:
  remotePool:
    type: http
    url: "https://example.com/pool.yaml"
proxies:
  - name: "US 01"
    type: ss
    server: node.internal
    port: 8388
''';
        final outcome = mergeAggregateSources(
          sources: const [
            AggregateSourceInput(
              profileId: 1,
              label: '山海机场',
              tag: 'S1',
              normalizedYaml: privateDnsSub,
            ),
            AggregateSourceInput(
              profileId: 2,
              label: '离线机场',
              tag: 'S2',
              normalizedYaml: null,
              readFailed: true,
            ),
          ],
          enablePrefix: true,
          excludeAdNodes: false,
        );

        expect(outcome.hasProxies, isTrue);
        expect(outcome.report.totalProxies, 1);
        expect(outcome.report.skippedProxyProviders, 1);
        expect(outcome.report.privateDnsSources, ['山海机场']);
        expect(outcome.report.hostsSources, ['山海机场']);
        expect(outcome.report.failedSources, ['离线机场']);
        expect(outcome.report.hasWarnings, isTrue);
        expect(
          shouldPreserveExistingAggregate(
            isNew: false,
            existingFilePresent: true,
            outcome: outcome,
          ),
          isTrue,
        );
        expect(
          shouldPreserveExistingAggregate(
            isNew: true,
            existingFilePresent: false,
            outcome: outcome,
          ),
          isFalse,
        );
      },
    );

    test('returns null yamlText when merged proxies are empty', () {
      final emptyOutcome = mergeAggregateSources(
        sources: const [
          AggregateSourceInput(
            profileId: 1,
            label: 'EmptySub',
            tag: 'S1',
            normalizedYaml: 'proxies: []\n',
          ),
        ],
        enablePrefix: true,
        excludeAdNodes: false,
      );
      expect(emptyOutcome.hasProxies, isFalse);
      expect(emptyOutcome.yamlText, isNull);
      expect(emptyOutcome.report.lastError, isNotEmpty);

      final noSourceOutcome = mergeAggregateSources(
        sources: const [],
        enablePrefix: true,
        excludeAdNodes: false,
      );
      expect(noSourceOutcome.yamlText, isNull);
      expect(noSourceOutcome.report.allSourcesMissing, isTrue);
    });
  });

  group('Aggregate spec JSON & dependency helper', () {
    test('roundtrips specs JSON and computes affected aggregate ids', () {
      final specs = {
        100: AggregateProfileSpec(
          profileId: 100,
          sources: const [
            AggregateSource(profileId: 1, tag: 'S1'),
            AggregateSource(profileId: 2, tag: 'S2'),
          ],
          enablePrefix: true,
          excludeAdNodes: true,
          lastReport: AggregateMergeReport(
            totalProxies: 12,
            perSourceCounts: const {1: 7, 2: 5},
            droppedDialerCount: 1,
            skippedProxyProviders: 2,
            privateDnsSources: const ['山海'],
            hostsSources: const ['山海'],
            mergedAt: DateTime.utc(2026, 12, 29, 10, 0),
          ),
        ),
        200: const AggregateProfileSpec(
          profileId: 200,
          sources: [AggregateSource(profileId: 3, tag: 'S1')],
        ),
      };

      final encoded = encodeAggregateSpecsJson(specs);
      final decoded = decodeAggregateSpecsJson(encoded);
      expect(decoded, specs);
      expect(
        affectedAggregateProfileIds(specs: decoded, changedSourceIds: {2}),
        {100},
      );
      expect(
        affectedAggregateProfileIds(specs: decoded, changedSourceIds: {99}),
        isEmpty,
      );
    });
  });
}
