import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/custom_profile_import.dart';
import 'package:fl_clash/models/models.dart';

const _metaRulesBase =
    'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo';

const _adFilterLabels = {
  'Remaining Traffic',
  'Expiry Date',
  'Traffic Reset',
  'Website & Notices',
};

class StandardRegionSpec {
  final String id;
  final String filterLabel;
  final String groupName;
  final String autoGroupName;
  final bool defaultSelected;

  const StandardRegionSpec({
    required this.id,
    required this.filterLabel,
    required this.groupName,
    required this.autoGroupName,
    this.defaultSelected = true,
  });
}

class StandardRuleSetSpec {
  final String label;
  final String url;
  final bool noResolve;

  const StandardRuleSetSpec({
    required this.label,
    required this.url,
    this.noResolve = false,
  });
}

class StandardServiceSpec {
  final String id;
  final String groupName;
  final String description;
  final List<StandardRuleSetSpec> ruleSets;
  final bool defaultSelected;
  final bool preferDirect;
  final bool avoidHongKong;
  final bool isReject;

  const StandardServiceSpec({
    required this.id,
    required this.groupName,
    required this.description,
    required this.ruleSets,
    this.defaultSelected = true,
    this.preferDirect = false,
    this.avoidHongKong = false,
    this.isReject = false,
  });
}

const standardRegionSpecs = [
  StandardRegionSpec(
    id: 'hk',
    filterLabel: 'Hong Kong',
    groupName: '香港节点',
    autoGroupName: '香港自动',
  ),
  StandardRegionSpec(
    id: 'tw',
    filterLabel: 'Taiwan',
    groupName: '台湾节点',
    autoGroupName: '台湾自动',
  ),
  StandardRegionSpec(
    id: 'jp',
    filterLabel: 'Japan',
    groupName: '日本节点',
    autoGroupName: '日本自动',
  ),
  StandardRegionSpec(
    id: 'sg',
    filterLabel: 'Singapore',
    groupName: '新加坡节点',
    autoGroupName: '新加坡自动',
  ),
  StandardRegionSpec(
    id: 'us',
    filterLabel: 'United States',
    groupName: '美国节点',
    autoGroupName: '美国自动',
  ),
  StandardRegionSpec(
    id: 'kr',
    filterLabel: 'South Korea',
    groupName: '韩国节点',
    autoGroupName: '韩国自动',
    defaultSelected: false,
  ),
  StandardRegionSpec(
    id: 'uk',
    filterLabel: 'United Kingdom',
    groupName: '英国节点',
    autoGroupName: '英国自动',
    defaultSelected: false,
  ),
];

const _privateDomainRuleSet = StandardRuleSetSpec(
  label: 'private_domain',
  url: '$_metaRulesBase/geosite/private.mrs',
);

const _privateIpRuleSet = StandardRuleSetSpec(
  label: 'private_ip',
  url: '$_metaRulesBase/geoip/private.mrs',
  noResolve: true,
);

const _cnDomainRuleSet = StandardRuleSetSpec(
  label: 'cn_domain',
  url: '$_metaRulesBase/geosite/cn.mrs',
);

const _cnIpRuleSet = StandardRuleSetSpec(
  label: 'cn_ip',
  url: '$_metaRulesBase/geoip/cn.mrs',
  noResolve: true,
);

