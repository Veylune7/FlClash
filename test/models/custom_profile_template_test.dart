import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/config.dart';
import 'package:fl_clash/models/custom_profile_template.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('regionFilterRegexOf and defaultAdExcludeRegex', () {
    test('reuses exact regexes from FlClash defaultFilters', () {
      for (final region in standardRegionSpecs) {
        final expected = defaultFilters
            .firstWhere((item) => item.label == region.filterLabel)
            .regex;
        expect(regionFilterRegexOf(region.filterLabel), expected);
      }
      final adRegex = defaultAdExcludeRegex();
      expect(adRegex, contains('剩余'));
      expect(adRegex, contains('到期'));
      expect(adRegex, contains('重置'));
      expect(adRegex, contains('官网'));
    });
  });

  group('buildStandardTemplateImport', () {
    test('builds region groups, services, rules in dependency order and DNS', () {
      final generated = buildStandardTemplateImport(
        options: StandardTemplateOptions.defaults(
          providerLabels: const ['SubA', 'SubB'],
        ),
      );

      final groupNames = [for (final g in generated.proxyGroups) g.name];
      expect(groupNames, containsAll([
        '节点选择',
        '自动选择',
        '手动选择',
        'AI 服务',
        'YouTube',
        'Google',
        '漏网之鱼',
        '香港节点',
        '香港自动',
        '日本节点',
        '日本自动',
      ]));

      final aiGroup = generated.proxyGroups.firstWhere((g) => g.name == 'AI 服务');
      expect(aiGroup.proxies!.indexOf('日本节点'), lessThan(aiGroup.proxies!.indexOf('香港节点')));

      final appleGroup = generated.proxyGroups.firstWhere((g) => g.name == 'Apple');
      expect(appleGroup.proxies!.first, 'DIRECT');

      final hkGroup = generated.proxyGroups.firstWhere((g) => g.name == '香港节点');
      expect(hkGroup.use, ['SubA', 'SubB']);
      expect(hkGroup.filter, regionFilterRegexOf('Hong Kong'));
      expect(hkGroup.excludeFilter, defaultAdExcludeRegex());

      final ruleProviders = [for (final r in generated.rules) r.ruleProvider];
      expect(
        ruleProviders.indexOf('youtube_domain'),
        lessThan(ruleProviders.indexOf('google_domain')),
      );
      expect(
        ruleProviders.indexOf('ai_domain'),
        lessThan(ruleProviders.indexOf('google_domain')),
      );
      expect(generated.rules.last.ruleAction, RuleAction.MATCH);
      expect(generated.rules.last.ruleTarget, '漏网之鱼');

      expect(
        generated.overrides.proxyProviders['SubA']?.proxyOverride.additionalPrefix,
        '[SubA] ',
      );
      expect(
        generated.overrides.proxyProviders['SubB']?.proxyOverride.additionalPrefix,
        '[SubB] ',
      );
      expect(generated.overrides.dns.enable, isTrue);
      expect(generated.overrides.dnsOverrideKeys, contains(DnsOverrideKey.nameserverPolicy));
      expect(
        generated.overrides.dns.nameserverPolicy.keys,
        contains('rule-set:cn_domain'),
      );
    });

    test('reuses existing rule providers by URL and avoids duplicate creation', () {
      const existingCnUrl =
          'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/cn.mrs';
      final generated = buildStandardTemplateImport(
        options: const StandardTemplateOptions(
          selectedProviderLabels: ['SingleSub'],
          addProviderPrefix: true,
          selectedRegionIds: {'hk'},
          includeAutoRegionGroups: false,
          excludeAdNodes: false,
          selectedServiceIds: {'ai'},
          includeAntiLeakDns: true,
        ),
        existingRuleProviderUrls: {existingCnUrl: 'my_cn'},
        existingRuleProviderLabels: {'my_cn'},
      );

      expect(
        generated.ruleProviders.any((item) => item.url == existingCnUrl),
        isFalse,
      );
      expect(
        generated.rules.any((rule) => rule.ruleProvider == 'my_cn'),
        isTrue,
      );
      expect(
        generated.overrides.dns.nameserverPolicy.keys,
        contains('rule-set:my_cn'),
      );
      expect(generated.overrides.proxyProviders, isEmpty);
      expect(
        generated.proxyGroups.any((g) => g.name == '香港自动'),
        isFalse,
      );
    });
  });
}
