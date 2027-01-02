import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

String _yamlOf(List<Map<String, Object?>> proxies, {String extra = ''}) {
  final doc = writeYaml({'proxies': proxies});
  return extra.isEmpty ? doc : '$doc$extra';
}

AggregateSourceInput _source(
  int id,
  String tag,
  String label,
  String? yamlText, {
  String? readError,
}) => AggregateSourceInput(
  profileId: id,
  tag: tag,
  label: label,
  yamlText: yamlText,
  readError: readError,
);

Profile _profile(int id, ProfileType type, {String label = 'P'}) => Profile(
  id: id,
  type: type,
  label: label,
  autoUpdateDuration: defaultUpdateDuration,
);

void main() {
  final fixedNow = DateTime.utc(2027, 1, 2, 12, 0);

  group('mergeAggregateSources', () {
    test('whitelists proxies and strips dangerous top-level fields', () {
      final sourceYaml = _yamlOf(
        [
          {'name': 'HK 01', 'type': 'ss', 'server': 'hk.example.com', 'port': 443},
        ],
        extra: '''
external-controller: 0.0.0.0:9090
dns:
  enable: true
  nameserver:
    - https://dns.private.example.com/dns-query
hosts:
  internal.example.com: 10.0.0.2
proxy-providers:
  sub:
    type: http
''',
      );
      final outcome = mergeAggregateSources(
        inputs: [_source(1, 'A', 'AirportA', sourceYaml)],
        enablePrefix: true,
        now: fixedNow,
      );
      expect(outcome.succeeded, isTrue);
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      expect(doc.containsKey('external-controller'), isFalse);
      expect(doc.containsKey('dns'), isFalse);
      expect(doc.containsKey('hosts'), isFalse);
      expect(doc.containsKey('proxy-providers'), isFalse);
      expect(outcome.report.skippedProxyProviders, 1);
      expect(outcome.report.retainedDnsPolicySources, isEmpty);
      expect(outcome.report.dnsPolicyConflictSources, isEmpty);
      expect(outcome.report.privateDnsSources, ['A (AirportA)']);
      expect(outcome.report.hostsSources, ['A (AirportA)']);
      expect(outcome.report.totalProxies, 1);
    });

    test('deduplicates stably, checks reserved names case-insensitively, and escapes commas', () {
      final s1 = _yamlOf([
        {'name': 'direct', 'type': 'ss', 'server': 'a.example.com', 'port': 443},
        {'name': 'HK,01', 'type': 'ss', 'server': 'b.example.com', 'port': 443},
        {'name': 'HK,01', 'type': 'ss', 'server': 'c.example.com', 'port': 443},
      ]);
      final first = mergeAggregateSources(
        inputs: [_source(1, 'S1', 'One', s1)],
        enablePrefix: false,
        now: fixedNow,
      );
      final second = mergeAggregateSources(
        inputs: [_source(1, 'S1', 'One', s1)],
        enablePrefix: false,
        now: fixedNow,
      );
      expect(first.yamlText, second.yamlText);
      final doc = loadPlainYaml(first.yamlText!)! as Map<Object?, Object?>;
      final names = [
        for (final p in doc['proxies']! as List) (p as Map)['name'],
      ];
      expect(names, ['direct #2', 'HK\uff0c01', 'HK\uff0c01 #2']);

      final prefixed = mergeAggregateSources(
        inputs: [_source(1, 'S1', 'One', s1)],
        enablePrefix: true,
        now: fixedNow,
      );
      final pDoc = loadPlainYaml(prefixed.yamlText!)! as Map<Object?, Object?>;
      final pNames = [
        for (final p in pDoc['proxies']! as List) (p as Map)['name'],
      ];
      expect(pNames, ['S1 direct', 'S1 HK\uff0c01', 'S1 HK\uff0c01 #2']);
    });

    test('remaps dialer-proxy and overrides on enablePrefix toggle and tag rename', () {
      final yaml = _yamlOf([
        {'name': 'JP 01', 'type': 'ss', 'server': 'jp.example.com', 'port': 443},
        {
          'name': 'Exit 01',
          'type': 'vless',
          'server': 'exit.example.com',
          'port': 443,
          'dialer-proxy': 'A JP 01',
        },
        {
          'name': 'Ad remaining 100GB',
          'type': 'ss',
          'server': 'ad.example.com',
          'port': 443,
        },
      ]);
      final prevSpec = AggregateProfileSpec(
        profileId: 99,
        sources: const [AggregateSource(profileId: 1, tag: 'A')],
        enablePrefix: true,
        excludeAdNodes: false,
      );
      final offOutcome = mergeAggregateSources(
        inputs: [_source(1, 'A', 'One', yaml)],
        enablePrefix: false,
        excludeAdNodes: true,
        previousSpec: prevSpec,
        now: fixedNow,
      );
      expect(offOutcome.succeeded, isTrue);
      expect(offOutcome.report.filteredAdCount, 1);
      expect(offOutcome.report.remappedDialerCount, 1);
      expect(offOutcome.nameRemap['A JP 01'], 'JP 01');
      expect(offOutcome.nameRemap['A Exit 01'], 'Exit 01');
      final doc = loadPlainYaml(offOutcome.yamlText!)! as Map<Object?, Object?>;
      final proxies = (doc['proxies']! as List).cast<Map<Object?, Object?>>();
      expect(proxies[1]['dialer-proxy'], 'JP 01');

      final overrides = ProfileOverrides(
        landingProxies: const {'L1': LinkedProxy(name: 'A JP 01')},
        proxyExits: const {'A Exit 01': LinkedProxy(name: 'A JP 01')},
        dialerProxies: const {'A Exit 01': LinkedProxy(name: 'A JP 01')},
        tailscaleDialerProxy: 'A JP 01',
      );
      final remapped = remapAggregateOverridesDialers(
        overrides,
        offOutcome.nameRemap,
      );
      expect(remapped.landingProxies['L1']?.name, 'JP 01');
      expect(remapped.proxyExits['Exit 01']?.name, 'JP 01');
      expect(remapped.dialerProxies['Exit 01']?.name, 'JP 01');
      expect(remapped.tailscaleDialerProxy, 'JP 01');

      final renamedOutcome = mergeAggregateSources(
        inputs: [_source(1, 'B', 'One', yaml)],
        enablePrefix: true,
        previousSpec: prevSpec,
        now: fixedNow,
      );
      final rDoc =
          loadPlainYaml(renamedOutcome.yamlText!)! as Map<Object?, Object?>;
      final rProxies = (rDoc['proxies']! as List).cast<Map<Object?, Object?>>();
      expect(rProxies[1]['dialer-proxy'], 'B JP 01');
    });

    test('transitively drops multi-hop broken chains and keeps valid chains', () {
      final yaml = _yamlOf([
        {'name': 'Good', 'type': 'ss', 'server': 'g.example.com', 'port': 443},
        {
          'name': 'ViaDirect',
          'type': 'ss',
          'server': 'd.example.com',
          'port': 443,
          'dialer-proxy': 'direct',
        },
        {
          'name': 'Hop2',
          'type': 'ss',
          'server': 'h2.example.com',
          'port': 443,
          'dialer-proxy': 'Missing',
        },
        {
          'name': 'Hop1',
          'type': 'ss',
          'server': 'h1.example.com',
          'port': 443,
          'dialer-proxy': 'Hop2',
        },
      ]);
      final outcome = mergeAggregateSources(
        inputs: [_source(1, 'S1', 'One', yaml)],
        enablePrefix: false,
        now: fixedNow,
      );
      expect(outcome.succeeded, isTrue);
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      final proxies = (doc['proxies']! as List).cast<Map<Object?, Object?>>();
      expect([for (final p in proxies) p['name']], ['Good', 'ViaDirect']);
      expect(proxies[1]['dialer-proxy'], 'DIRECT');
      expect(outcome.report.droppedDialerCount, 2);
      expect(outcome.report.brokenChainNodes, ['Hop1', 'Hop2']);
      expect(outcome.report.perSourceCounts[1], 2);
      expect(outcome.report.totalProxies, 2);
    });

    test('rejects dialer cycles and reports when all nodes are filtered', () {
      final loopYaml = _yamlOf([
        {
          'name': 'A',
          'type': 'ss',
          'server': 'a.example.com',
          'port': 443,
          'dialer-proxy': 'B',
        },
        {
          'name': 'B',
          'type': 'ss',
          'server': 'b.example.com',
          'port': 443,
          'dialer-proxy': 'A',
        },
      ]);
      final loopOutcome = mergeAggregateSources(
        inputs: [_source(1, 'S1', 'One', loopYaml)],
        enablePrefix: false,
        now: fixedNow,
      );
      expect(loopOutcome.succeeded, isFalse);
      expect(loopOutcome.report.lastError, startsWith('dialer_loop:'));

      final adOnly = _yamlOf([
        {
          'name': 'traffic: 10GB',
          'type': 'ss',
          'server': 'ad.example.com',
          'port': 443,
        },
      ]);
      final filteredOutcome = mergeAggregateSources(
        inputs: [_source(1, 'S1', 'One', adOnly)],
        enablePrefix: false,
        excludeAdNodes: true,
        now: fixedNow,
      );
      expect(filteredOutcome.succeeded, isFalse);
      expect(filteredOutcome.report.filteredAdCount, 1);
      expect(filteredOutcome.report.lastError, 'all_nodes_filtered');
    });
  });

  group('dns nameserver-policy merge', () {
    test('retains single source policy while still stripping hosts', () {
      final sourceYaml = _yamlOf(
        [
          {
            'name': 'HK 01',
            'type': 'ss',
            'server': 'hk.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  enable: true
  nameserver-policy:
    '+.corp.example.com': 'https://dns1.example.com/dns-query'
hosts:
  internal.example.com: 10.0.0.2
''',
      );
      final outcome = mergeAggregateSources(
        inputs: [_source(1, 'A', 'Alpha', sourceYaml)],
        enablePrefix: true,
        now: fixedNow,
      );
      expect(outcome.succeeded, isTrue);
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      expect(doc.containsKey('hosts'), isFalse);
      final dns = doc['dns']! as Map<Object?, Object?>;
      expect(dns['nameserver-policy'], {
        '+.corp.example.com': ['https://dns1.example.com/dns-query'],
      });
      expect(outcome.report.retainedDnsPolicySources, ['A (Alpha)']);
      expect(outcome.report.dnsPolicyConflictSources, isEmpty);
      expect(outcome.report.privateDnsSources, isEmpty);
      expect(outcome.report.hostsSources, ['A (Alpha)']);
      expect(outcome.report.hasWarnings, isTrue);
      expect(
        outcome.report.copyWith(hostsSources: const []).hasWarnings,
        isFalse,
      );
    });

    test('expands and merges disjoint policies across sources', () {
      final s1 = _yamlOf(
        [
          {
            'name': 'HK 01',
            'type': 'ss',
            'server': 'hk.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy:
    'A.example.com, +.sub.example.com': 'https://dns1.example.com/dns-query'
    'geosite:cn,private':
      - 'https://dns1.example.com/dns-query'
''',
      );
      final s2 = _yamlOf(
        [
          {
            'name': 'US 01',
            'type': 'ss',
            'server': 'us.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy:
    '*.team.example.com':
      - 'https://dns2.example.com/dns-query'
    '+.SUB.example.com':
      - 'https://dns1.example.com/dns-query'
''',
      );
      final outcome = mergeAggregateSources(
        inputs: [
          _source(1, 'A', 'Alpha', s1),
          _source(2, 'B', 'Beta', s2),
        ],
        enablePrefix: true,
        now: fixedNow,
      );
      expect(outcome.succeeded, isTrue);
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      final dns = doc['dns']! as Map<Object?, Object?>;
      expect(dns['nameserver-policy'], {
        'a.example.com': ['https://dns1.example.com/dns-query'],
        '+.sub.example.com': ['https://dns1.example.com/dns-query'],
        'geosite:cn,private': ['https://dns1.example.com/dns-query'],
        '*.team.example.com': ['https://dns2.example.com/dns-query'],
      });
      expect(
        outcome.report.retainedDnsPolicySources,
        ['A (Alpha)', 'B (Beta)'],
      );
      expect(outcome.report.dnsPolicyConflictSources, isEmpty);
      expect(outcome.report.privateDnsSources, isEmpty);
      expect(outcome.report.hasWarnings, isFalse);
    });

    test('keeps first source on suffix conflict and reports conflict', () {
      final s1 = _yamlOf(
        [
          {
            'name': 'HK 01',
            'type': 'ss',
            'server': 'hk.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy:
    '+.corp.example.com':
      - 'https://dns1.example.com/dns-query'
''',
      );
      final s2 = _yamlOf(
        [
          {
            'name': 'US 01',
            'type': 'ss',
            'server': 'us.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy:
    '+.CORP.example.com':
      - 'https://dns2.example.com/dns-query'
''',
      );
      final outcome = mergeAggregateSources(
        inputs: [
          _source(1, 'A', 'Alpha', s1),
          _source(2, 'B', 'Beta', s2),
        ],
        enablePrefix: true,
        now: fixedNow,
      );
      expect(outcome.succeeded, isTrue);
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      final dns = doc['dns']! as Map<Object?, Object?>;
      expect(dns['nameserver-policy'], {
        '+.corp.example.com': ['https://dns1.example.com/dns-query'],
      });
      expect(
        outcome.report.dnsPolicyConflictSources,
        ['+.corp.example.com: A (Alpha) vs B (Beta)'],
      );
      expect(
        outcome.report.dnsPolicyConflictSources.join(','),
        isNot(contains('dns2.example.com')),
      );
      expect(outcome.report.hasWarnings, isTrue);
    });

    test('reports intra-source duplicate pattern conflict', () {
      final s1 = _yamlOf(
        [
          {
            'name': 'HK 01',
            'type': 'ss',
            'server': 'hk.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy:
    'a.example.com,+.sub.example.com': 'https://dns1.example.com/dns-query'
    '+.sub.example.com': 'https://dns2.example.com/dns-query'
''',
      );
      final outcome = mergeAggregateSources(
        inputs: [_source(1, 'A', 'Alpha', s1)],
        enablePrefix: true,
        now: fixedNow,
      );
      expect(outcome.succeeded, isTrue);
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      final dns = doc['dns']! as Map<Object?, Object?>;
      expect(dns['nameserver-policy'], {
        'a.example.com': ['https://dns1.example.com/dns-query'],
        '+.sub.example.com': ['https://dns1.example.com/dns-query'],
      });
      expect(
        outcome.report.dnsPolicyConflictSources,
        ['+.sub.example.com: A (Alpha)'],
      );
    });

    test(
      'ignores empty or invalid policy and leaves no-policy sources alone',
      () {
      final s1 = _yamlOf(
        [
          {
            'name': 'HK 01',
            'type': 'ss',
            'server': 'hk.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy: {}
''',
      );
      final s2 = _yamlOf(
        [
          {
            'name': 'US 01',
            'type': 'ss',
            'server': 'us.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy:
    '+.invalid.example.com': ''
    '+.num.example.com': 42
''',
      );
      final outcome = mergeAggregateSources(
        inputs: [
          _source(1, 'A', 'Alpha', s1),
          _source(2, 'B', 'Beta', s2),
        ],
        enablePrefix: true,
        now: fixedNow,
      );
      expect(outcome.succeeded, isTrue);
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      expect(doc.containsKey('dns'), isFalse);
      expect(outcome.report.retainedDnsPolicySources, isEmpty);
      expect(outcome.report.dnsPolicyConflictSources, isEmpty);
      expect(outcome.report.privateDnsSources, isEmpty);
    });

    test(
      'emits top-level dns.nameserver-policy and round-trips report',
      () {
      final sourceYaml = _yamlOf(
        [
          {
            'name': 'HK 01',
            'type': 'ss',
            'server': 'hk.example.com',
            'port': 443,
          },
        ],
        extra: '''
dns:
  nameserver-policy:
    '+.corp.example.com': 'https://dns1.example.com/dns-query'
''',
      );
      final outcome = mergeAggregateSources(
        inputs: [_source(1, 'A', 'Alpha', sourceYaml)],
        enablePrefix: true,
        now: fixedNow,
      );
      final doc = loadPlainYaml(outcome.yamlText!)! as Map<Object?, Object?>;
      expect(
        doc.keys,
        containsAll(['proxies', 'proxy-groups', 'rules', 'dns']),
      );
      final dns = doc['dns']! as Map<Object?, Object?>;
      expect(dns.keys, ['nameserver-policy']);

      const report = AggregateMergeReport(
        totalProxies: 1,
        retainedDnsPolicySources: ['A (Alpha)'],
        dnsPolicyConflictSources: ['+.corp.example.com: A (Alpha) vs B (Beta)'],
      );
      expect(AggregateMergeReport.fromJson(report.toJson()), report);
      final legacy = AggregateMergeReport.fromJson(const {
        'totalProxies': 1,
        'privateDnsSources': ['A (Alpha)'],
      });
      expect(legacy.privateDnsSources, ['A (Alpha)']);
      expect(legacy.retainedDnsPolicySources, isEmpty);
      expect(legacy.dnsPolicyConflictSources, isEmpty);
    });
  });

  group('multiplier compatibility and tag validation', () {
    test('keeps real node multiplier parsing intact with and without prefix', () {
      const expected = <(String, double?, ProxyMultiplierTier?)>[
        ('H [vless]\u7f8e\u56fd|AI|DMIT2|\u79fb\u52a8|\u8054\u901a|x6', 6, ProxyMultiplierTier.regular),
        ('H [ss]\u7f8e\u56fd|\u5bb6\u5bbd|ATT|\u7816\u7ebf1|x25', 25, ProxyMultiplierTier.high),
        ('M MNK - VIP\u00b9\u7f8e\u56fd01- 2x', 2, ProxyMultiplierTier.regular),
        ('[Hy2] \u7f8e\u56fd Wave6', null, null),
        ('[ss] \u7f8e\u56fd DMIT2', null, null),
        ('HK x86', null, null),
        ('US x64', null, null),
      ];
      for (final (name, rate, tier) in expected) {
        for (final candidate in [name, 'S1 $name']) {
          final parsed = parseProxyMultiplier(candidate);
          expect(parsed?.value, rate, reason: candidate);
          expect(parsed?.tier, tier, reason: candidate);
        }
      }
      expect(
        validateAggregateTag('2x'),
        AggregateTagIssue.looksLikeMultiplier,
      );
      expect(
        validateAggregateTag('x6'),
        AggregateTagIssue.looksLikeMultiplier,
      );
      expect(validateAggregateTag('Wave6'), isNull);
      expect(validateAggregateTag('DMIT2'), isNull);
      expect(validateAggregateTag('x86'), isNull);
      expect(validateAggregateTag('S1'), isNull);
    });
  });

  group('source validation and sanitization', () {
    test('rejects self, duplicate, custom, nested, and cycle references', () {
      final profiles = {
        1: _profile(1, ProfileType.url, label: 'Sub1'),
        2: _profile(2, ProfileType.file, label: 'Sub2'),
        3: _profile(3, ProfileType.custom, label: 'Custom'),
        10: _profile(10, ProfileType.file, label: 'AggA'),
        20: _profile(20, ProfileType.file, label: 'AggB'),
      };
      final specs = {
        10: const AggregateProfileSpec(
          profileId: 10,
          sources: [AggregateSource(profileId: 1, tag: 'S1')],
        ),
      };
      expect(
        validateAggregateSources(
          profileId: 20,
          sources: const [],
          profilesById: profiles,
          existingSpecs: specs,
        ),
        AggregateSourceIssue.empty,
      );
      expect(
        validateAggregateSources(
          profileId: 20,
          sources: const [AggregateSource(profileId: 20, tag: 'S1')],
          profilesById: profiles,
          existingSpecs: specs,
        ),
        AggregateSourceIssue.selfReference,
      );
      expect(
        validateAggregateSources(
          profileId: 20,
          sources: const [
            AggregateSource(profileId: 1, tag: 'S1'),
            AggregateSource(profileId: 1, tag: 'S2'),
          ],
          profilesById: profiles,
          existingSpecs: specs,
        ),
        AggregateSourceIssue.duplicateSource,
      );
      expect(
        validateAggregateSources(
          profileId: 20,
          sources: const [AggregateSource(profileId: 3, tag: 'S1')],
          profilesById: profiles,
          existingSpecs: specs,
        ),
        AggregateSourceIssue.customProfile,
      );
      expect(
        validateAggregateSources(
          profileId: 20,
          sources: const [AggregateSource(profileId: 10, tag: 'S1')],
          profilesById: profiles,
          existingSpecs: specs,
        ),
        AggregateSourceIssue.nestedAggregate,
      );
      expect(
        validateAggregateSources(
          profileId: 1,
          sources: const [AggregateSource(profileId: 2, tag: 'S1')],
          profilesById: profiles,
          existingSpecs: specs,
        ),
        AggregateSourceIssue.usedByOtherAggregate,
      );
    });

    test('redacts URL tokens, quoted/unquoted fields, and multiline definitions', () {
      const raw = '''
fetch failed: https://sub.example.com/api?token=topsecret123
link: vless://11111111-2222-3333-4444-555555555555@a.test:443?pbk=pubk#n
{"password":"json-pw","username":"alice","short-id":"abcd"}
password: "yaml-double"
password: 'yaml-single'
public-key: unquoted-pub
definition: {name: "secret", password: "inner"}
definition:
  type: trojan
  password: nested-yaml-password
definition: |
  server: hidden.example.com
  password: scalar-password
after: keep-me
''';
      final sanitized = sanitizeAggregateLogError(raw);
      for (final secret in [
        'topsecret123',
        '11111111-2222-3333-4444-555555555555',
        'json-pw',
        'alice',
        'abcd',
        'yaml-double',
        'yaml-single',
        'unquoted-pub',
        'inner',
        'nested-yaml-password',
        'scalar-password',
      ]) {
        expect(sanitized, isNot(contains(secret)), reason: secret);
      }
      expect(sanitized, contains('[redacted-link]'));
      expect(sanitized, contains('after: keep-me'));
    });

    test('round-trips spec JSON and parses legacy migration notice', () {
      final spec = AggregateProfileSpec(
        profileId: 42,
        sources: const [AggregateSource(profileId: 1, tag: 'A')],
        invalidSources: const [
          AggregateInvalidSource(profileId: 2, tag: 'B', label: 'Gone'),
        ],
        enablePrefix: false,
        excludeAdNodes: true,
        migrationInlineNodes: const ['N1 (Landing)'],
        lastReport: AggregateMergeReport(
          totalProxies: 3,
          filteredAdCount: 1,
          perSourceCounts: const {1: 3},
          mergedAt: fixedNow,
        ),
      );
      final parsed = AggregateProfileSpec.fromJsonString(spec.toJsonString());
      expect(parsed, spec);

      final notice = AggregateMigrationNotice.tryParse(
        '{"status":"migrated","migratedCount":1,"droppedInlineItems":[{"profileId":42,"label":"Agg","inlineNodes":["N1"]}],"unmigrated":[{"profileId":43,"label":"OnlyInline","reason":"inline_only","inlineNodes":["N2"]}]}',
      );
      expect(notice?.hasActionableNotice, isTrue);
      expect(notice?.allDroppedInlineNodes, ['N1', 'N2']);
    });
  });

  group('AggregateRebuildCoordinator', () {
    test('debounces and serializes concurrent rebuilds without overlap', () async {
      final batches = <Set<int>>[];
      var active = 0;
      var maxActive = 0;
      final firstStarted = Completer<void>();
      final releaseFirst = Completer<void>();

      final coordinator = AggregateRebuildCoordinator(
        debounce: const Duration(milliseconds: 20),
        onRun: (ids) async {
          active++;
          if (active > maxActive) maxActive = active;
          batches.add(Set<int>.of(ids));
          if (batches.length == 1) {
            firstStarted.complete();
            await releaseFirst.future;
          }
          active--;
        },
      );
      addTearDown(coordinator.dispose);

      coordinator.schedule([1]);
      coordinator.schedule([2, 1]);
      await firstStarted.future;
      expect(batches, [
        {1, 2},
      ]);

      coordinator.schedule([3]);
      coordinator.schedule([4]);
      releaseFirst.complete();
      await coordinator.idle;

      expect(maxActive, 1);
      expect(batches, [
        {1, 2},
        {3, 4},
      ]);
    });
  });
}