const standardServiceSpecs = [
  StandardServiceSpec(
    id: 'adblock',
    groupName: '广告拦截',
    description: '拦截常见广告与追踪域名',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'ads_domain',
        url: '$_metaRulesBase/geosite/category-ads-all.mrs',
      ),
    ],
    isReject: true,
  ),
  StandardServiceSpec(
    id: 'ai',
    groupName: 'AI 服务',
    description: 'OpenAI / Claude / Gemini 等非大陆 AI 平台（默认避开香港）',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'ai_domain',
        url: '$_metaRulesBase/geosite/category-ai-!cn.mrs',
      ),
    ],
    avoidHongKong: true,
  ),
  StandardServiceSpec(
    id: 'youtube',
    groupName: 'YouTube',
    description: 'YouTube 视频与相关域名',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'youtube_domain',
        url: '$_metaRulesBase/geosite/youtube.mrs',
      ),
    ],
  ),
  StandardServiceSpec(
    id: 'github',
    groupName: 'GitHub',
    description: 'GitHub 代码托管与资源下载',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'github_domain',
        url: '$_metaRulesBase/geosite/github.mrs',
      ),
    ],
  ),
  StandardServiceSpec(
    id: 'telegram',
    groupName: 'Telegram',
    description: 'Telegram 域名与 IP 段',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'telegram_domain',
        url: '$_metaRulesBase/geosite/telegram.mrs',
      ),
      StandardRuleSetSpec(
        label: 'telegram_ip',
        url: '$_metaRulesBase/geoip/telegram.mrs',
        noResolve: true,
      ),
    ],
  ),
  StandardServiceSpec(
    id: 'netflix',
    groupName: 'Netflix',
    description: 'Netflix 流媒体域名与 IP',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'netflix_domain',
        url: '$_metaRulesBase/geosite/netflix.mrs',
      ),
      StandardRuleSetSpec(
        label: 'netflix_ip',
        url: '$_metaRulesBase/geoip/netflix.mrs',
        noResolve: true,
      ),
    ],
  ),
  StandardServiceSpec(
    id: 'spotify',
    groupName: 'Spotify',
    description: 'Spotify 音乐流媒体',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'spotify_domain',
        url: '$_metaRulesBase/geosite/spotify.mrs',
      ),
    ],
    defaultSelected: false,
  ),
  StandardServiceSpec(
    id: 'tiktok',
    groupName: 'TikTok',
    description: 'TikTok 国际版（默认避开香港）',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'tiktok_domain',
        url: '$_metaRulesBase/geosite/tiktok.mrs',
      ),
    ],
    defaultSelected: false,
    avoidHongKong: true,
  ),
  StandardServiceSpec(
    id: 'discord',
    groupName: 'Discord',
    description: 'Discord 语音与社区',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'discord_domain',
        url: '$_metaRulesBase/geosite/discord.mrs',
      ),
    ],
    defaultSelected: false,
  ),
  StandardServiceSpec(
    id: 'bilibili',
    groupName: 'Bilibili',
    description: '哔哩哔哩（默认优先直连）',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'bilibili_domain',
        url: '$_metaRulesBase/geosite/bilibili.mrs',
      ),
    ],
    defaultSelected: false,
    preferDirect: true,
  ),
  StandardServiceSpec(
    id: 'microsoft',
    groupName: 'Microsoft',
    description: '微软服务（默认优先直连）',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'microsoft_domain',
        url: '$_metaRulesBase/geosite/microsoft.mrs',
      ),
    ],
    preferDirect: true,
  ),
  StandardServiceSpec(
    id: 'apple',
    groupName: 'Apple',
    description: 'Apple 服务（默认优先直连）',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'apple_domain',
        url: '$_metaRulesBase/geosite/apple-cn.mrs',
      ),
    ],
    preferDirect: true,
  ),
  StandardServiceSpec(
    id: 'google',
    groupName: 'Google',
    description: 'Google 搜索与生态服务（默认避开香港）',
    ruleSets: [
      StandardRuleSetSpec(
        label: 'google_domain',
        url: '$_metaRulesBase/geosite/google.mrs',
      ),
      StandardRuleSetSpec(
        label: 'google_ip',
        url: '$_metaRulesBase/geoip/google.mrs',
        noResolve: true,
      ),
    ],
    avoidHongKong: true,
  ),
];

String regionFilterRegexOf(String filterLabel) {
  for (final filter in defaultFilters) {
    if (filter.label == filterLabel) {
      return filter.regex;
    }
  }
  return '';
}

String defaultAdExcludeRegex() {
  final parts = <String>[
    for (final filter in defaultFilters)
      if (_adFilterLabels.contains(filter.label)) '(?:${filter.regex})',
  ];
  return parts.join('|');
}

final _inlineRegexFlags = RegExp(r'\(\?[a-zA-Z-]+\)');

String stripInlineRegexFlags(String pattern) =>
    pattern.replaceAll(_inlineRegexFlags, '');

RegExp compileClashFilterRegExp(String pattern) {
  return RegExp(stripInlineRegexFlags(pattern), caseSensitive: false);
}

RegExp? compileAdExcludePattern() {
  final raw = defaultAdExcludeRegex();
  if (raw.isEmpty) return null;
  return compileClashFilterRegExp(raw);
}

class StandardTemplateOptions {
  final List<String> selectedProviderLabels;
  final bool addProviderPrefix;
  final Set<String> selectedRegionIds;
  final bool includeAutoRegionGroups;
  final bool excludeAdNodes;
  final Set<String> selectedServiceIds;
  final bool includeAntiLeakDns;

  const StandardTemplateOptions({
    required this.selectedProviderLabels,
    this.addProviderPrefix = true,
    required this.selectedRegionIds,
    this.includeAutoRegionGroups = true,
    this.excludeAdNodes = true,
    required this.selectedServiceIds,
    this.includeAntiLeakDns = true,
  });

  factory StandardTemplateOptions.defaults({
    required List<String> providerLabels,
  }) {
    return StandardTemplateOptions(
      selectedProviderLabels: providerLabels,
      addProviderPrefix: providerLabels.length >= 2,
      selectedRegionIds: {
        for (final region in standardRegionSpecs)
          if (region.defaultSelected) region.id,
      },
      selectedServiceIds: {
        for (final service in standardServiceSpecs)
          if (service.defaultSelected) service.id,
      },
    );
  }
}

