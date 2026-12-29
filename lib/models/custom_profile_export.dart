import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/custom_profile_issues.dart';
import 'package:fl_clash/models/models.dart';

String _safeExportFileName(String name) {
  final cleaned = name.trim().replaceAll(RegExp(r'[^\w.\-\u4e00-\u9fff]+'), '_');
  return cleaned.isEmpty ? 'item' : cleaned;
}

String _ruleSetExtension(RuleProviderFormat format) => switch (format) {
  RuleProviderFormat.mrs => 'mrs',
  RuleProviderFormat.text => 'txt',
  RuleProviderFormat.yaml => 'yaml',
};

Map<String, dynamic> buildCustomProfileExportDocument({
  required Profile profile,
  required List<CustomProxy> appProxies,
  required Map<int, String> proxyDialers,
  required List<ProxyGroup> proxyGroups,
  required List<Rule> rules,
  required List<Profile> allProfiles,
  required List<ClashProvider> allRuleProviders,
}) {
  final overrides = profile.overrides;
  final proxies = appProxiesPayload(
    appProxies,
    dialers: proxyDialers,
    groups: proxyGroups,
  );
  final usedProxyProviders = <String>{
    for (final group in proxyGroups) ...?group.use,
  };
  final profileByLabel = <String, Profile>{
    for (final item in allProfiles)
      if (item.type != ProfileType.custom) item.realLabel: item,
  };
  final proxyProviders = <String, dynamic>{};
  for (final label in usedProxyProviders) {
    final matched = profileByLabel[label];
    final options = overrides.proxyProviders[label]?.definition;
    final fileName = _safeExportFileName(label);
    if (matched != null &&
        matched.type == ProfileType.url &&
        matched.url.isNotEmpty) {
      proxyProviders[label] = <String, dynamic>{
        'type': 'http',
        'url': matched.url,
        'path': './providers/$fileName.yaml',
        'interval': matched.autoUpdateDuration.inSeconds,
        ...?options,
      };
    } else {
      proxyProviders[label] = <String, dynamic>{
        'type': 'file',
        'path': './providers/$fileName.yaml',
        ...?options,
      };
    }
  }

  final usedRuleProviders = <String>{
    for (final rule in rules) ...rule.ruleSets,
    ...overrides.ruleSets,
  };
  final ruleProviderByLabel = <String, ClashProvider>{
    for (final item in allRuleProviders) item.label: item,
  };
  final ruleProviders = <String, dynamic>{};
  for (final label in usedRuleProviders) {
    final provider = ruleProviderByLabel[label];
    if (provider == null) {
      continue;
    }
    final ext = _ruleSetExtension(provider.format);
    final fileName = _safeExportFileName(provider.label);
    if (provider.isRemote) {
      ruleProviders[provider.label] = <String, dynamic>{
        'type': 'http',
        'behavior': provider.behavior.name,
        'format': provider.format.name,
        'url': provider.url,
        'path': './ruleset/$fileName.$ext',
        'interval': 86400,
      };
    } else {
      ruleProviders[provider.label] = <String, dynamic>{
        'type': 'file',
        'behavior': provider.behavior.name,
        'format': provider.format.name,
        'path': './ruleset/$fileName.$ext',
      };
    }
  }

  final dns = overrides.dnsOverrideKeys.isEmpty
      ? null
      : overrides.dns.overrideJson(overrides.dnsOverrideKeys);
  final ntp = overrides.ntpOverrideKeys.isEmpty
      ? null
      : overrides.ntp.overrideJson(overrides.ntpOverrideKeys);
  final sniffer = overrides.snifferOverrideKeys.isEmpty
      ? null
      : overrides.sniffer.overrideJson(overrides.snifferOverrideKeys);
  final tun = overrides.tunOverrideKeys.isEmpty
      ? null
      : overrides.tun.overrideJson(overrides.tunOverrideKeys);

  return <String, dynamic>{
    if (dns != null && dns.isNotEmpty) 'dns': dns,
    if (ntp != null && ntp.isNotEmpty) 'ntp': ntp,
    if (sniffer != null && sniffer.isNotEmpty) 'sniffer': sniffer,
    if (tun != null && tun.isNotEmpty) 'tun': tun,
    if (proxies.isNotEmpty) 'proxies': proxies,
    if (proxyGroups.isNotEmpty)
      'proxy-groups': [for (final group in proxyGroups) group.definition],
    if (proxyProviders.isNotEmpty) 'proxy-providers': proxyProviders,
    if (ruleProviders.isNotEmpty) 'rule-providers': ruleProviders,
    'rules': [for (final rule in rules) rule.rawValue],
  };
}

String buildCustomProfileExportYaml({
  required Profile profile,
  required List<CustomProxy> appProxies,
  required Map<int, String> proxyDialers,
  required List<ProxyGroup> proxyGroups,
  required List<Rule> rules,
  required List<Profile> allProfiles,
  required List<ClashProvider> allRuleProviders,
}) {
  return yaml.encode(
    buildCustomProfileExportDocument(
      profile: profile,
      appProxies: appProxies,
      proxyDialers: proxyDialers,
      proxyGroups: proxyGroups,
      rules: rules,
      allProfiles: allProfiles,
      allRuleProviders: allRuleProviders,
    ),
  );
}
