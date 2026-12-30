import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/custom_profile_template.dart';
import 'package:flutter/foundation.dart';

const _reservedProxyNames = <String>{
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
  'GLOBAL',
};

const _wellKnownPublicDnsHosts = <String>{
  '1.1.1.1',
  '1.0.0.1',
  '8.8.8.8',
  '8.8.4.4',
  '9.9.9.9',
  '223.5.5.5',
  '223.6.6.6',
  '119.29.29.29',
  '114.114.114.114',
  '180.76.76.76',
  'dns.alidns.com',
  'doh.pub',
  'dns.pub',
  'dns.google',
  'cloudflare-dns.com',
  'dns.quad9.net',
  'system',
  'dhcp',
};

final _proxyNameBlank = RegExp(r'[\r\n\t]+');
final _multiSpace = RegExp(r'\s+');
final _tagDomainPattern = RegExp(
  r'(?:\.(?:com|net|org|cn|io|me|cc|xyz|top|app|dev)\b|https?://|www\.)',
  caseSensitive: false,
);
final _tagAdPattern = RegExp(
  r'(?:机场|订阅|备用|官网|流量|剩余|到期|重置|维护|失联|公告|网址|套餐|返利)',
);
final _tagRegionPattern = RegExp(
  r'(?:香港|台湾|台灣|日本|新加坡|狮城|獅城|美国|美國|韩国|韓國|英国|英國|德国|德國|法国|法國|'
  r'(?<![A-Za-z])(?:HK|TW|JP|SG|US|USA|KR|UK|GB|DE|FR|CA|AU)(?![A-Za-z]))',
  caseSensitive: false,
);
final _tagMultiplierPatterns = <RegExp>[
  RegExp(r'倍率'),
  RegExp(r'(?<![A-Za-z0-9.])\d+(?:\.\d+)?\s*(?:[xX×]|倍)(?![A-Za-z0-9])'),
  RegExp(r'(?<![A-Za-z0-9])[xX×]\s*\d+(?:\.\d+)?(?![A-Za-z0-9.])'),
  RegExp(r'[\[\(（【]\s*\d+\.\d+\s*[\]\)）】]'),
];

@immutable
class AggregateSource {
  final int profileId;
  final String tag;

  const AggregateSource({required this.profileId, required this.tag});

  AggregateSource copyWith({int? profileId, String? tag}) => AggregateSource(
    profileId: profileId ?? this.profileId,
    tag: tag ?? this.tag,
  );

  Map<String, Object?> toJson() => {'profileId': profileId, 'tag': tag};

  static AggregateSource? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['profileId'];
    final tag = raw['tag'];
    if (id is! int || tag is! String || tag.trim().isEmpty) return null;
    return AggregateSource(profileId: id, tag: tag.trim());
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AggregateSource &&
          other.profileId == profileId &&
          other.tag == tag;

  @override
  int get hashCode => Object.hash(profileId, tag);
}

@immutable
class AggregateMergeReport {
  final int totalProxies;
  final Map<int, int> perSourceCounts;
  final int droppedDialerCount;
  final int skippedProxyProviders;
  final List<String> privateDnsSources;
  final List<String> hostsSources;
  final List<String> failedSources;
  final bool allSourcesMissing;
  final String lastError;
  final DateTime? mergedAt;

  const AggregateMergeReport({
    this.totalProxies = 0,
    this.perSourceCounts = const {},
    this.droppedDialerCount = 0,
    this.skippedProxyProviders = 0,
    this.privateDnsSources = const [],
    this.hostsSources = const [],
    this.failedSources = const [],
    this.allSourcesMissing = false,
    this.lastError = '',
    this.mergedAt,
  });

  bool get hasWarnings =>
      allSourcesMissing ||
      lastError.isNotEmpty ||
      droppedDialerCount > 0 ||
      skippedProxyProviders > 0 ||
      privateDnsSources.isNotEmpty ||
      hostsSources.isNotEmpty ||
      failedSources.isNotEmpty;