String _uniqueRuleSetLabel(String desired, Set<String> taken) {
  var candidate = desired;
  for (var i = 1; !taken.add(candidate); i++) {
    candidate = '${desired}_$i';
  }
  return candidate;
}

String _shortProviderPrefix(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) {
    return '';
  }
  final compact = trimmed.length <= 12 ? trimmed : trimmed.substring(0, 12);
  return '[$compact] ';
}

class _RuleSetAllocator {
  _RuleSetAllocator({
    required Set<String> existingRuleProviderLabels,
    required this.existingRuleProviderUrls,
  }) : takenRuleLabels = {...existingRuleProviderLabels};

  final Set<String> takenRuleLabels;
  final Map<String, String> existingRuleProviderUrls;
  final resolvedRuleLabels = <String, String>{};
  final newRuleProviders = <ImportedProvider>[];

  String ensure(StandardRuleSetSpec spec) {
    if (resolvedRuleLabels[spec.url] case final cached?) {
      return cached;
    }
    if (existingRuleProviderUrls[spec.url] case final existing?) {
      resolvedRuleLabels[spec.url] = existing;
      return existing;
    }
    final label = _uniqueRuleSetLabel(spec.label, takenRuleLabels);
    resolvedRuleLabels[spec.url] = label;
    newRuleProviders.add((
      label: label,
      url: spec.url,
      ageSecretKey: '',
      content: '',
    ));
    return label;
  }
}

List<ProxyGroup> _standardTemplateGroups({
  required StandardTemplateOptions options,
  required List<String>? useProviders,
  required String? adExclude,
  required List<StandardRegionSpec> activeRegions,
  required List<StandardServiceSpec> activeServices,
}) {
  final regionSelectors = [
    for (final region in activeRegions) region.groupName,
  ];
  final nonHkRegionSelectors = [
    for (final region in activeRegions)
      if (region.id != 'hk') region.groupName,
  ];
  final hkRegionSelectors = [
    for (final region in activeRegions)
      if (region.id == 'hk') region.groupName,
  ];

  final groups = <ProxyGroup>[
    ProxyGroup(
      id: 0,
      name: '节点选择',
      type: GroupType.Selector,
      proxies: ['自动选择', ...regionSelectors, '手动选择', 'DIRECT'],
    ),
    ProxyGroup(
      id: 0,
      name: '自动选择',
      type: GroupType.URLTest,
      use: useProviders,
      includeAllProxies: true,
      excludeFilter: adExclude,
      url: defaultTestUrl,
      interval: 300,
      tolerance: 50,
    ),
    ProxyGroup(
      id: 0,
      name: '手动选择',
      type: GroupType.Selector,
      use: useProviders,
      includeAllProxies: true,
      excludeFilter: adExclude,
    ),
  ];

  for (final service in activeServices) {
    if (service.isReject) {
      continue;
    }
    final List<String> members;
    if (service.preferDirect) {
      members = ['DIRECT', '节点选择', ...regionSelectors, '手动选择'];
    } else if (service.avoidHongKong) {
      members = [
        ...nonHkRegionSelectors,
        '节点选择',
        ...hkRegionSelectors,
        '手动选择',
        'DIRECT',
      ];
    } else {
      members = ['节点选择', ...regionSelectors, '手动选择', 'DIRECT'];
    }
    groups.add(
      ProxyGroup(
        id: 0,
        name: service.groupName,
        type: GroupType.Selector,
        proxies: members,
      ),
    );
  }

  groups.add(
    const ProxyGroup(
      id: 0,
      name: '漏网之鱼',
      type: GroupType.Selector,
      proxies: ['节点选择', 'DIRECT', '手动选择'],
    ),
  );

  for (final region in activeRegions) {
    final regex = regionFilterRegexOf(region.filterLabel);
    final auto = options.includeAutoRegionGroups;
    groups.add(
      ProxyGroup(
        id: 0,
        name: region.groupName,
        type: GroupType.Selector,
        proxies: auto ? [region.autoGroupName] : null,
        use: useProviders,
        includeAllProxies: true,
        filter: regex,
        excludeFilter: adExclude,
      ),
    );
    if (!auto) continue;
    groups.add(
      ProxyGroup(
        id: 0,
        name: region.autoGroupName,
        type: GroupType.URLTest,
        use: useProviders,
        includeAllProxies: true,
        filter: regex,
        excludeFilter: adExclude,
        url: defaultTestUrl,
        interval: 300,
        tolerance: 50,
      ),
    );
  }
  return groups;
}

