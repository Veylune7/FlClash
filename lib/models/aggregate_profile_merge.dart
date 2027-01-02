part of 'aggregate_profile.dart';

const _proxyTopKeyOrder = <String>[
  'name',
  'type',
  'server',
  'port',
  'dialer-proxy',
];

@immutable
class AggregateSourceInput {
  final int profileId;
  final String tag;
  final String label;
  final String? yamlText;
  final String? readError;

  const AggregateSourceInput({
    required this.profileId,
    required this.tag,
    required this.label,
    this.yamlText,
    this.readError,
  });
}

@immutable
class AggregateMergeOutcome {
  final String? yamlText;
  final AggregateMergeReport report;
  final Map<String, String> nameRemap;

  const AggregateMergeOutcome({
    required this.yamlText,
    required this.report,
    this.nameRemap = const {},
  });

  bool get succeeded => yamlText != null;
}

class _MergedProxyRecord {
  final int sourceId;
  final String tag;
  final String rawName;
  final String finalName;
  final String? rawDialer;
  final Map<String, dynamic> proxy;

  const _MergedProxyRecord({
    required this.sourceId,
    required this.tag,
    required this.rawName,
    required this.finalName,
    required this.rawDialer,
    required this.proxy,
  });
}

bool _isReservedProxyName(String name) =>
    _reservedProxyNames.contains(name.toUpperCase());

String _normalizeProxyName(String raw) =>
    raw.replaceAll(_proxyNameBlank, ' ').replaceAll(_multiSpace, ' ').trim();

String _sanitizeProxyName(String raw) => raw
    .replaceAll(_proxyNameBlank, ' ')
    .replaceAll(',', '\uff0c')
    .replaceAll(_multiSpace, ' ')
    .trim();

