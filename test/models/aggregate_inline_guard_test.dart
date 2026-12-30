import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/aggregate_profile.dart';
import 'package:fl_clash/models/custom_profile_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'keeps a clean cross-source dialer chain and reports droppedDialerCount 0',
    () {
      const subA = '''
proxies:
  - name: "香港 01"
    type: vless
    server: hk1.example.com
    port: 443
    udp: true
''';
      final outcome = mergeAggregateSources(
        sources: const [
          AggregateSourceInput(
            profileId: 10,
            label: 'SubA',
            tag: 'S1',
            normalizedYaml: subA,
          ),
        ],
        inlineNodes: const [
          AggregateInlineNodeSource(
            id: 'inline-relay',
            tag: 'N1',
            definition: {
              'name': '日本中转',
              'type': 'ss',
              'server': 'jp-relay.example.com',
              'port': 8388,
              'udp': true,
            },
            dialerProxy: 'S1 香港 01',
          ),
          AggregateInlineNodeSource(
            id: 'inline-landing',
            tag: 'N2',
            definition: {
              'name': '家宽落地',
              'type': 'socks5',
              'server': 'res.example.com',
              'port': 1080,
            },
            dialerProxy: 'inline-relay',
          ),
        ],
        enablePrefix: true,
        excludeAdNodes: false,
      );

      expect(outcome.hasProxies, isTrue);
      expect(outcome.report.droppedDialerCount, 0);
      final doc = loadPlainYaml(outcome.yamlText!) as Map;
      final proxies = (doc['proxies'] as List).cast<Map>();
      final byName = {for (final p in proxies) p['name'] as String: p};
      expect(byName['N1 日本中转']?['dialer-proxy'], 'S1 香港 01');
      expect(byName['N2 家宽落地']?['dialer-proxy'], 'N1 日本中转');
    },
  );

  test('compiles ad exclude filters that contain inline case flags', () {
    final pattern = compileAdExcludePattern();
    expect(pattern, isNotNull);
    expect(pattern!.hasMatch('剩余流量：100GB'), isTrue);
    expect(pattern.hasMatch('TRAFFIC left'), isTrue);
  });

  test('does not rewrite the recipe file when version is higher', () async {
    final dir = await Directory.systemTemp.createTemp('aggregate-recipe-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/aggregate_profiles.json');
    const original =
        '{"version":3,"profiles":[{"profileId":10,"sources":[{"profileId":1,"tag":"S1"}]}]}';
    await file.writeAsString(original);

    final decoded = decodeAggregateSpecsJsonWithVersion(original);
    expect(decoded.unsupportedVersion, isTrue);
    expect(decoded.specs[10]?.sources.single.tag, 'S1');

    final wrote = await writeAggregateProfilesJsonIfAllowed(
      path: file.path,
      contents: encodeAggregateSpecsJson(decoded.specs),
      writeBlocked: decoded.unsupportedVersion,
    );
    expect(wrote, isFalse);
    expect(await file.readAsString(), original);
  });

  test(
    'treats corrupt inline definitions as source failures and keeps them',
    () {
      final raw = {
        'version': 2,
        'profiles': [
          {
            'profileId': 40,
            'sources': [
              {'profileId': 1, 'tag': 'S1'},
            ],
            'inlineNodes': [
              {
                'id': 'bad-1',
                'tag': 'N9',
                'definition': {'name': '坏节点', 'server': 'bad.example.com'},
              },
            ],
          },
        ],
      };
      final decoded = decodeAggregateSpecsJson(json.encode(raw));
      final node = decoded[40]!.inlineNodes.single;
      expect(node.invalid, isTrue);
      expect(node.tag, 'N9');

      final encoded = encodeAggregateSpecsJson(decoded);
      expect(encoded, contains('"tag":"N9"'));
      expect(encoded, contains('bad.example.com'));

      final outcome = mergeAggregateSources(
        sources: const [
          AggregateSourceInput(
            profileId: 1,
            label: 'SubA',
            tag: 'S1',
            normalizedYaml: '''
proxies:
  - name: "香港 01"
    type: vless
    server: hk1.example.com
    port: 443
''',
          ),
        ],
        inlineNodes: decoded[40]!.inlineNodes,
        enablePrefix: true,
        excludeAdNodes: false,
      );
      expect(outcome.report.failedSources, ['N9']);
      expect(
        shouldPreserveExistingAggregate(
          isNew: false,
          existingFilePresent: true,
          outcome: outcome,
        ),
        isTrue,
      );
    },
  );

  test('treats reordered aggregate yaml as unchanged content', () {
    const left = '''
proxies:
  - type: ss
    name: N1 东京
    port: 8388
    server: jp.example.com
proxy-groups:
  - name: Proxy
    type: select
    proxies: [N1 东京]
rules:
  - MATCH,Proxy
''';
    const right = '''
rules:
  - MATCH,Proxy
proxy-groups:
  - proxies: [N1 东京]
    type: select
    name: Proxy
proxies:
  - server: jp.example.com
    port: 8388
    name: N1 东京
    type: ss
''';
    expect(aggregateYamlSemanticallyEqual(left, right), isTrue);
  });

  test('treats empty and null yaml fields as unchanged content', () {
    const left = '''
proxies:
  - name: N1 东京
    type: ss
    server: jp.example.com
    port: 8388
    udp: null
    plugin: ""
    plugin-opts: {}
    alpn: []
rules:
  - MATCH,Proxy
''';
    const right = '''
rules:
  - MATCH,Proxy
proxies:
  - port: 8388
    server: jp.example.com
    type: ss
    name: N1 东京
''';
    expect(aggregateYamlSemanticallyEqual(left, right), isTrue);
    expect(
      aggregateYamlSemanticallyEqual(
        right,
        right.replaceFirst('port: 8388', 'port: 8389'),
      ),
      isFalse,
    );
  });

  test(
    'lists broken chain nodes by short label for inline and subscription sources',
    () {
      const subA = '''
proxies:
  - name: "香港 01"
    type: vless
    server: hk1.example.com
    port: 443
    dialer-proxy: "已删除前置"
  - name: "香港 02"
    type: vless
    server: hk2.example.com
    port: 443
''';
      final outcome = mergeAggregateSources(
        sources: const [
          AggregateSourceInput(
            profileId: 10,
            label: 'SubA',
            tag: 'S1',
            normalizedYaml: subA,
          ),
        ],
        inlineNodes: const [
          AggregateInlineNodeSource(
            id: 'inline-landing',
            tag: 'N1',
            definition: {
              'name': '家宽落地',
              'type': 'socks5',
              'server': 'res.example.com',
              'port': 1080,
            },
            dialerProxy: 'missing-inline-hop',
          ),
        ],
        enablePrefix: true,
        excludeAdNodes: false,
      );

      expect(outcome.report.droppedDialerCount, 2);
      expect(outcome.report.brokenChainNodes, ['S1', 'N1']);
      final encoded = outcome.report.toJson();
      expect(encoded['brokenChainNodes'], ['S1', 'N1']);
      expect(AggregateMergeReport.fromJson(encoded).brokenChainNodes, [
        'S1',
        'N1',
      ]);
    },
  );

  test(
    'keeps a higher-version aggregate card when a profile entry fails to parse',
    () {
      const raw = '''
{"version":3,"profiles":[{"profileId":"42","sources":[{"profileId":1,"tag":"S1"}],"futureRecipe":{"keep":true}}]}
''';
      final item = (json.decode(raw) as Map)['profiles'] as List;
      expect(AggregateProfileSpec.fromJson(item.single), isNull);

      final decoded = decodeAggregateSpecsJsonWithVersion(raw);
      expect(decoded.unsupportedVersion, isTrue);
      expect(decoded.specs.containsKey(42), isTrue);
      expect(decoded.specs[42]!.preservedRaw, isNotNull);
      expect(decoded.specs[42]!.preservedRaw!['futureRecipe'], {'keep': true});

      final encoded = encodeAggregateSpecsJson(decoded.specs);
      expect(encoded, contains('"futureRecipe"'));
      expect(encoded, contains('"keep":true'));
      expect(encoded, contains('"profileId":"42"'));

      const current =
          '{"version":2,"profiles":[{"profileId":"42","sources":[{"profileId":1,"tag":"S1"}]}]}';
      expect(decodeAggregateSpecsJsonWithVersion(current).specs, isEmpty);
    },
  );
}