  AggregateMergeReport copyWith({
    int? totalProxies,
    Map<int, int>? perSourceCounts,
    int? droppedDialerCount,
    int? skippedProxyProviders,
    List<String>? privateDnsSources,
    List<String>? hostsSources,
    List<String>? failedSources,
    bool? allSourcesMissing,
    String? lastError,
    DateTime? mergedAt,
  }) => AggregateMergeReport(
    totalProxies: totalProxies ?? this.totalProxies,
    perSourceCounts: perSourceCounts ?? this.perSourceCounts,
    droppedDialerCount: droppedDialerCount ?? this.droppedDialerCount,
    skippedProxyProviders: skippedProxyProviders ?? this.skippedProxyProviders,
    privateDnsSources: privateDnsSources ?? this.privateDnsSources,
    hostsSources: hostsSources ?? this.hostsSources,
    failedSources: failedSources ?? this.failedSources,
    allSourcesMissing: allSourcesMissing ?? this.allSourcesMissing,
    lastError: lastError ?? this.lastError,
    mergedAt: mergedAt ?? this.mergedAt,
  );

  Map<String, Object?> toJson() => {
    'totalProxies': totalProxies,
    'perSourceCounts': {
      for (final entry in perSourceCounts.entries) '${entry.key}': entry.value,
    },
    'droppedDialerCount': droppedDialerCount,
    'skippedProxyProviders': skippedProxyProviders,
    'privateDnsSources': privateDnsSources,
    'hostsSources': hostsSources,
    'failedSources': failedSources,
    'allSourcesMissing': allSourcesMissing,
    'lastError': lastError,
    if (mergedAt != null) 'mergedAt': mergedAt!.toIso8601String(),
  };

