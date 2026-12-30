import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/single_node_intake.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractYamlProxyDefinitions', () {
    test('extracts a single YAML proxy mapping and strips dialer-proxy', () {
      const raw = '''
name: JP-Landing
type: vless
server: jp.example.com
port: 443
uuid: 11111111-1111-1111-1111-111111111111
dialer-proxy: Front
''';
      final result = extractYamlProxyDefinitions(raw);
      expect(result, hasLength(1));
      expect(result.first['name'], 'JP-Landing');
      expect(result.first['type'], 'vless');
      expect(result.first.containsKey('dialer-proxy'), isFalse);
    });

    test('extracts proxies list from full Clash YAML document', () {
      const raw = '''
proxies:
  - name: NodeA
    type: ss
    server: a.example.com
    port: 8388
  - name: NodeB
    type: trojan
    server: b.example.com
    port: 443
''';
      final result = extractYamlProxyDefinitions(raw);
      expect(result, hasLength(2));
      expect(result.map((item) => item['name']), ['NodeA', 'NodeB']);
    });

    test('returns empty list on invalid YAML or missing type', () {
      expect(extractYamlProxyDefinitions('name: NoType\nserver: 1.1.1.1'), isEmpty);
      expect(extractYamlProxyDefinitions(':::broken::: ['), isEmpty);
    });
  });

  group('extractShareLinkLines and looksLikeYamlProxy', () {
    test('skips blank and comment lines when extracting links', () {
      const raw = '''
# comment
vless://uuid@example.com:443#JP

ss://YWVzLTEyOC1nY206cGFzcw@1.2.3.4:8388#HK
''';
      expect(extractShareLinkLines(raw), hasLength(2));
      expect(looksLikeYamlProxy(raw), isFalse);
    });

    test('detects YAML proxy definitions', () {
      expect(looksLikeYamlProxy('name: HK\ntype: ss\nserver: 1.2.3.4'), isTrue);
      expect(looksLikeYamlProxy('vless://a@b:443#n'), isFalse);
    });

    test('rejects non-share-link URI schemes like https, file or unknown', () {
      const raw = '''
https://example.com/sub.yaml
file:///etc/passwd
javascript://alert(1)
foo://bar
vless://uuid@example.com:443#JP
''';
      expect(extractShareLinkLines(raw), ['vless://uuid@example.com:443#JP']);
    });
  });

  group('dialerUdpWarningOf', () {
    final groups = [
      const ProxyGroup(
        id: 1,
        name: 'NoUdpGroup',
        type: GroupType.Selector,
        disableUDP: true,
      ),
      const ProxyGroup(id: 2, name: 'NormalGroup', type: GroupType.Selector),
    ];
    final proxies = [
      const CustomProxy(
        id: 10,
        definition: {'name': 'HttpFront', 'type': 'http', 'server': 'a.test'},
      ),
      const CustomProxy(
        id: 11,
        definition: {
          'name': 'SsNoUdp',
          'type': 'ss',
          'server': 'a.test',
          'udp': false,
        },
      ),
      const CustomProxy(
        id: 12,
        definition: {'name': 'SsDefault', 'type': 'ss', 'server': 'a.test'},
      ),
      const CustomProxy(
        id: 13,
        definition: {
          'name': 'SsWithUdp',
          'type': 'ss',
          'server': 'a.test',
          'udp': true,
        },
      ),
    ];

    test('warns when selected dialer group disables UDP', () {
      final warning = dialerUdpWarningOf(
        dialerTarget: 'NoUdpGroup',
        landingDefinition: const {'type': 'vless'},
        groups: groups,
        proxies: proxies,
      );
      expect(warning, isNotNull);
      expect(warning, contains('UDP'));
    });

    test('warns when dialer proxy is TCP-only or disables UDP', () {
      expect(
        dialerUdpWarningOf(
          dialerTarget: 'HttpFront',
          landingDefinition: const {'type': 'vless'},
          groups: groups,
          proxies: proxies,
        ),
        isNotNull,
      );
      expect(
        dialerUdpWarningOf(
          dialerTarget: 'SsNoUdp',
          landingDefinition: const {'type': 'vless'},
          groups: groups,
          proxies: proxies,
        ),
        isNotNull,
      );
    });

    test('warns when UDP-required landing uses proxy without udp: true', () {
      final warning = dialerUdpWarningOf(
        dialerTarget: 'SsDefault',
        landingDefinition: const {'type': 'wireguard'},
        groups: groups,
        proxies: proxies,
      );
      expect(warning, isNotNull);
      expect(warning, contains('wireguard'));
      expect(
        dialerUdpWarningOf(
          dialerTarget: 'SsWithUdp',
          landingDefinition: const {'type': 'wireguard'},
          groups: groups,
          proxies: proxies,
        ),
        isNull,
      );
    });

    test('returns null for normal group without disableUDP', () {
      expect(
        dialerUdpWarningOf(
          dialerTarget: 'NormalGroup',
          landingDefinition: const {'type': 'vless'},
          groups: groups,
          proxies: proxies,
        ),
        isNull,
      );
    });
  });

  group('buildSingleNodeSavePlan and loop detection', () {
    final profileGroups = [
      const ProxyGroup(
        id: 1,
        name: 'Proxy',
        type: GroupType.Selector,
        proxies: ['Auto', 'LandingGroup'],
      ),
      const ProxyGroup(
        id: 2,
        name: 'LandingGroup',
        type: GroupType.Selector,
        proxies: [],
      ),
      const ProxyGroup(
        id: 3,
        name: 'Auto',
        type: GroupType.URLTest,
        proxies: [],
      ),
    ];

    test('deduplicates conflicting names and binds landing dialer cleanly', () {
      final plan = buildSingleNodeSavePlan(
        definition: const {
          'name': 'JP',
          'type': 'vless',
          'server': 'jp.example.com',
          'port': 443,
        },
        preferredName: 'JP',
        role: SingleNodeRole.landing,
        existingProxies: const [
          CustomProxy(id: 99, definition: {'name': 'JP', 'type': 'ss'}),
        ],
        existingGroupNames: {'Proxy', 'LandingGroup', 'Auto'},
        profileGroups: profileGroups,
        existingDialers: const {},
        selectedGroupIds: {2},
        dialerTarget: 'Auto',
        proxyId: 1001,
      );
      expect(plan.isValid, isTrue);
      expect(plan.proxy!.id, 1001);
      expect(plan.proxy!.name, 'JP-01');
      expect(plan.dialerTarget, 'Auto');
      final landingGroup = plan.updatedGroups.firstWhere((g) => g.id == 2);
      expect(landingGroup.proxies, contains('JP-01'));
    });

    test('rejects direct and transitive dialer loops before saving', () {
      final directLoop = buildSingleNodeSavePlan(
        definition: const {'name': 'Exit', 'type': 'vless'},
        preferredName: 'Exit',
        role: SingleNodeRole.landing,
        existingProxies: const [],
        existingGroupNames: {'Proxy', 'LandingGroup', 'Auto'},
        profileGroups: profileGroups,
        existingDialers: const {},
        selectedGroupIds: {2},
        dialerTarget: 'LandingGroup',
        proxyId: 1002,
      );
      expect(directLoop.isValid, isFalse);
      expect(directLoop.error, contains('环路'));

      final transitiveLoop = buildSingleNodeSavePlan(
        definition: const {'name': 'Exit2', 'type': 'vless'},
        preferredName: 'Exit2',
        role: SingleNodeRole.landing,
        existingProxies: const [],
        existingGroupNames: {'Proxy', 'LandingGroup', 'Auto'},
        profileGroups: profileGroups,
        existingDialers: const {},
        selectedGroupIds: {2},
        dialerTarget: 'Proxy',
        proxyId: 1003,
      );
      expect(transitiveLoop.isValid, isFalse);
      expect(transitiveLoop.error, contains('环路'));
    });

    test('regular role ignores dialer target and appends to selected groups', () {
      final plan = buildSingleNodeSavePlan(
        definition: const {'name': 'DirectNode', 'type': 'ss'},
        preferredName: 'DirectNode',
        role: SingleNodeRole.regular,
        existingProxies: const [],
        existingGroupNames: {'Proxy'},
        profileGroups: profileGroups,
        existingDialers: const {},
        selectedGroupIds: {1, 3},
        dialerTarget: 'Auto',
        proxyId: 1004,
      );
      expect(plan.isValid, isTrue);
      expect(plan.dialerTarget, isNull);
      expect(
        plan.updatedGroups.firstWhere((g) => g.id == 1).proxies,
        contains('DirectNode'),
      );
      expect(
        plan.updatedGroups.firstWhere((g) => g.id == 3).proxies,
        contains('DirectNode'),
      );
    });
  });
}