String _allocateUniqueName(String base, Set<String> used) {
  final sanitized = _sanitizeProxyName(base);
  final seed = sanitized.isEmpty ? 'Node' : sanitized;
  if (!_isReservedProxyName(seed) && used.add(seed)) {
    return seed;
  }
  var index = 2;
  while (true) {
    final candidate = '$seed #$index';
    if (!_isReservedProxyName(candidate) && used.add(candidate)) {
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

Map<String, String> _computePreviousFinalMap({
  required List<AggregateSourceInput> inputs,
  required AggregateProfileSpec? previousSpec,
}) {
  if (previousSpec == null) return const {};
  final prevTagById = {
    for (final s in previousSpec.sources) s.profileId: s.tag.trim(),
  };
  final prevUsed = <String>{};
  final prevByKey = <String, String>{};
  for (final input in inputs) {
    final yamlText = input.yamlText;
    if (yamlText == null || yamlText.trim().isEmpty) continue;
    final Object? decoded;
    try {
      decoded = loadPlainYaml(yamlText);
    } catch (_) {
      continue;
    }
    if (decoded is! Map<Object?, Object?>) continue;
    final rawProxies = decoded['proxies'];
    if (rawProxies is! List) continue;
    final oldTag = prevTagById[input.profileId] ?? input.tag.trim();
    var idx = 0;
    for (final item in rawProxies) {
      if (item is! Map<Object?, Object?>) continue;
      final rawName = _normalizeProxyName(item['name']?.toString() ?? '');
      final rawType = (item['type']?.toString() ?? '').trim();
      if (rawName.isEmpty || rawType.isEmpty) continue;
      if (previousSpec.excludeAdNodes && _adNodePattern.hasMatch(rawName)) {
        continue;
      }
      final safeName = _sanitizeProxyName(rawName);
      final base = previousSpec.enablePrefix && oldTag.isNotEmpty
          ? '$oldTag $safeName'
          : safeName;
      final oldFinal = _allocateUniqueName(base, prevUsed);
      prevByKey['${input.profileId}:$idx:$rawName'] = oldFinal;
      idx++;
    }
  }
  return prevByKey;
}

String? _resolveDialer({
  required _MergedProxyRecord record,
  required Set<String> finalNames,
  required Map<int, Map<String, String>> sameSourceRawToFinal,
  required Map<String, String> previousToNewFinal,
  required Map<String, String?> globalRawToFinal,
  required Map<String, int> tagToSourceId,
}) {
  final rawDialer = record.rawDialer;
  if (rawDialer == null || rawDialer.isEmpty) return null;
  if (_isReservedProxyName(rawDialer)) return rawDialer.toUpperCase();
  if (finalNames.contains(rawDialer)) return rawDialer;
  final sanitizedDialer = _sanitizeProxyName(rawDialer);
  if (finalNames.contains(sanitizedDialer)) return sanitizedDialer;
  final sameSource = sameSourceRawToFinal[record.sourceId]?[rawDialer];
  if (sameSource != null) return sameSource;
  final fromPrevious =
      previousToNewFinal[rawDialer] ?? previousToNewFinal[sanitizedDialer];
  if (fromPrevious != null) return fromPrevious;
  final global = globalRawToFinal[rawDialer];
  if (global != null) return global;
  final spaceIdx = rawDialer.indexOf(' ');
  if (spaceIdx > 0) {
    final prefix = rawDialer.substring(0, spaceIdx).trim();
    final remainder = rawDialer.substring(spaceIdx + 1).trim();
    final targetSourceId = tagToSourceId[prefix.toLowerCase()];
    if (targetSourceId != null) {
      final matched = sameSourceRawToFinal[targetSourceId]?[remainder];
      if (matched != null) return matched;
    }
  }
  return null;
}

List<String> _findDialerLoopNodes(Map<String, String> resolvedDialers) {
  final loopNodes = <String>{};
  final allNodes = <String>{
    ...resolvedDialers.keys,
    ...resolvedDialers.values,
  };
  var syntheticGroup = '__aggregate_nodes__';
  while (allNodes.contains(syntheticGroup)) {
    syntheticGroup = '${syntheticGroup}_';
  }
  final groups = [
    ProxyGroup(
      id: 0,
      name: syntheticGroup,
      type: GroupType.Selector,
      proxies: allNodes.toList(),
    ),
  ];
  for (final entry in resolvedDialers.entries) {
    final loop = dialerLoopsOf(
      groups,
      proxy: entry.key,
      dialers: resolvedDialers,
      named: allNodes,
    )(entry.value);
    if (loop.isNotEmpty) {
      loopNodes.add(entry.key);
    }
  }
  return loopNodes.toList()..sort();
}

class _CollectedSources {
  final records = <_MergedProxyRecord>[];
  final sameSourceRawToFinal = <int, Map<String, String>>{};
  final globalRawToFinal = <String, String?>{};
  final perSourceCounts = <int, int>{};
  final dnsNameserverPolicy = <String, List<String>>{};
  final dnsPolicyOwners = <String, String>{};
  final retainedDnsPolicySources = <String>[];
  final dnsPolicyConflictSources = <String>[];
  final privateDnsSources = <String>[];
  final hostsSources = <String>[];
  final failedSources = <String>[];
  final missingSources = <String>[];
  final tagToSourceId = <String, int>{};
  final nameRemap = <String, String>{};
  final usedNames = <String>{};
  var filteredAdCount = 0;
  var skippedProxyProviders = 0;
  var readableSources = 0;
}

List<String>? _normalizeDnsPolicyValue(Object? raw) {
  if (raw is String) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : [trimmed];
  }
  if (raw is List) {
    final items = <String>[
      for (final item in raw)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
    return items.isEmpty ? null : items;
  }
  return null;
}

void _collectDnsNameserverPolicy(
  _CollectedSources state,
  String display,
  Map<Object?, Object?> rawPolicy,
) {
  var retainedAny = false;
  void recordEntry(String key, List<String> value) {
    retainedAny = true;
    final existing = state.dnsNameserverPolicy[key];
    if (existing == null) {
      state.dnsNameserverPolicy[key] = value;
      state.dnsPolicyOwners[key] = display;
      return;
    }
    if (!const ListEquality<String>().equals(existing, value)) {
      final owner = state.dnsPolicyOwners[key] ?? display;
      final conflict = owner == display
          ? '$key: $display'
          : '$key: $owner vs $display';
      if (!state.dnsPolicyConflictSources.contains(conflict)) {
        state.dnsPolicyConflictSources.add(conflict);
      }
    }
  }

  for (final entry in rawPolicy.entries) {
    final rawKey = '${entry.key}'.trim();
    if (rawKey.isEmpty) continue;
    final value = _normalizeDnsPolicyValue(entry.value);
    if (value == null) continue;
    final lowerKey = rawKey.toLowerCase();
    if (lowerKey.startsWith('geosite:') || lowerKey.startsWith('rule-set:')) {
      recordEntry(rawKey, value);
      continue;
    }
    for (final part in rawKey.split(',')) {
      final pattern = part.trim();
      if (pattern.isEmpty) continue;
      final normalizedKey = pattern.contains(':')
          ? pattern
          : pattern.toLowerCase();
      recordEntry(normalizedKey, value);
    }
  }
  if (retainedAny) {
    state.retainedDnsPolicySources.add(display);
  }
}

void _collectSingleSource({
  required _CollectedSources state,
  required AggregateSourceInput input,
  required bool enablePrefix,
  required bool excludeAdNodes,
  required Map<String, String> prevByKey,
}) {
  final cleanTag = input.tag.trim();
  if (cleanTag.isNotEmpty) {
    state.tagToSourceId[cleanTag.toLowerCase()] = input.profileId;
  }
  final display = cleanTag.isNotEmpty && input.label.isNotEmpty
      ? '$cleanTag (${input.label})'
      : (input.label.isNotEmpty ? input.label : cleanTag);
  if (input.readError != null) {
    state.failedSources.add(
      '$display: ${sanitizeAggregateLogError(input.readError!)}',
    );
    state.perSourceCounts[input.profileId] = 0;
    return;
  }
  final text = input.yamlText;
  if (text == null || text.trim().isEmpty) {
    state.missingSources.add(display);
    state.perSourceCounts[input.profileId] = 0;
    return;
  }
  final Object? decoded;
  try {
    decoded = loadPlainYaml(text);
  } catch (error) {
    state.failedSources.add('$display: ${sanitizeAggregateLogError(error)}');
    state.perSourceCounts[input.profileId] = 0;
    return;
  }
  if (decoded is! Map<Object?, Object?>) {
    state.failedSources.add('$display: invalid YAML root');
    state.perSourceCounts[input.profileId] = 0;
    return;
  }
  state.readableSources++;
  if (decoded['proxy-providers'] case final Map providers
      when providers.isNotEmpty) {
    state.skippedProxyProviders += providers.length;
  }
  if (decoded['dns'] case final Map dnsMap) {
    if (dnsMap['nameserver-policy'] case final Map policy
        when policy.isNotEmpty) {
      _collectDnsNameserverPolicy(state, display, policy);
    }
    if (_hasPrivateDnsConfig(dnsMap)) {
      state.privateDnsSources.add(display);
    }
  }
  if (decoded['hosts'] case final Map hostsMap when hostsMap.isNotEmpty) {
    state.hostsSources.add(display);
  }
  final rawProxies = decoded['proxies'];
  if (rawProxies is! List) {
    state.perSourceCounts[input.profileId] = 0;
    return;
  }
  final sourceRawMap = state.sameSourceRawToFinal.putIfAbsent(
    input.profileId,
    () => <String, String>{},
  );
  var count = 0;
  var idx = 0;
  for (final item in rawProxies) {
    if (item is! Map<Object?, Object?>) continue;
    final rawName = _normalizeProxyName(item['name']?.toString() ?? '');
    final rawType = (item['type']?.toString() ?? '').trim();
    if (rawName.isEmpty || rawType.isEmpty) continue;
    if (excludeAdNodes && _adNodePattern.hasMatch(rawName)) {
      state.filteredAdCount++;
      continue;
    }
    final safeName = _sanitizeProxyName(rawName);
    final base = enablePrefix && cleanTag.isNotEmpty
        ? '$cleanTag $safeName'
        : safeName;
    final finalName = _allocateUniqueName(base, state.usedNames);
    final cleaned = canonicalizeProxyDefinition(item);
    final rawDialerVal = cleaned.remove('dialer-proxy')?.toString();
    final rawDialer =
        rawDialerVal != null && _normalizeProxyName(rawDialerVal).isNotEmpty
        ? _normalizeProxyName(rawDialerVal)
        : null;
    cleaned['name'] = finalName;
    state.records.add(
      _MergedProxyRecord(
        sourceId: input.profileId,
        tag: cleanTag,
        rawName: rawName,
        finalName: finalName,
        rawDialer: rawDialer,
        proxy: canonicalizeProxyDefinition(cleaned),
      ),
    );
    sourceRawMap.putIfAbsent(rawName, () => finalName);
    if (safeName != rawName) {
      sourceRawMap.putIfAbsent(safeName, () => finalName);
    }
    if (state.globalRawToFinal.containsKey(rawName)) {
      state.globalRawToFinal[rawName] = null;
    } else {
      state.globalRawToFinal[rawName] = finalName;
    }
    final prevName = prevByKey['${input.profileId}:$idx:$rawName'];
    if (prevName != null && prevName != finalName) {
      state.nameRemap[prevName] = finalName;
    }
    count++;
    idx++;
  }
  state.perSourceCounts[input.profileId] = count;
}

AggregateMergeReport _buildReport(
  _CollectedSources state, {
  required int totalProxies,
  required int remappedDialerCount,
  required int droppedDialerCount,
  required List<String> brokenChainNodes,
  required bool allSourcesMissing,
  required DateTime mergedAt,
  String lastError = '',
}) => AggregateMergeReport(
  totalProxies: totalProxies,
  perSourceCounts: Map<int, int>.unmodifiable(state.perSourceCounts),
  filteredAdCount: state.filteredAdCount,
  remappedDialerCount: remappedDialerCount,
  droppedDialerCount: droppedDialerCount,
  brokenChainNodes: List<String>.unmodifiable(brokenChainNodes),
  skippedProxyProviders: state.skippedProxyProviders,
  retainedDnsPolicySources: List<String>.unmodifiable(
    state.retainedDnsPolicySources,
  ),
  dnsPolicyConflictSources: List<String>.unmodifiable(
    state.dnsPolicyConflictSources,
  ),
  privateDnsSources: List<String>.unmodifiable(state.privateDnsSources),
  hostsSources: List<String>.unmodifiable(state.hostsSources),
  failedSources: List<String>.unmodifiable(state.failedSources),
  missingSources: List<String>.unmodifiable(state.missingSources),
  allSourcesMissing: allSourcesMissing,
  lastError: lastError,
  mergedAt: mergedAt,
);

AggregateMergeOutcome mergeAggregateSources({
  required List<AggregateSourceInput> inputs,
  required bool enablePrefix,
  bool excludeAdNodes = false,
  AggregateProfileSpec? previousSpec,
  DateTime? now,
}) {
  final mergedAt = now ?? DateTime.now();
  if (inputs.isEmpty) {
    return AggregateMergeOutcome(
      yamlText: null,
      report: AggregateMergeReport(
        allSourcesMissing: true,
        lastError: 'no_sources',
        mergedAt: mergedAt,
      ),
    );
  }
  final prevByKey = _computePreviousFinalMap(
    inputs: inputs,
    previousSpec: previousSpec,
  );
  final state = _CollectedSources();
  if (previousSpec != null) {
    for (final s in previousSpec.sources) {
      state.tagToSourceId[s.tag.trim().toLowerCase()] = s.profileId;
    }
  }
  for (final input in inputs) {
    _collectSingleSource(
      state: state,
      input: input,
      enablePrefix: enablePrefix,
      excludeAdNodes: excludeAdNodes,
      prevByKey: prevByKey,
    );
  }
  return _finalizeMergedProxies(state, mergedAt);
}

typedef _PrunedDialers = ({
  List<_MergedProxyRecord> alive,
  Map<String, String> resolvedDialers,
  List<String> brokenChainNodes,
  int remappedDialerCount,
  int droppedDialerCount,
});

_PrunedDialers _resolveAndPruneDialers(_CollectedSources state) {
  final initialNames = {for (final r in state.records) r.finalName};
  final resolvedDialers = <String, String>{};
  final brokenChainNodes = <String>[];
  var alive = <_MergedProxyRecord>[];
  var remappedDialerCount = 0;
  var droppedDialerCount = 0;

  void dropRecord(_MergedProxyRecord record) {
    brokenChainNodes.add(record.finalName);
    droppedDialerCount++;
    final current = state.perSourceCounts[record.sourceId] ?? 0;
    state.perSourceCounts[record.sourceId] = current > 0 ? current - 1 : 0;
  }

  for (final record in state.records) {
    final rawDialer = record.rawDialer;
    if (rawDialer == null) {
      alive.add(record);
      continue;
    }
    final resolved = _resolveDialer(
      record: record,
      finalNames: initialNames,
      sameSourceRawToFinal: state.sameSourceRawToFinal,
      previousToNewFinal: state.nameRemap,
      globalRawToFinal: state.globalRawToFinal,
      tagToSourceId: state.tagToSourceId,
    );
    if (resolved == null) {
      dropRecord(record);
      continue;
    }
    if (resolved != rawDialer) remappedDialerCount++;
    resolvedDialers[record.finalName] = resolved;
    alive.add(record);
  }

  var removedAny = true;
  while (removedAny) {
    removedAny = false;
    final aliveNames = {for (final r in alive) r.finalName};
    final nextAlive = <_MergedProxyRecord>[];
    for (final record in alive) {
      final dialer = resolvedDialers[record.finalName];
      if (dialer != null &&
          !_isReservedProxyName(dialer) &&
          !aliveNames.contains(dialer)) {
        resolvedDialers.remove(record.finalName);
        dropRecord(record);
        removedAny = true;
      } else {
        nextAlive.add(record);
      }
    }
    alive = nextAlive;
  }
  brokenChainNodes.sort();
  return (
    alive: alive,
    resolvedDialers: resolvedDialers,
    brokenChainNodes: brokenChainNodes,
    remappedDialerCount: remappedDialerCount,
    droppedDialerCount: droppedDialerCount,
  );
}

AggregateMergeOutcome _finalizeMergedProxies(
  _CollectedSources state,
  DateTime mergedAt,
) {
  final pruned = _resolveAndPruneDialers(state);
  final loopNodes = _findDialerLoopNodes(pruned.resolvedDialers);
  if (loopNodes.isNotEmpty) {
    return AggregateMergeOutcome(
      yamlText: null,
      nameRemap: Map<String, String>.unmodifiable(state.nameRemap),
      report: _buildReport(
        state,
        totalProxies: 0,
        remappedDialerCount: pruned.remappedDialerCount,
        droppedDialerCount: pruned.droppedDialerCount,
        brokenChainNodes: pruned.brokenChainNodes,
        allSourcesMissing: false,
        mergedAt: mergedAt,
        lastError: 'dialer_loop: ${loopNodes.join(', ')}',
      ),
    );
  }

  final mergedProxies = <Map<String, dynamic>>[
    for (final record in pruned.alive)
      if (pruned.resolvedDialers[record.finalName] case final dialer?)
        canonicalizeProxyDefinition({...record.proxy, 'dialer-proxy': dialer})
      else
        record.proxy,
  ];
  final aliveNames = {for (final r in pruned.alive) r.finalName};
  final allMissing = state.readableSources == 0;
  if (mergedProxies.isEmpty) {
    final error = allMissing
        ? 'all_sources_missing'
        : (state.filteredAdCount > 0 ? 'all_nodes_filtered' : 'no_proxies');
    return AggregateMergeOutcome(
      yamlText: null,
      nameRemap: Map<String, String>.unmodifiable(state.nameRemap),
      report: _buildReport(
        state,
        totalProxies: 0,
        remappedDialerCount: pruned.remappedDialerCount,
        droppedDialerCount: pruned.droppedDialerCount,
        brokenChainNodes: pruned.brokenChainNodes,
        allSourcesMissing: allMissing,
        mergedAt: mergedAt,
        lastError: error,
      ),
    );
  }

  var fallbackGroupName = 'Proxy';
  var suffix = 2;
  while (aliveNames.contains(fallbackGroupName)) {
    fallbackGroupName = 'Proxy #$suffix';
    suffix++;
  }
  final doc = <String, Object?>{
    'proxies': mergedProxies,
    'proxy-groups': [
      {
        'name': fallbackGroupName,
        'type': 'select',
        'proxies': [for (final proxy in mergedProxies) proxy['name']!],
      },
    ],
    'rules': ['MATCH,$fallbackGroupName'],
    // Source YAML; attached scripts compose on top and override this section.
    if (state.dnsNameserverPolicy.isNotEmpty)
      'dns': {'nameserver-policy': state.dnsNameserverPolicy},
  };
  return AggregateMergeOutcome(
    yamlText: writeYaml(doc),
    nameRemap: Map<String, String>.unmodifiable(state.nameRemap),
    report: _buildReport(
      state,
      totalProxies: mergedProxies.length,
      remappedDialerCount: pruned.remappedDialerCount,
      droppedDialerCount: pruned.droppedDialerCount,
      brokenChainNodes: pruned.brokenChainNodes,
      allSourcesMissing: false,
      mergedAt: mergedAt,
    ),
  );
}

ProfileOverrides remapAggregateOverridesDialers(
  ProfileOverrides overrides,
  Map<String, String> nameRemap,
) {
  if (nameRemap.isEmpty) return overrides;
  LinkedProxy remapLinked(LinkedProxy link) {
    if (link.proxy != null || link.name.isEmpty) return link;
    final mapped = nameRemap[link.name];
    return mapped == null ? link : link.copyWith(name: mapped);
  }

  Map<String, LinkedProxy> remapEntries(
    Map<String, LinkedProxy> source, {
    required bool remapKeys,
  }) {
    if (source.isEmpty) return source;
    final next = <String, LinkedProxy>{};
    for (final entry in source.entries) {
      final key = remapKeys ? (nameRemap[entry.key] ?? entry.key) : entry.key;
      next[key] = remapLinked(entry.value);
    }
    return next;
  }

  final tailscale = overrides.tailscaleDialerProxy;
  return overrides.copyWith(
    landingProxies: remapEntries(overrides.landingProxies, remapKeys: false),
    proxyExits: remapEntries(overrides.proxyExits, remapKeys: true),
    dialerProxies: remapEntries(overrides.dialerProxies, remapKeys: true),
    tailscaleDialerProxy: tailscale == null
        ? null
        : (nameRemap[tailscale] ?? tailscale),
  );
}

bool shouldPreserveExistingAggregate(
  AggregateMergeOutcome outcome, {
  required bool hasExistingConfig,
}) {
  if (!hasExistingConfig) return false;
  return !outcome.succeeded || outcome.report.failedSources.isNotEmpty;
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
