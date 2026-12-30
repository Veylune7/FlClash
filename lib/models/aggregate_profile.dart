import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/custom_profile_issues.dart';
import 'package:fl_clash/models/custom_profile_template.dart';
import 'package:flutter/foundation.dart';

const aggregateSpecsSchemaVersion = 2;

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
final _tagAdPattern = RegExp(r'(?:机场|订阅|备用|官网|流量|剩余|到期|重置|维护|失联|公告|网址|套餐|返利)');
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
class AggregateInlineNodeSource {
  final String id;
  final String tag;
  final Map<String, dynamic> definition;
  final String? dialerProxy;
  final bool invalid;
  final Map<String, Object?>? preservedRaw;

  const AggregateInlineNodeSource({
    required this.id,
    required this.tag,
    required this.definition,
    this.dialerProxy,
    this.invalid = false,
    this.preservedRaw,
  });

  factory AggregateInlineNodeSource.preservedInvalid(
    Map<Object?, Object?> raw, {
    required int index,
  }) {
    final idRaw = raw['id']?.toString().trim() ?? '';
    final tagRaw = raw['tag']?.toString().trim() ?? '';
    return AggregateInlineNodeSource(
      id: idRaw.isEmpty ? 'invalid-$index' : idRaw,
      tag: tagRaw.isEmpty ? '无效' : tagRaw,
      definition: const {},
      invalid: true,
      preservedRaw: {
        for (final entry in raw.entries) '${entry.key}': entry.value,
      },
    );
  }

  String get name {
    final raw = _normalizeProxyName(definition['name']?.toString() ?? '');
    if (raw.isNotEmpty) return raw;
    return type.isEmpty ? 'Node' : type;
  }

  String get type => (definition['type']?.toString() ?? '').trim();

  String? get address {
    final server = definition['server']?.toString().trim() ?? '';
    if (server.isEmpty) return null;
    final port = definition['port'];
    return port == null ? server : '$server:$port';
  }

  AggregateInlineNodeSource copyWith({
    String? id,
    String? tag,
    Map<String, dynamic>? definition,
    String? dialerProxy,
    bool clearDialerProxy = false,
    bool? invalid,
    Map<String, Object?>? preservedRaw,
  }) => AggregateInlineNodeSource(
    id: id ?? this.id,
    tag: tag ?? this.tag,
    definition: definition ?? this.definition,
    dialerProxy: clearDialerProxy ? null : (dialerProxy ?? this.dialerProxy),
    invalid: invalid ?? this.invalid,
    preservedRaw: preservedRaw ?? this.preservedRaw,
  );

  Map<String, Object?> toJson() {
    if (invalid && preservedRaw != null) {
      return Map<String, Object?>.from(preservedRaw!);
    }
    final canonicalDef = canonicalizeProxyDefinition(definition)
      ..remove('dialer-proxy');
    return {
      'id': id,
      'tag': tag,
      'definition': canonicalDef,
      if (dialerProxy != null && dialerProxy!.trim().isNotEmpty)
        'dialerProxy': dialerProxy!.trim(),
    };
  }

  static AggregateInlineNodeSource? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final tag = raw['tag'];
    final rawDef = raw['definition'];
    if (id is! String ||
        id.trim().isEmpty ||
        tag is! String ||
        tag.trim().isEmpty ||
        rawDef is! Map<Object?, Object?>) {
      return null;
    }
    final cloned = canonicalizeProxyDefinition(rawDef);
    final rawType = cloned['type']?.toString().trim() ?? '';
    if (rawType.isEmpty) return null;
    final legacyDialer = cloned.remove('dialer-proxy')?.toString().trim();
    final explicitDialer = raw['dialerProxy'] is String
        ? (raw['dialerProxy']! as String).trim()
        : null;
    final dialer = explicitDialer != null && explicitDialer.isNotEmpty
        ? explicitDialer
        : (legacyDialer != null && legacyDialer.isNotEmpty
              ? legacyDialer
              : null);
    return AggregateInlineNodeSource(
      id: id.trim(),
      tag: tag.trim(),
      definition: cloned,
      dialerProxy: dialer,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AggregateInlineNodeSource &&
          other.id == id &&
          other.tag == tag &&
          other.dialerProxy == dialerProxy &&
          other.invalid == invalid &&
          const DeepCollectionEquality().equals(other.definition, definition) &&
          const DeepCollectionEquality().equals(
            other.preservedRaw,
            preservedRaw,
          );

  @override
  int get hashCode => Object.hash(
    id,
    tag,
    dialerProxy,
    invalid,
    const DeepCollectionEquality().hash(definition),
    const DeepCollectionEquality().hash(preservedRaw),
  );
}

@immutable
class AggregateDialerCandidate {
  final String name;
  final String type;
  final String? dialerProxy;
  final Object? udp;

