part of 'aggregate_profile.dart';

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
  required List<String> brokenChainNodes,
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
      brokenChainNodes: List<String>.unmodifiable(brokenChainNodes),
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

typedef _PendingDialer = ({
  String finalName,
  String rawTarget,
  Map<String, String>? sameSourceMap,
});

void _stageSubscriptionSources({
  required List<AggregateSourceInput> sources,
  required RegExp? adPattern,
  required bool enablePrefix,
  required Set<String> usedNames,
  required List<Map<String, dynamic>> stagedProxies,
  required Map<String, Map<String, dynamic>> proxyByFinalName,
  required List<_PendingDialer> rawPendingDialers,
  required Map<int, int> perSourceCounts,
  required List<String> privateDnsSources,
  required List<String> hostsSources,
  required List<String> failedSources,
  required Map<String, String> tagByFinalName,
  required void Function(int count) addSkippedProviders,
}) {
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
      addSkippedProviders(providers.length);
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
}

int _stageInlineNodes({
  required List<AggregateInlineNodeSource> inlineNodes,
  required RegExp? adPattern,
  required bool enablePrefix,
  required Set<String> usedNames,
  required List<Map<String, dynamic>> stagedProxies,
  required Map<String, Map<String, dynamic>> proxyByFinalName,
  required List<_PendingDialer> rawPendingDialers,
  required List<String> failedSources,
  required Map<String, String> tagByFinalName,
  required Map<String, String> inlineRenameById,
  required Map<String, String> inlineRenameByRaw,
}) {
  var inlineNodeCount = 0;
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
  return inlineNodeCount;
}

({
  Map<String, String> resolved,
  int droppedDialerCount,
  List<String> brokenChainNodes,
})
_resolvePendingDialers({
  required List<_PendingDialer> rawPendingDialers,
  required Map<String, String> inlineRenameById,
  required Map<String, String> inlineRenameByRaw,
  required Map<String, String> tagByFinalName,
  required Set<String> usedNames,
}) {
  final resolvedDialers = <String, String>{};
  final brokenChainNodes = <String>[];
  var droppedDialerCount = 0;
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
      final label = (tagByFinalName[pending.finalName] ?? pending.finalName)
          .trim();
      if (label.isNotEmpty && !brokenChainNodes.contains(label)) {
        brokenChainNodes.add(label);
      }
    }
  }
  return (
    resolved: resolvedDialers,
    droppedDialerCount: droppedDialerCount,
    brokenChainNodes: brokenChainNodes,
  );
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
  final rawPendingDialers = <_PendingDialer>[];
  final perSourceCounts = <int, int>{};
  final privateDnsSources = <String>[];
  final hostsSources = <String>[];
  final failedSources = <String>[];
  final tagByFinalName = <String, String>{};
  var skippedProxyProviders = 0;

  _stageSubscriptionSources(
    sources: sources,
    adPattern: adPattern,
    enablePrefix: enablePrefix,
    usedNames: usedNames,
    stagedProxies: stagedProxies,
    proxyByFinalName: proxyByFinalName,
    rawPendingDialers: rawPendingDialers,
    perSourceCounts: perSourceCounts,
    privateDnsSources: privateDnsSources,
    hostsSources: hostsSources,
    failedSources: failedSources,
    tagByFinalName: tagByFinalName,
    addSkippedProviders: (count) => skippedProxyProviders += count,
  );

  final inlineRenameById = <String, String>{};
  final inlineRenameByRaw = <String, String>{};
  final inlineNodeCount = _stageInlineNodes(
    inlineNodes: inlineNodes,
    adPattern: adPattern,
    enablePrefix: enablePrefix,
    usedNames: usedNames,
    stagedProxies: stagedProxies,
    proxyByFinalName: proxyByFinalName,
    rawPendingDialers: rawPendingDialers,
    failedSources: failedSources,
    tagByFinalName: tagByFinalName,
    inlineRenameById: inlineRenameById,
    inlineRenameByRaw: inlineRenameByRaw,
  );

  final dialers = _resolvePendingDialers(
    rawPendingDialers: rawPendingDialers,
    inlineRenameById: inlineRenameById,
    inlineRenameByRaw: inlineRenameByRaw,
    tagByFinalName: tagByFinalName,
    usedNames: usedNames,
  );

  final loopFailure = _refuseDialerLoops(
    resolvedDialers: dialers.resolved,
    proxyByFinalName: proxyByFinalName,
    tagByFinalName: tagByFinalName,
    perSourceCounts: perSourceCounts,
    inlineNodeCount: inlineNodeCount,
    droppedDialerCount: dialers.droppedDialerCount,
    brokenChainNodes: dialers.brokenChainNodes,
    skippedProxyProviders: skippedProxyProviders,
    privateDnsSources: privateDnsSources,
    hostsSources: hostsSources,
    failedSources: failedSources,
    now: now,
  );
  if (loopFailure != null) return loopFailure;

  return _finishAggregateMerge(
    sources: sources,
    inlineNodes: inlineNodes,
    stagedProxies: stagedProxies,
    usedNames: usedNames,
    perSourceCounts: perSourceCounts,
    inlineNodeCount: inlineNodeCount,
    droppedDialerCount: dialers.droppedDialerCount,
    brokenChainNodes: dialers.brokenChainNodes,
    skippedProxyProviders: skippedProxyProviders,
    privateDnsSources: privateDnsSources,
    hostsSources: hostsSources,
    failedSources: failedSources,
    now: now,
  );
}