  factory AggregateMergeReport.fromJson(Map<Object?, Object?> map) {
    final counts = <int, int>{};
    if (map['perSourceCounts'] case final Map rawCounts) {
      for (final entry in rawCounts.entries) {
        final id = int.tryParse('${entry.key}');
        final count = entry.value;
        if (id != null && count is num) {
          counts[id] = count.toInt();
        }
      }
    }
    List<String> strList(Object? raw) => [
      if (raw is List)
        for (final item in raw)
          if (item is String && item.isNotEmpty) item,
    ];
    final rawDate = map['mergedAt'];
    return AggregateMergeReport(
      totalProxies: (map['totalProxies'] as num?)?.toInt() ?? 0,
      perSourceCounts: counts,
      droppedDialerCount: (map['droppedDialerCount'] as num?)?.toInt() ?? 0,
      skippedProxyProviders:
          (map['skippedProxyProviders'] as num?)?.toInt() ?? 0,
      privateDnsSources: strList(map['privateDnsSources']),
      hostsSources: strList(map['hostsSources']),
      failedSources: strList(map['failedSources']),
      allSourcesMissing: map['allSourcesMissing'] == true,
      lastError: map['lastError'] is String ? map['lastError']! as String : '',
      mergedAt: rawDate is String ? DateTime.tryParse(rawDate) : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AggregateMergeReport &&
          other.totalProxies == totalProxies &&
          const MapEquality<int, int>().equals(
            other.perSourceCounts,
            perSourceCounts,
          ) &&
          other.droppedDialerCount == droppedDialerCount &&
          other.skippedProxyProviders == skippedProxyProviders &&
          const ListEquality<String>().equals(
            other.privateDnsSources,
            privateDnsSources,
          ) &&
          const ListEquality<String>().equals(
            other.hostsSources,
            hostsSources,
          ) &&
          const ListEquality<String>().equals(
            other.failedSources,
            failedSources,
          ) &&
          other.allSourcesMissing == allSourcesMissing &&
          other.lastError == lastError &&
          other.mergedAt == mergedAt;

  @override
  int get hashCode => Object.hash(
    totalProxies,
    const MapEquality<int, int>().hash(perSourceCounts),
    droppedDialerCount,
    skippedProxyProviders,
    const ListEquality<String>().hash(privateDnsSources),
    const ListEquality<String>().hash(hostsSources),
    const ListEquality<String>().hash(failedSources),
    allSourcesMissing,
    lastError,
    mergedAt,
  );
}

@immutable
class AggregateProfileSpec {
  final int profileId;
  final List<AggregateSource> sources;
  final bool enablePrefix;
  final bool excludeAdNodes;
  final AggregateMergeReport? lastReport;

  const AggregateProfileSpec({
    required this.profileId,
    required this.sources,
    this.enablePrefix = true,
    this.excludeAdNodes = false,
    this.lastReport,
  });

  Set<int> get sourceIds => {for (final s in sources) s.profileId};

  AggregateProfileSpec copyWith({
    int? profileId,
    List<AggregateSource>? sources,
    bool? enablePrefix,
    bool? excludeAdNodes,
    AggregateMergeReport? lastReport,
    bool clearReport = false,
  }) => AggregateProfileSpec(
    profileId: profileId ?? this.profileId,
    sources: sources ?? this.sources,
    enablePrefix: enablePrefix ?? this.enablePrefix,
    excludeAdNodes: excludeAdNodes ?? this.excludeAdNodes,
    lastReport: clearReport ? null : (lastReport ?? this.lastReport),
  );

  Map<String, Object?> toJson() => {
    'profileId': profileId,
    'sources': [for (final s in sources) s.toJson()],
    'enablePrefix': enablePrefix,
    'excludeAdNodes': excludeAdNodes,
    if (lastReport != null) 'lastReport': lastReport!.toJson(),
  };

  static AggregateProfileSpec? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final profileId = raw['profileId'];
    if (profileId is! int) return null;
    final rawSources = raw['sources'];
    final sources = <AggregateSource>[];
    if (rawSources is List) {
      final seen = <int>{};
      for (final item in rawSources) {
        final parsed = AggregateSource.fromJson(item);
        if (parsed != null && seen.add(parsed.profileId)) {
          sources.add(parsed);
        }
      }
    }
    final rawReport = raw['lastReport'];
    return AggregateProfileSpec(
      profileId: profileId,
      sources: List<AggregateSource>.unmodifiable(sources),
      enablePrefix: raw['enablePrefix'] != false,
      excludeAdNodes: raw['excludeAdNodes'] == true,
      lastReport: rawReport is Map<Object?, Object?>
          ? AggregateMergeReport.fromJson(rawReport)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AggregateProfileSpec &&
          other.profileId == profileId &&
          const ListEquality<AggregateSource>().equals(
            other.sources,
            sources,
          ) &&
          other.enablePrefix == enablePrefix &&
          other.excludeAdNodes == excludeAdNodes &&
          other.lastReport == lastReport;

  @override
  int get hashCode => Object.hash(
    profileId,
    const ListEquality<AggregateSource>().hash(sources),
    enablePrefix,
    excludeAdNodes,
    lastReport,
  );
}

@immutable
class AggregateSourceInput {
  final int profileId;
  final String label;
  final String tag;
  final String? normalizedYaml;
  final bool readFailed;

  const AggregateSourceInput({
    required this.profileId,
    required this.label,
    required this.tag,
    required this.normalizedYaml,
    this.readFailed = false,
  });
}

@immutable
class AggregateMergeOutcome {
  final String? yamlText;
  final AggregateMergeReport report;

  const AggregateMergeOutcome({required this.yamlText, required this.report});

  bool get hasProxies => yamlText != null && report.totalProxies > 0;
}

String defaultAggregateTag(int startIndex, {Set<String> taken = const {}}) {
  final lowered = {for (final item in taken) item.trim().toLowerCase()};
  var n = startIndex < 1 ? 1 : startIndex;
  while (lowered.contains('s$n')) {
    n++;
  }
  return 'S$n';
}

String? validateAggregateTag(
  String raw, {
  Set<String> existingTags = const {},
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return '短标签不能为空';
  }
  if (trimmed.length > 16) {
    return '短标签请控制在 16 个字符以内';
  }
  if (_proxyNameBlank.hasMatch(trimmed) || trimmed.contains(' ')) {
    return '短标签不能包含空格或换行';
  }
  final lower = trimmed.toLowerCase();
  if (existingTags.any((t) => t.trim().toLowerCase() == lower)) {
    return '短标签不能与同聚合内其他源重复';
  }
  if (_tagDomainPattern.hasMatch(trimmed)) {
    return '请避开域名片段（如 .com），以免触发脚本过滤规则';
  }
  if (_tagAdPattern.hasMatch(trimmed)) {
    return '请避开「机场/订阅/备用/流量」等词，以免触发广告过滤正则';
  }
  if (_tagRegionPattern.hasMatch(trimmed)) {
    return '请避开地区关键词（如 HK/日本/US），以免干扰地区分组匹配';
  }
  for (final pattern in _tagMultiplierPatterns) {
    if (pattern.hasMatch(trimmed)) {
      return '请避开倍率格式（如 2x/x2/[1.5]），以免误判为倍率徽章';
    }
  }
  return null;
}

String _normalizeProxyName(String raw) =>
    raw.replaceAll(_proxyNameBlank, ' ').replaceAll(_multiSpace, ' ').trim();

String _allocateUniqueName(String base, Set<String> used) {
  final normalized = _normalizeProxyName(base);
  final seed = normalized.isEmpty ? 'Node' : normalized;
  if (!_reservedProxyNames.contains(seed) && used.add(seed)) {
    return seed;
  }
  var index = 2;
  while (true) {
    final candidate = '$seed #$index';
    if (!_reservedProxyNames.contains(candidate) && used.add(candidate)) {
      return candidate;
    }
    index++;
  }
}

bool _isPrivateOrCustomDnsEntry(String raw) {
  final value = raw.trim().toLowerCase();
  if (value.isEmpty) return false;
  if (value.startsWith('system') || value.startsWith('dhcp')) return false;
  final withoutFragment = value.split('#').first.trim();
  final uri = Uri.tryParse(
    withoutFragment.contains('://') ? withoutFragment : 'udp://$withoutFragment',
  );
  final host = (uri?.host ?? withoutFragment).trim();
  if (host.isEmpty) return false;
  return !_wellKnownPublicDnsHosts.contains(host);
}

bool _hasPrivateDnsConfig(Map<Object?, Object?> dnsMap) {
  if (dnsMap['proxy-server-nameserver-policy'] case final Map policy
      when policy.isNotEmpty) {
    return true;
  }
  if (dnsMap['nameserver-policy'] case final Map policy when policy.isNotEmpty) {
    return true;
  }
  for (final key in const ['proxy-server-nameserver', 'nameserver']) {
    final value = dnsMap[key];
    if (value is List) {
      for (final item in value) {
        if (item is String && _isPrivateOrCustomDnsEntry(item)) {
          return true;
        }
      }
    }
  }
  return false;
}

Map<String, dynamic> _cloneProxyMap(Map<Object?, Object?> source) {
  Object? clone(Object? value) => switch (value) {
    Map<Object?, Object?> map => <String, dynamic>{
      for (final entry in map.entries) '${entry.key}': clone(entry.value),
    },
    List<Object?> list => [for (final item in list) clone(item)],
    _ => value,
  };
  return <String, dynamic>{
    for (final entry in source.entries) '${entry.key}': clone(entry.value),
  };
}

int _stripUnresolvedDialers(List<Map<String, dynamic>> proxies) {
  final names = <String>{
    for (final proxy in proxies)
      if (proxy['name'] is String)
        _normalizeProxyName(proxy['name']! as String),
  };
  var stripped = 0;
  for (final proxy in proxies) {
    final rawDialer = proxy['dialer-proxy'];
    if (rawDialer is! String) continue;
    final normalizedDialer = _normalizeProxyName(rawDialer);
    final selfName = proxy['name'] is String
        ? _normalizeProxyName(proxy['name']! as String)
        : '';
    if (normalizedDialer.isEmpty ||
        normalizedDialer == selfName ||
        !names.contains(normalizedDialer)) {
      proxy.remove('dialer-proxy');
      if (normalizedDialer.isNotEmpty) {
        stripped++;
      }
    }
  }
  return stripped;
}

bool shouldPreserveExistingAggregate({
  required bool isNew,
  required bool existingFilePresent,
  required AggregateMergeOutcome outcome,
}) {
  if (isNew || !existingFilePresent) return false;
  return !outcome.hasProxies || outcome.report.failedSources.isNotEmpty;
}

AggregateMergeOutcome mergeAggregateSources({
  required List<AggregateSourceInput> sources,
  required bool enablePrefix,
  required bool excludeAdNodes,
  DateTime? now,
}) {
  final adRegex = excludeAdNodes ? defaultAdExcludeRegex() : '';
  final adPattern = adRegex.isEmpty ? null : RegExp(adRegex);
  final usedNames = <String>{};
  final mergedProxies = <Map<String, dynamic>>[];
  final perSourceCounts = <int, int>{};
  final privateDnsSources = <String>[];
  final hostsSources = <String>[];
  final failedSources = <String>[];
  var droppedDialerCount = 0;
  var skippedProxyProviders = 0;

  for (final source in sources) {
    if (source.readFailed || source.normalizedYaml == null) {
      failedSources.add(source.label);
      perSourceCounts[source.profileId] = 0;
      continue;
    }
    final Object? decoded;
    try {
      decoded = loadPlainYaml(source.normalizedYaml!);
    } catch (_) {
      failedSources.add(source.label);
      perSourceCounts[source.profileId] = 0;
      continue;
    }
    if (decoded is! Map<Object?, Object?>) {
      failedSources.add(source.label);
      perSourceCounts[source.profileId] = 0;
      continue;
    }

    if (decoded['proxy-providers'] case final Map providers
        when providers.isNotEmpty) {
      skippedProxyProviders += providers.length;
    }
    if (decoded['hosts'] case final Map hosts when hosts.isNotEmpty) {
      hostsSources.add(source.label);
    }
    if (decoded['dns'] case final Map dnsMap when _hasPrivateDnsConfig(dnsMap)) {
      privateDnsSources.add(source.label);
    }

    final rawProxies = decoded['proxies'];
    final candidates = <Map<String, dynamic>>[];
    if (rawProxies is List) {
      for (final entry in rawProxies) {
        if (entry is! Map<Object?, Object?>) continue;
        final rawName = entry['name'];
        final rawType = entry['type'];
        if (rawName is! String || rawType is! String) continue;
        final normalizedName = _normalizeProxyName(rawName);
        if (normalizedName.isEmpty || rawType.trim().isEmpty) continue;
        if (adPattern != null && adPattern.hasMatch(normalizedName)) continue;
        final cloned = _cloneProxyMap(entry);
        cloned['name'] = normalizedName;
        candidates.add(cloned);
      }
    }

    droppedDialerCount += _stripUnresolvedDialers(candidates);

    final renameMap = <String, String>{};
    final renamedProxies = <Map<String, dynamic>>[];
    final cleanTag = source.tag.trim();
    for (final proxy in candidates) {
      final originalName = proxy['name']! as String;
      final baseName = enablePrefix && cleanTag.isNotEmpty
          ? '$cleanTag $originalName'
          : originalName;
      final finalName = _allocateUniqueName(baseName, usedNames);
      renameMap.putIfAbsent(originalName, () => finalName);
      proxy['name'] = finalName;
      renamedProxies.add(proxy);
    }

    for (final proxy in renamedProxies) {
      if (proxy['dialer-proxy'] case final String dialer) {
        final normalizedDialer = _normalizeProxyName(dialer);
        final mapped = renameMap[normalizedDialer];
        if (mapped != null) {
          proxy['dialer-proxy'] = mapped;
        }
      }
      mergedProxies.add(proxy);
    }
    perSourceCounts[source.profileId] = renamedProxies.length;
  }

  final report = AggregateMergeReport(
    totalProxies: mergedProxies.length,
    perSourceCounts: Map<int, int>.unmodifiable(perSourceCounts),
    droppedDialerCount: droppedDialerCount,
    skippedProxyProviders: skippedProxyProviders,
    privateDnsSources: List<String>.unmodifiable(privateDnsSources),
    hostsSources: List<String>.unmodifiable(hostsSources),
    failedSources: List<String>.unmodifiable(failedSources),
    allSourcesMissing: sources.isEmpty,
    lastError: mergedProxies.isEmpty
        ? (sources.isEmpty ? '所有源订阅均已被删除' : '合并结果无可用节点，已保留上一版配置')
        : '',
    mergedAt: now ?? DateTime.now(),
  );

  if (mergedProxies.isEmpty) {
    return AggregateMergeOutcome(yamlText: null, report: report);
  }

  final fallbackGroupName = _allocateUniqueName('Proxy', {...usedNames});
  final doc = <String, dynamic>{
    'proxies': mergedProxies,
    'proxy-groups': [
      <String, dynamic>{
        'name': fallbackGroupName,
        'type': 'select',
        'proxies': [for (final proxy in mergedProxies) proxy['name']!],
      },
    ],
    'rules': ['MATCH,$fallbackGroupName'],
  };
  return AggregateMergeOutcome(yamlText: yaml.encode(doc), report: report);
}

String encodeAggregateSpecsJson(Map<int, AggregateProfileSpec> specs) {
  final orderedKeys = specs.keys.toList()..sort();
  return json.encode({
    'version': 1,
    'profiles': [for (final key in orderedKeys) specs[key]!.toJson()],
  });
}

Map<int, AggregateProfileSpec> decodeAggregateSpecsJson(String raw) {
  if (raw.trim().isEmpty) return const {};
  try {
    final decoded = json.decode(raw);
    if (decoded is! Map) return const {};
    final list = decoded['profiles'];
    if (list is! List) return const {};
    final result = <int, AggregateProfileSpec>{};
    for (final item in list) {
      final spec = AggregateProfileSpec.fromJson(item);
      if (spec != null) {
        result[spec.profileId] = spec;
      }
    }
    return result;
  } catch (_) {
    return const {};
  }
}

Set<int> affectedAggregateProfileIds({
  required Map<int, AggregateProfileSpec> specs,
  required Set<int> changedSourceIds,
}) {
  if (changedSourceIds.isEmpty || specs.isEmpty) return const {};
  return {
    for (final entry in specs.entries)
      if (entry.value.sourceIds.any(changedSourceIds.contains)) entry.key,
  };
}
