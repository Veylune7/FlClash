import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/aggregate_profile.dart';
import 'package:fl_clash/models/single_node_intake.dart';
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
        expect(outcome.report.failedSources, ['S2']);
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

  group('Aggregate inline single-node sources', () {
    test('generates unique default inline node tags and name previews', () {
      expect(defaultInlineNodeTag(1), 'N1');
      expect(defaultInlineNodeTag(1, taken: {'N1', 'n2', 'S1'}), 'N3');
      expect(validateAggregateTag('N1'), isNull);
      expect(
        previewAggregateInlineNodeName(
          rawName: '东京落地',
          tag: 'N1',
          enablePrefix: true,
        ),
        'N1 东京落地',
      );
      expect(
        previewAggregateInlineNodeName(
          rawName: '东京落地',
          tag: 'N1',
          enablePrefix: false,
        ),
        '东京落地',
      );
    });

    test(
      'merges inline nodes alongside subscriptions with dialer-proxy remapping and loop stripping',
      () {
        const subA = '''
proxies:
  - name: "香港 01"
    type: vless
    server: hk1.example.com
    port: 443
    udp: true
''';
        final relayInline = AggregateInlineNodeSource(
          id: 'inline-relay',
          tag: 'N1',
          definition: const {
            'name': '日本中转',
            'type': 'ss',
            'server': 'jp-relay.example.com',
            'port': 8388,
            'udp': true,
          },
          dialerProxy: 'S1 香港 01',
        );
        final landingById = AggregateInlineNodeSource(
          id: 'inline-landing',
          tag: 'N2',
          definition: const {
            'name': '家宽落地',
            'type': 'socks5',
            'server': 'res.example.com',
            'port': 1080,
          },
          dialerProxy: 'inline-relay',
        );
        final cycleNodeA = AggregateInlineNodeSource(
          id: 'cycle-a',
          tag: 'N3',
          definition: const {
            'name': '环路A',
            'type': 'vless',
            'server': 'a.example.com',
            'port': 443,
          },
          dialerProxy: 'cycle-b',
        );
        final cycleNodeB = AggregateInlineNodeSource(
          id: 'cycle-b',
          tag: 'N4',
          definition: const {
            'name': '环路B',
            'type': 'vless',
            'server': 'b.example.com',
            'port': 443,
          },
          dialerProxy: 'cycle-a',
        );
        final missingDialer = AggregateInlineNodeSource(
          id: 'inline-missing',
          tag: 'N5',
          definition: const {
            'name': '缺失前置',
            'type': 'trojan',
            'server': 'm.example.com',
            'port': 443,
          },
          dialerProxy: '不存在的节点',
        );

        final outcome = mergeAggregateSources(
          sources: const [
            AggregateSourceInput(
              profileId: 10,
              label: 'SubA',
              tag: 'S1',
              normalizedYaml: subA,
            ),
          ],
          inlineNodes: [
            relayInline,
            landingById,
            cycleNodeA,
            cycleNodeB,
            missingDialer,
          ],
          enablePrefix: true,
          excludeAdNodes: false,
        );

        expect(outcome.hasProxies, isTrue);
        expect(outcome.report.totalProxies, 6);
        expect(outcome.report.inlineNodeCount, 5);
        expect(outcome.report.droppedDialerCount, 3);
        expect(outcome.report.allSourcesMissing, isFalse);

        final doc = loadPlainYaml(outcome.yamlText!) as Map;
        final proxies = (doc['proxies'] as List).cast<Map>();
        final byName = {for (final p in proxies) p['name'] as String: p};

        expect(byName['N1 日本中转']?['dialer-proxy'], 'S1 香港 01');
        expect(byName['N2 家宽落地']?['dialer-proxy'], 'N1 日本中转');
        expect(byName['N3 环路A']?.containsKey('dialer-proxy'), isFalse);
        expect(byName['N4 环路B']?.containsKey('dialer-proxy'), isFalse);
        expect(byName['N5 缺失前置']?.containsKey('dialer-proxy'), isFalse);

        final candidates = extractAggregateDialerCandidates(outcome.yamlText!);
        expect(candidates, hasLength(6));
        final dialerMap = {
          for (final c in candidates) c.name: ?c.dialerProxy,
        };
        expect(
          aggregateDialerLoopsOf(
            nodeName: 'S1 香港 01',
            existingDialers: dialerMap,
          )('N2 家宽落地'),
          isNotEmpty,
        );
        expect(
          aggregateDialerLoopsOf(
            nodeName: 'N9 新落地',
            existingDialers: dialerMap,
          )('N2 家宽落地'),
          isEmpty,
        );
        expect(
          aggregateDialerLoopsOf(
            nodeName: 'N9 新落地',
            existingDialers: dialerMap,
          )('N9 新落地'),
          {'N9 新落地'},
        );
      },
    );

    test('supports inline-only aggregate without any subscription source', () {
      final outcome = mergeAggregateSources(
        sources: const [],
        inlineNodes: const [
          AggregateInlineNodeSource(
            id: 'solo-1',
            tag: 'N1',
            definition: {
              'name': '自建节点',
              'type': 'vless',
              'server': 'solo.example.com',
              'port': 443,
            },
          ),
        ],
        enablePrefix: true,
        excludeAdNodes: false,
      );

      expect(outcome.hasProxies, isTrue);
      expect(outcome.report.totalProxies, 1);
      expect(outcome.report.inlineNodeCount, 1);
      expect(outcome.report.allSourcesMissing, isFalse);
      final doc = loadPlainYaml(outcome.yamlText!) as Map;
      final proxies = (doc['proxies'] as List).cast<Map>();
      expect(proxies.single['name'], 'N1 自建节点');
    });

    test('warns on UDP-incompatible aggregate front candidates', () {
      const candidates = [
        AggregateDialerCandidate(name: 'S1 HTTP前置', type: 'http'),
        AggregateDialerCandidate(name: 'S1 关UDP', type: 'ss', udp: false),
        AggregateDialerCandidate(name: 'S1 未声明UDP', type: 'vless'),
        AggregateDialerCandidate(name: 'S1 开UDP', type: 'vless', udp: true),
      ];
      expect(
        aggregateDialerUdpWarningOf(
          dialerTarget: 'S1 HTTP前置',
          landingDefinition: const {'type': 'socks5'},
          candidates: candidates,
        ),
        isNotNull,
      );
      expect(
        aggregateDialerUdpWarningOf(
          dialerTarget: 'S1 关UDP',
          landingDefinition: const {'type': 'vless'},
          candidates: candidates,
        ),
        isNotNull,
      );
      expect(
        aggregateDialerUdpWarningOf(
          dialerTarget: 'S1 未声明UDP',
          landingDefinition: const {'type': 'wireguard'},
          candidates: candidates,
        ),
        isNotNull,
      );
      expect(
        aggregateDialerUdpWarningOf(
          dialerTarget: 'S1 开UDP',
          landingDefinition: const {'type': 'wireguard'},
          candidates: candidates,
        ),
        isNull,
      );
    });

    test('roundtrips inlineNodes in aggregate_profiles.json for backup', () {
      final specs = {
        300: AggregateProfileSpec(
          profileId: 300,
          sources: const [AggregateSource(profileId: 1, tag: 'S1')],
          inlineNodes: const [
            AggregateInlineNodeSource(
              id: 'node-1',
              tag: 'N1',
              definition: {
                'name': '美西落地',
                'type': 'socks5',
                'server': '198.51.100.10',
                'port': 1080,
                'udp': true,
              },
              dialerProxy: 'S1 香港 01',
            ),
          ],
          lastReport: AggregateMergeReport(
            totalProxies: 6,
            perSourceCounts: const {1: 5},
            inlineNodeCount: 1,
            mergedAt: DateTime.utc(2026, 12, 30, 12, 0),
          ),
        ),
      };

      final encoded = encodeAggregateSpecsJson(specs);
      final decoded = decodeAggregateSpecsJson(encoded);
      expect(decoded, specs);
      expect(decoded[300]!.inlineNodes.single.dialerProxy, 'S1 香港 01');
      expect(decoded[300]!.totalSourceCount, 2);
      expect(decoded[300]!.allTags, {'S1', 'N1'});
    });

    test(
      'uses schema version 2, stays compatible with v1, and blocks higher versions',
      () {
        const specs = {
          10: AggregateProfileSpec(
            profileId: 10,
            sources: [AggregateSource(profileId: 1, tag: 'S1')],
          ),
        };
        final encoded = encodeAggregateSpecsJson(specs);
        expect(encoded, contains('"version":2'));

        final v2 = decodeAggregateSpecsJsonWithVersion(encoded);
        expect(v2.unsupportedVersion, isFalse);
        expect(v2.version, aggregateSpecsSchemaVersion);
        expect(v2.specs, specs);

        final v1Raw = encoded.replaceFirst('"version":2', '"version":1');
        final v1 = decodeAggregateSpecsJsonWithVersion(v1Raw);
        expect(v1.unsupportedVersion, isFalse);
        expect(v1.version, 1);
        expect(v1.specs, specs);

        final v3Raw = encoded.replaceFirst('"version":2', '"version":3');
        final v3 = decodeAggregateSpecsJsonWithVersion(v3Raw);
        expect(v3.unsupportedVersion, isTrue);
        expect(v3.version, 3);
        expect(v3.specs, isEmpty);
      },
    );

    test(
      'rejects cross-source mutual cycles and 3-node cycles symmetrically',
      () {
        const subA = '''
proxies:
  - name: "节点A"
    type: vless
    server: a.example.com
    port: 443
    dialer-proxy: "N1 节点B"
  - name: "前置正常"
    type: ss
    server: ok.example.com
    port: 8388
''';
        final outcome = mergeAggregateSources(
          sources: const [
            AggregateSourceInput(
              profileId: 1,
              label: 'SubA',
              tag: 'S1',
              normalizedYaml: subA,
            ),
          ],
          inlineNodes: const [
            AggregateInlineNodeSource(
              id: 'b',
              tag: 'N1',
              definition: {
                'name': '节点B',
                'type': 'vless',
                'server': 'b.example.com',
                'port': 443,
              },
              dialerProxy: 'S1 节点A',
            ),
            AggregateInlineNodeSource(
              id: 'c1',
              tag: 'N2',
              definition: {
                'name': '三环1',
                'type': 'trojan',
                'server': 'c1.example.com',
                'port': 443,
              },
              dialerProxy: 'c2',
            ),
            AggregateInlineNodeSource(
              id: 'c2',
              tag: 'N3',
              definition: {
                'name': '三环2',
                'type': 'trojan',
                'server': 'c2.example.com',
                'port': 443,
              },
              dialerProxy: 'c3',
            ),
            AggregateInlineNodeSource(
              id: 'c3',
              tag: 'N4',
              definition: {
                'name': '三环3',
                'type': 'trojan',
                'server': 'c3.example.com',
                'port': 443,
              },
              dialerProxy: 'c1',
            ),
            AggregateInlineNodeSource(
              id: 'ok-landing',
              tag: 'N5',
              definition: {
                'name': '正常落地',
                'type': 'socks5',
                'server': 'land.example.com',
                'port': 1080,
              },
              dialerProxy: 'S1 前置正常',
            ),
          ],
          enablePrefix: true,
          excludeAdNodes: false,
        );

        expect(outcome.hasProxies, isTrue);
        expect(outcome.report.droppedDialerCount, 5);
        final doc = loadPlainYaml(outcome.yamlText!) as Map;
        final proxies = (doc['proxies'] as List).cast<Map>();
        final byName = {for (final p in proxies) p['name'] as String: p};

        expect(byName['S1 节点A']?.containsKey('dialer-proxy'), isFalse);
        expect(byName['N1 节点B']?.containsKey('dialer-proxy'), isFalse);
        expect(byName['N2 三环1']?.containsKey('dialer-proxy'), isFalse);
        expect(byName['N3 三环2']?.containsKey('dialer-proxy'), isFalse);
        expect(byName['N4 三环3']?.containsKey('dialer-proxy'), isFalse);
        expect(byName['N5 正常落地']?['dialer-proxy'], 'S1 前置正常');
      },
    );

    test(
      'canonicalizes inline node definitions with fixed key order and stripped empty fields',
      () {
        final nodeA = AggregateInlineNodeSource(
          id: 'stable-1',
          tag: 'N1',
          definition: const {
            'udp': true,
            'port': 443,
            'emptyStr': '   ',
            'nullField': null,
            'emptyMap': <String, Object?>{},
            'emptyList': <Object?>[],
            'reality-opts': {'short-id': '0012', 'public-key': 'pk', 'x': ''},
            'type': 'vless',
            'server': 'node.example.com',
            'name': '东京落地',
          },
        );
        final nodeB = AggregateInlineNodeSource(
          id: 'stable-1',
          tag: 'N1',
          definition: const {
            'name': '东京落地',
            'type': 'vless',
            'server': 'node.example.com',
            'port': 443,
            'reality-opts': {'public-key': 'pk', 'short-id': '0012'},
            'udp': true,
          },
        );

        final yamlA = mergeAggregateSources(
          sources: const [],
          inlineNodes: [nodeA],
          enablePrefix: true,
          excludeAdNodes: false,
        ).yamlText;
        final yamlB = mergeAggregateSources(
          sources: const [],
          inlineNodes: [nodeB],
          enablePrefix: true,
          excludeAdNodes: false,
        ).yamlText;

        expect(yamlA, isNotNull);
        expect(yamlA, yamlB);

        final jsonA = encodeAggregateSpecsJson({
          1: AggregateProfileSpec(
            profileId: 1,
            sources: const [],
            inlineNodes: [nodeA],
          ),
        });
        final jsonB = encodeAggregateSpecsJson({
          1: AggregateProfileSpec(
            profileId: 1,
            sources: const [],
            inlineNodes: [nodeB],
          ),
        });
        expect(jsonA, jsonB);
        expect(jsonA, isNot(contains('emptyStr')));
        expect(jsonA, isNot(contains('nullField')));
        expect(jsonA, isNot(contains('emptyMap')));
        expect(jsonA, isNot(contains('emptyList')));
      },
    );

    test(
      'applies excludeAdNodes to inline node raw names and computes deduped final name preview',
      () {
        final outcome = mergeAggregateSources(
          sources: const [],
          inlineNodes: const [
            AggregateInlineNodeSource(
              id: 'ad-1',
              tag: 'N1',
              definition: {
                'name': '剩余流量：100GB',
                'type': 'ss',
                'server': 'ad.example.com',
                'port': 8388,
              },
            ),
            AggregateInlineNodeSource(
              id: 'ok-1',
              tag: 'N2',
              definition: {
                'name': '东京落地',
                'type': 'vless',
                'server': 'jp.example.com',
                'port': 443,
              },
            ),
          ],
          enablePrefix: true,
          excludeAdNodes: true,
        );

        expect(outcome.report.totalProxies, 1);
        expect(outcome.report.inlineNodeCount, 1);
        final doc = loadPlainYaml(outcome.yamlText!) as Map;
        final proxies = (doc['proxies'] as List).cast<Map>();
        expect(proxies.single['name'], 'N2 东京落地');

        final emptyInlineAdOnly = mergeAggregateSources(
          sources: const [],
          inlineNodes: const [
            AggregateInlineNodeSource(
              id: 'ad-only',
              tag: 'N1',
              definition: {
                'name': '剩余流量：100GB',
                'type': 'ss',
                'server': 'ad.example.com',
                'port': 8388,
              },
            ),
          ],
          enablePrefix: true,
          excludeAdNodes: true,
        );
        expect(emptyInlineAdOnly.hasProxies, isFalse);
        expect(
          shouldPreserveExistingAggregate(
            isNew: false,
            existingFilePresent: true,
            outcome: emptyInlineAdOnly,
          ),
          isTrue,
        );

        expect(
          previewAggregateFinalNodeName(
            rawName: '东京落地',
            tag: 'N1',
            enablePrefix: true,
            existingNames: const ['N1 东京落地'],
          ),
          'N1 东京落地 #2',
        );
      },
    );

    test(
      'sanitizes share links, secrets and definitions from log errors',
      () {
        final sanitized = sanitizeAggregateLogError(
          'failed to parse vless://11111111-2222-3333-4444-555555555555@example.com:443?security=reality#node '
          'uuid=abc-123 password:secret-pw "definition":{"server":"1.2.3.4","uuid":"xyz"}',
        );
        expect(sanitized, isNot(contains('vless://')));
        expect(sanitized, isNot(contains('11111111')));
        expect(sanitized, isNot(contains('abc-123')));
        expect(sanitized, isNot(contains('secret-pw')));
        expect(sanitized, isNot(contains('1.2.3.4')));
        expect(sanitized, contains('[redacted-link]'));
        expect(sanitized, contains('[redacted]'));
      },
    );
  });
}