List<Rule> _standardTemplateRules({
  required _RuleSetAllocator allocator,
  required List<StandardServiceSpec> activeServices,
}) {
  final rules = <Rule>[];
  void addRuleSet(StandardRuleSetSpec spec, String target) {
    rules.add(
      Rule(
        id: 0,
        ruleAction: RuleAction.RULE_SET,
        ruleProvider: allocator.ensure(spec),
        ruleTarget: target,
        noResolve: spec.noResolve,
      ),
    );
  }

  for (final service in activeServices) {
    if (!service.isReject) continue;
    for (final spec in service.ruleSets) {
      addRuleSet(spec, 'REJECT');
    }
  }
  addRuleSet(_privateDomainRuleSet, 'DIRECT');
  addRuleSet(_privateIpRuleSet, 'DIRECT');
  for (final service in activeServices) {
    if (service.isReject) continue;
    for (final spec in service.ruleSets) {
      addRuleSet(spec, service.groupName);
    }
  }
  final cnDomainLabel = allocator.ensure(_cnDomainRuleSet);
  rules.add(
    Rule(
      id: 0,
      ruleAction: RuleAction.RULE_SET,
      ruleProvider: cnDomainLabel,
      ruleTarget: 'DIRECT',
    ),
  );
  addRuleSet(_cnIpRuleSet, 'DIRECT');
  rules.add(
    const Rule(id: 0, ruleAction: RuleAction.MATCH, ruleTarget: '漏网之鱼'),
  );
  return rules;
}

ProfileOverrides _standardTemplateOverrides({
  required StandardTemplateOptions options,
  required List<String> providers,
  required String cnDomainLabel,
}) {
  final providerOptions = <String, ProxyProviderOptions>{
    if (options.addProviderPrefix && providers.length >= 2)
      for (final label in providers)
        label: ProxyProviderOptions(
          proxyOverride: ProviderOverride(
            additionalPrefix: _shortProviderPrefix(label),
          ),
        ),
  };
  if (!options.includeAntiLeakDns) {
    return ProfileOverrides(proxyProviders: providerOptions);
  }
  return ProfileOverrides(
    dns: Dns(
      enable: true,
      enhancedMode: DnsMode.fakeIp,
      fakeIpRange: '198.18.0.1/16',
      respectRules: true,
      defaultNameserver: const ['223.5.5.5', '119.29.29.29'],
      nameserver: const [
        'https://dns.google/dns-query',
        'https://cloudflare-dns.com/dns-query',
      ],
      proxyServerNameserver: const [
        'https://doh.pub/dns-query',
        'https://dns.alidns.com/dns-query',
      ],
      directNameserver: const [
        'https://doh.pub/dns-query',
        'https://dns.alidns.com/dns-query',
      ],
      nameserverPolicy: {
        'rule-set:$cnDomainLabel':
            'https://doh.pub/dns-query, https://dns.alidns.com/dns-query',
      },
    ),
    dnsOverrideKeys: const {
      DnsOverrideKey.enable,
      DnsOverrideKey.enhancedMode,
      DnsOverrideKey.fakeIpRange,
      DnsOverrideKey.respectRules,
      DnsOverrideKey.defaultNameserver,
      DnsOverrideKey.nameserver,
      DnsOverrideKey.proxyServerNameserver,
      DnsOverrideKey.directNameserver,
      DnsOverrideKey.nameserverPolicy,
    },
    proxyProviders: providerOptions,
  );
}

CustomProfileImport buildStandardTemplateImport({
  required StandardTemplateOptions options,
  Map<String, String> existingRuleProviderUrls = const {},
  Set<String> existingRuleProviderLabels = const {},
}) {
  final allocator = _RuleSetAllocator(
    existingRuleProviderLabels: existingRuleProviderLabels,
    existingRuleProviderUrls: existingRuleProviderUrls,
  );
  final providers = [
    for (final label in options.selectedProviderLabels)
      if (label.trim().isNotEmpty) label.trim(),
  ];
  final activeRegions = [
    for (final region in standardRegionSpecs)
      if (options.selectedRegionIds.contains(region.id)) region,
  ];
  final activeServices = [
    for (final service in standardServiceSpecs)
      if (options.selectedServiceIds.contains(service.id)) service,
  ];
  final groups = _standardTemplateGroups(
    options: options,
    useProviders: providers.isEmpty ? null : providers,
    adExclude: options.excludeAdNodes ? defaultAdExcludeRegex() : null,
    activeRegions: activeRegions,
    activeServices: activeServices,
  );
  final rules = _standardTemplateRules(
    allocator: allocator,
    activeServices: activeServices,
  );
  final cnDomainLabel = allocator.resolvedRuleLabels[_cnDomainRuleSet.url]!;
  return (
    proxyProviders: const [],
    ruleProviders: allocator.newRuleProviders,
    proxies: const [],
    proxyGroups: groups,
    rules: rules,
    overrides: _standardTemplateOverrides(
      options: options,
      providers: providers,
      cnDomainLabel: cnDomainLabel,
    ),
    skipped: 0,
  );
}