AggregateMergeOutcome _finishAggregateMerge({
  required List<AggregateSourceInput> sources,
  required List<AggregateInlineNodeSource> inlineNodes,
  required List<Map<String, dynamic>> stagedProxies,
  required Set<String> usedNames,
  required Map<int, int> perSourceCounts,
  required int inlineNodeCount,
  required int droppedDialerCount,
  required List<String> brokenChainNodes,
  required int skippedProxyProviders,
  required List<String> privateDnsSources,
  required List<String> hostsSources,
  required List<String> failedSources,
  required DateTime? now,
}) {
  final mergedProxies = [
    for (final proxy in stagedProxies) canonicalizeProxyDefinition(proxy),
  ];
  final allEmpty = sources.isEmpty && inlineNodes.isEmpty;
  final report = AggregateMergeReport(
    totalProxies: mergedProxies.length,
    perSourceCounts: Map<int, int>.unmodifiable(perSourceCounts),
    inlineNodeCount: inlineNodeCount,
    droppedDialerCount: droppedDialerCount,
    brokenChainNodes: List<String>.unmodifiable(brokenChainNodes),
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
    final unsupported = version > aggregateSpecsSchemaVersion;
    final result = <int, AggregateProfileSpec>{};
    for (final item in list) {
      AggregateProfileSpec? spec;
      try {
        spec = AggregateProfileSpec.fromJson(item);
      } catch (_) {
        spec = null;
      }
      if (spec != null) {
        result[spec.profileId] = spec;
        continue;
      }
      if (!unsupported) continue;
      final preserved = _preserveUnparsedAggregateSpec(item);
      if (preserved != null) {
        result.putIfAbsent(preserved.profileId, () => preserved);
      }
    }
    return AggregateSpecsDecodeResult(
      specs: result,
      version: version,
      unsupportedVersion: unsupported,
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

int? _recoverAggregateProfileId(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) {
    final id = raw.toInt();
    return raw == id ? id : null;
  }
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

AggregateProfileSpec? _preserveUnparsedAggregateSpec(Object? raw) {
  if (raw is! Map) return null;
  final profileId = _recoverAggregateProfileId(raw['profileId']);
  if (profileId == null) return null;
  return AggregateProfileSpec._preservedUnparsed(
    profileId: profileId,
    raw: raw,
  );
}

Object? _canonicalYamlValue(Object? value) {
  if (value == null) return null;
  if (value is String) {
    return value.trim().isEmpty ? null : value;
  }
  if (value is Map) {
    final keys = [for (final key in value.keys) '$key']..sort();
    final out = <String, Object?>{};
    for (final key in keys) {
      final cleaned = _canonicalYamlValue(value[key]);
      if (cleaned != null) {
        out[key] = cleaned;
      }
    }
    return out.isEmpty ? null : out;
  }
  if (value is List) {
    final out = <Object?>[];
    for (final item in value) {
      final cleaned = _canonicalYamlValue(item);
      if (cleaned != null) {
        out.add(cleaned);
      }
    }
    return out.isEmpty ? null : out;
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
  await file.writeAsStringAtomically(contents);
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
