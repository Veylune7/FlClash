import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/custom_profile_export.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'exports portable YAML with dialer-proxy, providers, overrides and rules',
    () {
      const customProfile = Profile(
        id: 100,
        type: ProfileType.custom,
        label: 'MyCustom',
        autoUpdateDuration: Duration(hours: 24),
        overrides: ProfileOverrides(
          dns: Dns(
            enable: true,
            enhancedMode: DnsMode.fakeIp,
            nameserver: ['https://dns.google/dns-query'],
          ),
          dnsOverrideKeys: {
            DnsOverrideKey.enable,
            DnsOverrideKey.enhancedMode,
            DnsOverrideKey.nameserver,
          },
          proxyProviders: {
            'AirportA': ProxyProviderOptions(
              proxyOverride: ProviderOverride(additionalPrefix: '[A] '),
            ),
          },
        ),
      );
      const urlSub = Profile(
        id: 200,
        type: ProfileType.url,
        label: 'AirportA',
        url: 'https://sub.example.com/clash.yaml',
        autoUpdateDuration: Duration(hours: 12),
      );
      const unusedSub = Profile(
        id: 201,
        type: ProfileType.url,
        label: 'UnusedSub',
        url: 'https://unused.example.com/clash.yaml',
        autoUpdateDuration: Duration(hours: 12),
      );
      const appProxies = [
        CustomProxy(
          id: 1,
          definition: {
            'name': 'JP-Landing',
            'type': 'vless',
            'server': 'jp.example.com',
            'port': 443,
          },
        ),
        CustomProxy(
          id: 2,
          definition: {
            'name': 'UnusedNode',
            'type': 'ss',
            'server': 'unused.example.com',
            'port': 8388,
          },
        ),
      ];
      const groups = [
        ProxyGroup(
          id: 10,
          name: 'Proxy',
          type: GroupType.Selector,
          proxies: ['JP-Landing', 'Front'],
        ),
        ProxyGroup(
          id: 11,
          name: 'Front',
          type: GroupType.URLTest,
          use: ['AirportA'],
        ),
      ];
      const rules = [
        Rule(
          id: 20,
          ruleAction: RuleAction.RULE_SET,
          ruleProvider: 'cn_domain',
          ruleTarget: 'DIRECT',
        ),
        Rule(id: 21, ruleAction: RuleAction.MATCH, ruleTarget: 'Proxy'),
      ];
      const ruleProviders = [
        ClashProvider(
          id: 30,
          label: 'cn_domain',
          url: 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/cn.mrs',
          behavior: RuleProviderBehavior.domain,
          format: RuleProviderFormat.mrs,
        ),
        ClashProvider(
          id: 31,
          label: 'unused_set',
          url: 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/ads.mrs',
        ),
      ];

      final yamlText = buildCustomProfileExportYaml(
        profile: customProfile,
        appProxies: appProxies,
        proxyDialers: const {1: 'Front'},
        proxyGroups: groups,
        rules: rules,
        allProfiles: const [customProfile, urlSub, unusedSub],
        allRuleProviders: ruleProviders,
      );

      final decoded = loadPlainYaml(yamlText) as Map;
      final exportedProxies = decoded['proxies'] as List;
      expect(exportedProxies, hasLength(1));
      expect((exportedProxies.first as Map)['name'], 'JP-Landing');
      expect((exportedProxies.first as Map)['dialer-proxy'], 'Front');

      final exportedProxyProviders = decoded['proxy-providers'] as Map;
      expect(exportedProxyProviders.keys, ['AirportA']);
      final airport = exportedProxyProviders['AirportA'] as Map;
      expect(airport['type'], 'http');
      expect(airport['url'], 'https://sub.example.com/clash.yaml');
      expect(airport['path'], './providers/AirportA.yaml');
      expect((airport['override'] as Map)['additional-prefix'], '[A] ');

      final exportedRuleProviders = decoded['rule-providers'] as Map;
      expect(exportedRuleProviders.keys, ['cn_domain']);
      final cn = exportedRuleProviders['cn_domain'] as Map;
      expect(cn['type'], 'http');
      expect(cn['format'], 'mrs');
      expect(cn['path'], './ruleset/cn_domain.mrs');

      final exportedDns = decoded['dns'] as Map;
      expect(exportedDns['enable'], isTrue);
      expect(exportedDns['enhanced-mode'], 'fake-ip');
      expect(decoded['rules'], ['RULE-SET,cn_domain,DIRECT', 'MATCH,Proxy']);
    },
  );

  test(
    'exports file-based providers with relative paths and omits cyclic dialer',
    () {
      const customProfile = Profile(
        id: 101,
        type: ProfileType.custom,
        label: 'LocalOnly',
        autoUpdateDuration: Duration(hours: 24),
      );
      const localSub = Profile(
        id: 202,
        type: ProfileType.file,
        label: 'Local Sub',
        autoUpdateDuration: Duration(hours: 24),
      );
      const appProxies = [
        CustomProxy(
          id: 1,
          definition: {
            'name': 'LoopNode',
            'type': 'ss',
            'server': 'loop.example.com',
            'port': 8388,
          },
        ),
      ];
      const groups = [
        ProxyGroup(
          id: 10,
          name: 'CycleGroup',
          type: GroupType.Selector,
          proxies: ['LoopNode'],
          use: ['Local Sub'],
        ),
      ];
      const rules = [
        Rule(
          id: 20,
          ruleAction: RuleAction.RULE_SET,
          ruleProvider: 'local_rules',
          ruleTarget: 'DIRECT',
        ),
        Rule(id: 21, ruleAction: RuleAction.MATCH, ruleTarget: 'CycleGroup'),
      ];
      const ruleProviders = [
        ClashProvider(
          id: 30,
          label: 'local_rules',
          behavior: RuleProviderBehavior.classical,
          format: RuleProviderFormat.yaml,
        ),
      ];

      final doc = buildCustomProfileExportDocument(
        profile: customProfile,
        appProxies: appProxies,
        proxyDialers: const {1: 'CycleGroup'},
        proxyGroups: groups,
        rules: rules,
        allProfiles: const [customProfile, localSub],
        allRuleProviders: ruleProviders,
      );

      final exportedProxies = doc['proxies'] as List;
      expect(exportedProxies, hasLength(1));
      expect((exportedProxies.first as Map).containsKey('dialer-proxy'), isFalse);

      final proxyProviders = doc['proxy-providers'] as Map;
      final local = proxyProviders['Local Sub'] as Map;
      expect(local['type'], 'file');
      expect(local['path'], './providers/Local_Sub.yaml');
      expect(local.containsKey('url'), isFalse);

      final ruleProvidersOut = doc['rule-providers'] as Map;
      final localRules = ruleProvidersOut['local_rules'] as Map;
      expect(localRules['type'], 'file');
      expect(localRules['path'], './ruleset/local_rules.yaml');
      expect(localRules.containsKey('url'), isFalse);
      expect(doc.containsKey('dns'), isFalse);
    },
  );
}