  const AggregateDialerCandidate({
    required this.name,
    required this.type,
    this.dialerProxy,
    this.udp,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AggregateDialerCandidate &&
          other.name == name &&
          other.type == type &&
          other.dialerProxy == dialerProxy &&
          other.udp == udp;

  @override
  int get hashCode => Object.hash(name, type, dialerProxy, udp);
}

@immutable
class AggregateMergeReport {
  final int totalProxies;
  final Map<int, int> perSourceCounts;
  final int inlineNodeCount;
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
    this.inlineNodeCount = 0,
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
    int? inlineNodeCount,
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
    inlineNodeCount: inlineNodeCount ?? this.inlineNodeCount,
    droppedDialerCount: droppedDialerCount ?? this.droppedDialerCount,
    skippedProxyProviders: skippedProxyProviders ?? this.skippedProxyProviders,
    privateDnsSources: privateDnsSources ?? this.privateDnsSources,
    hostsSources: hostsSources ?? this.hostsSources,
    failedSources: failedSources ?? this.failedSources,
    allSourcesMissing: allSourcesMissing ?? this.allSourcesMissing,
    lastError: lastError ?? this.lastError,
    mergedAt: mergedAt ?? this.mergedAt,
  );

  Map<String, Object?> toJson() {
    final sortedSourceIds = perSourceCounts.keys.toList()..sort();
    return {
      'totalProxies': totalProxies,
      'perSourceCounts': {
        for (final key in sortedSourceIds) '$key': perSourceCounts[key],
      },
      'inlineNodeCount': inlineNodeCount,
      'droppedDialerCount': droppedDialerCount,
      'skippedProxyProviders': skippedProxyProviders,
      'privateDnsSources': privateDnsSources,
      'hostsSources': hostsSources,
      'failedSources': failedSources,
      'allSourcesMissing': allSourcesMissing,
      'lastError': lastError,
      if (mergedAt != null) 'mergedAt': mergedAt!.toIso8601String(),
    };
  }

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
      inlineNodeCount: (map['inlineNodeCount'] as num?)?.toInt() ?? 0,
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
          other.inlineNodeCount == inlineNodeCount &&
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
    inlineNodeCount,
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
  final List<AggregateInlineNodeSource> inlineNodes;
  final bool enablePrefix;
  final bool excludeAdNodes;
  final AggregateMergeReport? lastReport;

  const AggregateProfileSpec({
    required this.profileId,
    required this.sources,
    this.inlineNodes = const [],
    this.enablePrefix = true,
    this.excludeAdNodes = false,
    this.lastReport,
  });

  Set<int> get sourceIds => {for (final s in sources) s.profileId};

  bool get hasAnySource => sources.isNotEmpty || inlineNodes.isNotEmpty;

  int get totalSourceCount => sources.length + inlineNodes.length;

  Set<String> get allTags => {
    for (final s in sources) s.tag,
    for (final n in inlineNodes) n.tag,
  };

  AggregateProfileSpec copyWith({
    int? profileId,
    List<AggregateSource>? sources,
    List<AggregateInlineNodeSource>? inlineNodes,
    bool? enablePrefix,
    bool? excludeAdNodes,
    AggregateMergeReport? lastReport,
    bool clearReport = false,
  }) => AggregateProfileSpec(
    profileId: profileId ?? this.profileId,
    sources: sources ?? this.sources,
    inlineNodes: inlineNodes ?? this.inlineNodes,
    enablePrefix: enablePrefix ?? this.enablePrefix,
    excludeAdNodes: excludeAdNodes ?? this.excludeAdNodes,
    lastReport: clearReport ? null : (lastReport ?? this.lastReport),
  );

  Map<String, Object?> toJson() => {
    'profileId': profileId,
    'sources': [for (final s in sources) s.toJson()],
    if (inlineNodes.isNotEmpty)
      'inlineNodes': [for (final n in inlineNodes) n.toJson()],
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
    final rawInlineNodes = raw['inlineNodes'];
    final inlineNodes = <AggregateInlineNodeSource>[];
    if (rawInlineNodes is List) {
      final seenIds = <String>{};
      var invalidIndex = 0;
      for (final item in rawInlineNodes) {
        final parsed = AggregateInlineNodeSource.fromJson(item);
        if (parsed != null) {
          if (seenIds.add(parsed.id)) {
            inlineNodes.add(parsed);
          }
          continue;
        }
        if (item is Map) {
          final preserved = AggregateInlineNodeSource.preservedInvalid(
            item,
            index: invalidIndex++,
          );
          if (seenIds.add(preserved.id)) {
            inlineNodes.add(preserved);
          }
        }
      }
    }
    final rawReport = raw['lastReport'];
    return AggregateProfileSpec(
      profileId: profileId,
      sources: List<AggregateSource>.unmodifiable(sources),
      inlineNodes: List<AggregateInlineNodeSource>.unmodifiable(inlineNodes),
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
          const ListEquality<AggregateInlineNodeSource>().equals(
            other.inlineNodes,
            inlineNodes,
          ) &&
          other.enablePrefix == enablePrefix &&
          other.excludeAdNodes == excludeAdNodes &&
          other.lastReport == lastReport;

  @override
  int get hashCode => Object.hash(
    profileId,
    const ListEquality<AggregateSource>().hash(sources),
    const ListEquality<AggregateInlineNodeSource>().hash(inlineNodes),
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

String defaultInlineNodeTag(int startIndex, {Set<String> taken = const {}}) {
  final lowered = {for (final item in taken) item.trim().toLowerCase()};
  var n = startIndex < 1 ? 1 : startIndex;
  while (lowered.contains('n$n')) {
    n++;
  }
  return 'N$n';
}

String previewAggregateInlineNodeName({
  required String rawName,
  required String tag,
  required bool enablePrefix,
}) {
  final normalized = _normalizeProxyName(rawName);
  final seed = normalized.isEmpty ? 'Node' : normalized;
  final cleanTag = tag.trim();
  return enablePrefix && cleanTag.isNotEmpty ? '$cleanTag $seed' : seed;
}

String previewAggregateFinalNodeName({
  required String rawName,
  required String tag,
  required bool enablePrefix,
  Iterable<String> existingNames = const [],
}) {
  final used = <String>{
    for (final name in existingNames)
      if (_normalizeProxyName(name).isNotEmpty) _normalizeProxyName(name),
  };
  final base = previewAggregateInlineNodeName(
    rawName: rawName,
    tag: tag,
    enablePrefix: enablePrefix,
  );
  return _allocateUniqueName(base, used);
}

final _sensitiveLinkPattern = RegExp(
  r'(?:vless|vmess|ss|ssr|trojan|hysteria2?|hy2|tuic|socks5?|https?|anytls|wireguard|wg|snell)://\S+',
  caseSensitive: false,
);
final _sensitiveSecretPattern = RegExp(
  r'(\b(?:password|uuid|secret|token|private[-_]?key|auth[-_]?str|psk)\b\s*[:=]\s*)[^\s,}\]"'
  "']+",
  caseSensitive: false,
);
final _sensitiveDefinitionPattern = RegExp(
  r'("?definition"?\s*[:=]\s*)\{[^\n]*\}',
  caseSensitive: false,
);

String sanitizeAggregateLogError(Object error) {
  final raw = compactError(error);
  return raw
      .replaceAll(_sensitiveLinkPattern, '[redacted-link]')
      .replaceAllMapped(
        _sensitiveSecretPattern,
        (m) => '${m.group(1)}[redacted]',
      )
      .replaceAllMapped(
        _sensitiveDefinitionPattern,
        (m) => '${m.group(1)}[redacted]',
      );
}

List<AggregateDialerCandidate> extractAggregateDialerCandidates(
  String yamlText,
) {
  if (yamlText.trim().isEmpty) return const [];
  final Object? decoded;
  try {
    decoded = loadPlainYaml(yamlText);
  } catch (_) {
    return const [];
  }
  if (decoded is! Map<Object?, Object?>) return const [];
  final rawProxies = decoded['proxies'];
  if (rawProxies is! List) return const [];
  final result = <AggregateDialerCandidate>[];
  final seen = <String>{};
  for (final entry in rawProxies) {
    if (entry is! Map<Object?, Object?>) continue;
    final rawName = entry['name'];
    final rawType = entry['type'];
    if (rawName is! String || rawType is! String) continue;
    final name = _normalizeProxyName(rawName);
    final type = rawType.trim();
    if (name.isEmpty || type.isEmpty || !seen.add(name)) continue;
    final rawDialer = entry['dialer-proxy'];
    final dialer =
        rawDialer is String && _normalizeProxyName(rawDialer).isNotEmpty
        ? _normalizeProxyName(rawDialer)
        : null;
    result.add(
      AggregateDialerCandidate(
        name: name,
        type: type,
        dialerProxy: dialer,
        udp: entry['udp'],
      ),
    );
  }
  return result;
}

Set<String> Function(String target) aggregateDialerLoopsOf({
  required String nodeName,
  required Map<String, String> existingDialers,
}) {
  final cleanNode = _normalizeProxyName(nodeName);
  if (cleanNode.isEmpty) {
    return (_) => const {};
  }
  final cleanedDialers = <String, String>{};
  final allNodes = <String>{cleanNode};
  for (final entry in existingDialers.entries) {
    final key = _normalizeProxyName(entry.key);
    final value = _normalizeProxyName(entry.value);
    if (key.isEmpty || value.isEmpty || key == cleanNode) continue;
    cleanedDialers[key] = value;
    allNodes
      ..add(key)
      ..add(value);
  }
  var syntheticGroup = '__aggregate_nodes__';
  while (allNodes.contains(syntheticGroup)) {
    syntheticGroup = '${syntheticGroup}_';
  }
  return dialerLoopsOf(
    [
      ProxyGroup(
        id: 0,
        name: syntheticGroup,
        type: GroupType.Selector,
        proxies: allNodes.toList(),
      ),
    ],
    proxy: cleanNode,
    dialers: cleanedDialers,
  );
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
    withoutFragment.contains('://')
        ? withoutFragment
        : 'udp://$withoutFragment',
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
  if (dnsMap['nameserver-policy'] case final Map policy
      when policy.isNotEmpty) {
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

const _proxyTopKeyOrder = <String>[
  'name',
  'type',
  'server',
  'port',
  'dialer-proxy',
];

Object? _canonicalizeValue(Object? value) {
  if (value == null) return null;
  if (value is String) {
    return value.trim().isEmpty ? null : value;
  }
  if (value is Map<Object?, Object?>) {
    final keys = [for (final k in value.keys) '$k']..sort();
    final out = <String, dynamic>{};
    for (final key in keys) {
      final cleaned = _canonicalizeValue(value[key]);
      if (cleaned != null) {
        out[key] = cleaned;
      }
    }
    return out.isEmpty ? null : out;
  }
  if (value is List<Object?>) {
    final out = <Object?>[];
    for (final item in value) {
      final cleaned = _canonicalizeValue(item);
      if (cleaned != null) {
        out.add(cleaned);
      }
    }
    return out.isEmpty ? null : out;
  }
  return value;
}

Map<String, dynamic> canonicalizeProxyDefinition(Map<Object?, Object?> source) {
  final entries = <String, dynamic>{};
  for (final entry in source.entries) {
    final key = '${entry.key}';
    final cleaned = _canonicalizeValue(entry.value);
    if (cleaned != null) {
      entries[key] = cleaned;
    }
  }
  final ordered = <String, dynamic>{};
  for (final key in _proxyTopKeyOrder) {
    if (entries.containsKey(key)) {
      ordered[key] = entries.remove(key);
    }
  }
  final restKeys = entries.keys.toList()..sort();
  for (final key in restKeys) {
    ordered[key] = entries[key];
  }
  return ordered;
}

AggregateMergeOutcome? _refuseDialerLoops({
  required Map<String, String> resolvedDialers,
  required Map<String, Map<String, dynamic>> proxyByFinalName,
  required Map<String, String> tagByFinalName,
  required Map<int, int> perSourceCounts,
  required int inlineNodeCount,
  required int droppedDialerCount,
  required int skippedProxyProviders,
  required List<String> privateDnsSources,
  required List<String> hostsSources,
  required List<String> failedSources,
  required DateTime? now,
}) {
  final loopTags = <String>{};
  for (final entry in resolvedDialers.entries) {
    final hasLoop = aggregateDialerLoopsOf(
      nodeName: entry.key,
      existingDialers: resolvedDialers,
    )(entry.value).isNotEmpty;
    if (hasLoop) {
      loopTags.add(tagByFinalName[entry.key] ?? entry.key);
      continue;
    }
    final targetProxy = proxyByFinalName[entry.key];
    if (targetProxy != null) {
      targetProxy['dialer-proxy'] = entry.value;
    }
  }
  if (loopTags.isEmpty) return null;
  final labels = loopTags.toList()..sort();
  return AggregateMergeOutcome(
    yamlText: null,
    report: AggregateMergeReport(
      perSourceCounts: Map<int, int>.unmodifiable(perSourceCounts),
      inlineNodeCount: inlineNodeCount,
      droppedDialerCount: droppedDialerCount,
      skippedProxyProviders: skippedProxyProviders,
      privateDnsSources: List<String>.unmodifiable(privateDnsSources),
      hostsSources: List<String>.unmodifiable(hostsSources),
      failedSources: List<String>.unmodifiable(failedSources),
      lastError: '检测到链式环路（${labels.join('、')}），已保留上一版配置',
      mergedAt: now ?? DateTime.now(),
    ),
  );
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
  List<AggregateInlineNodeSource> inlineNodes = const [],
  required bool enablePrefix,
  required bool excludeAdNodes,
  DateTime? now,
}) {
  final adPattern = excludeAdNodes ? compileAdExcludePattern() : null;
  final usedNames = <String>{};
  final stagedProxies = <Map<String, dynamic>>[];
  final proxyByFinalName = <String, Map<String, dynamic>>{};
  final rawPendingDialers =
      <
        ({
          String finalName,
          String rawTarget,
          Map<String, String>? sameSourceMap,
        })
      >[];
  final perSourceCounts = <int, int>{};
  final privateDnsSources = <String>[];
  final hostsSources = <String>[];
  final failedSources = <String>[];
  var droppedDialerCount = 0;
  var skippedProxyProviders = 0;
  var inlineNodeCount = 0;
  final tagByFinalName = <String, String>{};

  for (final source in sources) {
    final sourceTag = source.tag.trim().isNotEmpty
        ? source.tag.trim()
        : '#${source.profileId}';
    if (source.readFailed || source.normalizedYaml == null) {
      failedSources.add(sourceTag);
      perSourceCounts[source.profileId] = 0;
      continue;
    }
    final Object? decoded;
    try {
      decoded = loadPlainYaml(source.normalizedYaml!);
    } catch (_) {
      failedSources.add(sourceTag);
      perSourceCounts[source.profileId] = 0;
      continue;
    }
    if (decoded is! Map<Object?, Object?>) {
      failedSources.add(sourceTag);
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
    if (decoded['dns'] case final Map dnsMap
        when _hasPrivateDnsConfig(dnsMap)) {
      privateDnsSources.add(source.label);
    }

    final rawProxies = decoded['proxies'];
    final candidates =
        <
          ({Map<String, dynamic> proxy, String originalName, String? rawDialer})
        >[];
    if (rawProxies is List) {
      for (final entry in rawProxies) {
        if (entry is! Map<Object?, Object?>) continue;
        final rawName = entry['name'];
        final rawType = entry['type'];
        if (rawName is! String || rawType is! String) continue;
        final normalizedName = _normalizeProxyName(rawName);
        if (normalizedName.isEmpty || rawType.trim().isEmpty) continue;
        if (adPattern != null && adPattern.hasMatch(normalizedName)) continue;
        final cloned = canonicalizeProxyDefinition(entry);
        final rawDialer = cloned.remove('dialer-proxy')?.toString().trim();
        cloned['name'] = normalizedName;
        candidates.add((
          proxy: cloned,
          originalName: normalizedName,
          rawDialer: rawDialer != null && rawDialer.isNotEmpty
              ? rawDialer
              : null,
        ));
      }
    }

    final renameMap = <String, String>{};
    final cleanTag = source.tag.trim();
    for (final candidate in candidates) {
      final baseName = enablePrefix && cleanTag.isNotEmpty
          ? '$cleanTag ${candidate.originalName}'
          : candidate.originalName;
      final finalName = _allocateUniqueName(baseName, usedNames);
      renameMap.putIfAbsent(candidate.originalName, () => finalName);
      candidate.proxy['name'] = finalName;
      stagedProxies.add(candidate.proxy);
      proxyByFinalName[finalName] = candidate.proxy;
      tagByFinalName[finalName] = sourceTag;
      if (candidate.rawDialer != null) {
        rawPendingDialers.add((
          finalName: finalName,
          rawTarget: candidate.rawDialer!,
          sameSourceMap: renameMap,
        ));
      }
    }
    perSourceCounts[source.profileId] = candidates.length;
  }

  final inlineRenameById = <String, String>{};
  final inlineRenameByRaw = <String, String>{};
  for (final node in inlineNodes) {
    if (node.invalid) {
      failedSources.add(node.tag);
      continue;
    }
    final cloned = canonicalizeProxyDefinition(node.definition)
      ..remove('dialer-proxy');
    final rawType = cloned['type']?.toString().trim() ?? '';
    if (rawType.isEmpty) {
      failedSources.add(node.tag);
      continue;
    }
    final originalName = _normalizeProxyName(cloned['name']?.toString() ?? '');
    final seedName = originalName.isEmpty ? rawType : originalName;
    if (adPattern != null && adPattern.hasMatch(seedName)) continue;
    final baseName = previewAggregateInlineNodeName(
      rawName: seedName,
      tag: node.tag,
      enablePrefix: enablePrefix,
    );
    final finalName = _allocateUniqueName(baseName, usedNames);
    cloned['name'] = finalName;
    inlineRenameById[node.id] = finalName;
    inlineRenameByRaw.putIfAbsent(seedName, () => finalName);
    stagedProxies.add(cloned);
    proxyByFinalName[finalName] = cloned;
    tagByFinalName[finalName] = node.tag;
    inlineNodeCount++;
    final rawDialer = node.dialerProxy?.trim() ?? '';
    if (rawDialer.isNotEmpty) {
      rawPendingDialers.add((
        finalName: finalName,
        rawTarget: rawDialer,
        sameSourceMap: null,
      ));
    }
  }

  final resolvedDialers = <String, String>{};
  for (final pending in rawPendingDialers) {
    final normalizedTarget = _normalizeProxyName(pending.rawTarget);
    final String resolved;
    if (pending.sameSourceMap != null) {
      resolved = pending.sameSourceMap![normalizedTarget] ?? normalizedTarget;
    } else {
      resolved =
          inlineRenameById[pending.rawTarget] ??
          inlineRenameByRaw[normalizedTarget] ??
          normalizedTarget;
    }
    if (resolved.isNotEmpty &&
        resolved != pending.finalName &&
        usedNames.contains(resolved)) {
      resolvedDialers[pending.finalName] = resolved;
    } else {
      droppedDialerCount++;
    }
  }

  final loopFailure = _refuseDialerLoops(
    resolvedDialers: resolvedDialers,
    proxyByFinalName: proxyByFinalName,
    tagByFinalName: tagByFinalName,
    perSourceCounts: perSourceCounts,
    inlineNodeCount: inlineNodeCount,
    droppedDialerCount: droppedDialerCount,
    skippedProxyProviders: skippedProxyProviders,
    privateDnsSources: privateDnsSources,
    hostsSources: hostsSources,
    failedSources: failedSources,
    now: now,
  );
  if (loopFailure != null) return loopFailure;

  final mergedProxies = [
    for (final proxy in stagedProxies) canonicalizeProxyDefinition(proxy),
  ];

  final allEmpty = sources.isEmpty && inlineNodes.isEmpty;
  final report = AggregateMergeReport(
    totalProxies: mergedProxies.length,
    perSourceCounts: Map<int, int>.unmodifiable(perSourceCounts),
    inlineNodeCount: inlineNodeCount,
    droppedDialerCount: droppedDialerCount,
    skippedProxyProviders: skippedProxyProviders,
    privateDnsSources: List<String>.unmodifiable(privateDnsSources),
    hostsSources: List<String>.unmodifiable(hostsSources),
    failedSources: List<String>.unmodifiable(failedSources),
    allSourcesMissing: allEmpty,
    lastError: mergedProxies.isEmpty
        ? (allEmpty ? '所有源订阅与单节点均已被移除' : '合并结果无可用节点，已保留上一版配置')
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

@immutable
class AggregateSpecsDecodeResult {
  final Map<int, AggregateProfileSpec> specs;
  final int version;
  final bool unsupportedVersion;

  const AggregateSpecsDecodeResult({
    required this.specs,
    required this.version,
    this.unsupportedVersion = false,
  });
}

String encodeAggregateSpecsJson(Map<int, AggregateProfileSpec> specs) {
  final orderedKeys = specs.keys.toList()..sort();
  return json.encode({
    'version': aggregateSpecsSchemaVersion,
    'profiles': [for (final key in orderedKeys) specs[key]!.toJson()],
  });
}

AggregateSpecsDecodeResult decodeAggregateSpecsJsonWithVersion(String raw) {
  if (raw.trim().isEmpty) {
    return const AggregateSpecsDecodeResult(
      specs: {},
      version: aggregateSpecsSchemaVersion,
    );
  }
  try {
    final decoded = json.decode(raw);
    if (decoded is! Map) {
      return const AggregateSpecsDecodeResult(
        specs: {},
        version: aggregateSpecsSchemaVersion,
      );
    }
    final rawVersion = decoded['version'];
    final version = rawVersion is num ? rawVersion.toInt() : 1;
    final list = decoded['profiles'];
    if (list is! List) {
      return AggregateSpecsDecodeResult(
        specs: const {},
        version: version,
        unsupportedVersion: version > aggregateSpecsSchemaVersion,
      );
    }
    final result = <int, AggregateProfileSpec>{};
    for (final item in list) {
      final spec = AggregateProfileSpec.fromJson(item);
      if (spec != null) {
        result[spec.profileId] = spec;
      }
    }
    return AggregateSpecsDecodeResult(
      specs: result,
      version: version,
      unsupportedVersion: version > aggregateSpecsSchemaVersion,
    );
  } catch (_) {
    return const AggregateSpecsDecodeResult(
      specs: {},
      version: aggregateSpecsSchemaVersion,
    );
  }
}

Map<int, AggregateProfileSpec> decodeAggregateSpecsJson(String raw) =>
    decodeAggregateSpecsJsonWithVersion(raw).specs;

Object? _canonicalYamlValue(Object? value) {
  if (value is Map) {
    final keys = [for (final key in value.keys) '$key']..sort();
    return <String, Object?>{
      for (final key in keys) key: _canonicalYamlValue(value[key]),
    };
  }
  if (value is List) {
    return [for (final item in value) _canonicalYamlValue(item)];
  }
  return value;
}

Future<bool> writeAggregateProfilesJsonIfAllowed({
  required String path,
  required String contents,
  required bool writeBlocked,
}) async {
  if (writeBlocked) return false;
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsString(contents);
  return true;
}

bool aggregateYamlSemanticallyEqual(String left, String right) {
  if (left == right) return true;
  try {
    final leftDoc = loadPlainYaml(left);
    final rightDoc = loadPlainYaml(right);
    return const DeepCollectionEquality().equals(
      _canonicalYamlValue(leftDoc),
      _canonicalYamlValue(rightDoc),
    );
  } catch (_) {
    return false;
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
