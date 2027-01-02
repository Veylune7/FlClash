part of 'aggregate_profile.dart';

@immutable
class AggregateMergeReport {
  final int totalProxies;
  final Map<int, int> perSourceCounts;
  final int filteredAdCount;
  final int remappedDialerCount;
  final int droppedDialerCount;
  final List<String> brokenChainNodes;
  final int skippedProxyProviders;
  final List<String> retainedDnsPolicySources;
  final List<String> dnsPolicyConflictSources;
  final List<String> privateDnsSources;
  final List<String> hostsSources;
  final List<String> failedSources;
  final List<String> missingSources;
  final bool allSourcesMissing;
  final String lastError;
  final DateTime? mergedAt;

  const AggregateMergeReport({
    this.totalProxies = 0,
    this.perSourceCounts = const {},
    this.filteredAdCount = 0,
    this.remappedDialerCount = 0,
    this.droppedDialerCount = 0,
    this.brokenChainNodes = const [],
    this.skippedProxyProviders = 0,
    this.retainedDnsPolicySources = const [],
    this.dnsPolicyConflictSources = const [],
    this.privateDnsSources = const [],
    this.hostsSources = const [],
    this.failedSources = const [],
    this.missingSources = const [],
    this.allSourcesMissing = false,
    this.lastError = '',
    this.mergedAt,
  });

  bool get hasWarnings =>
      allSourcesMissing ||
      lastError.isNotEmpty ||
      droppedDialerCount > 0 ||
      brokenChainNodes.isNotEmpty ||
      skippedProxyProviders > 0 ||
      dnsPolicyConflictSources.isNotEmpty ||
      privateDnsSources.isNotEmpty ||
      hostsSources.isNotEmpty ||
      failedSources.isNotEmpty ||
      missingSources.isNotEmpty;

  AggregateMergeReport copyWith({
    int? totalProxies,
    Map<int, int>? perSourceCounts,
    int? filteredAdCount,
    int? remappedDialerCount,
    int? droppedDialerCount,
    List<String>? brokenChainNodes,
    int? skippedProxyProviders,
    List<String>? retainedDnsPolicySources,
    List<String>? dnsPolicyConflictSources,
    List<String>? privateDnsSources,
    List<String>? hostsSources,
    List<String>? failedSources,
    List<String>? missingSources,
    bool? allSourcesMissing,
    String? lastError,
    DateTime? mergedAt,
  }) => AggregateMergeReport(
    totalProxies: totalProxies ?? this.totalProxies,
    perSourceCounts: perSourceCounts ?? this.perSourceCounts,
    filteredAdCount: filteredAdCount ?? this.filteredAdCount,
    remappedDialerCount: remappedDialerCount ?? this.remappedDialerCount,
    droppedDialerCount: droppedDialerCount ?? this.droppedDialerCount,
    brokenChainNodes: brokenChainNodes ?? this.brokenChainNodes,
    skippedProxyProviders: skippedProxyProviders ?? this.skippedProxyProviders,
    retainedDnsPolicySources:
        retainedDnsPolicySources ?? this.retainedDnsPolicySources,
    dnsPolicyConflictSources:
        dnsPolicyConflictSources ?? this.dnsPolicyConflictSources,
    privateDnsSources: privateDnsSources ?? this.privateDnsSources,
    hostsSources: hostsSources ?? this.hostsSources,
    failedSources: failedSources ?? this.failedSources,
    missingSources: missingSources ?? this.missingSources,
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
      'filteredAdCount': filteredAdCount,
      'remappedDialerCount': remappedDialerCount,
      'droppedDialerCount': droppedDialerCount,
      'brokenChainNodes': brokenChainNodes,
      'skippedProxyProviders': skippedProxyProviders,
      'retainedDnsPolicySources': retainedDnsPolicySources,
      'dnsPolicyConflictSources': dnsPolicyConflictSources,
      'privateDnsSources': privateDnsSources,
      'hostsSources': hostsSources,
      'failedSources': failedSources,
      'missingSources': missingSources,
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
      perSourceCounts: Map<int, int>.unmodifiable(counts),
      filteredAdCount: (map['filteredAdCount'] as num?)?.toInt() ?? 0,
      remappedDialerCount: (map['remappedDialerCount'] as num?)?.toInt() ?? 0,
      droppedDialerCount: (map['droppedDialerCount'] as num?)?.toInt() ?? 0,
      brokenChainNodes: List<String>.unmodifiable(
        strList(map['brokenChainNodes']),
      ),
      skippedProxyProviders:
          (map['skippedProxyProviders'] as num?)?.toInt() ?? 0,
      retainedDnsPolicySources: List<String>.unmodifiable(
        strList(map['retainedDnsPolicySources']),
      ),
      dnsPolicyConflictSources: List<String>.unmodifiable(
        strList(map['dnsPolicyConflictSources']),
      ),
      privateDnsSources: List<String>.unmodifiable(
        strList(map['privateDnsSources']),
      ),
      hostsSources: List<String>.unmodifiable(strList(map['hostsSources'])),
      failedSources: List<String>.unmodifiable(strList(map['failedSources'])),
      missingSources: List<String>.unmodifiable(strList(map['missingSources'])),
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
          other.filteredAdCount == filteredAdCount &&
          other.remappedDialerCount == remappedDialerCount &&
          other.droppedDialerCount == droppedDialerCount &&
          const ListEquality<String>().equals(
            other.brokenChainNodes,
            brokenChainNodes,
          ) &&
          other.skippedProxyProviders == skippedProxyProviders &&
          const ListEquality<String>().equals(
            other.retainedDnsPolicySources,
            retainedDnsPolicySources,
          ) &&
          const ListEquality<String>().equals(
            other.dnsPolicyConflictSources,
            dnsPolicyConflictSources,
          ) &&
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
          const ListEquality<String>().equals(
            other.missingSources,
            missingSources,
          ) &&
          other.allSourcesMissing == allSourcesMissing &&
          other.lastError == lastError &&
          other.mergedAt == mergedAt;

  @override
  int get hashCode => Object.hash(
    totalProxies,
    const MapEquality<int, int>().hash(perSourceCounts),
    filteredAdCount,
    remappedDialerCount,
    droppedDialerCount,
    const ListEquality<String>().hash(brokenChainNodes),
    skippedProxyProviders,
    const ListEquality<String>().hash(retainedDnsPolicySources),
    const ListEquality<String>().hash(dnsPolicyConflictSources),
    const ListEquality<String>().hash(privateDnsSources),
    const ListEquality<String>().hash(hostsSources),
    const ListEquality<String>().hash(failedSources),
    const ListEquality<String>().hash(missingSources),
    allSourcesMissing,
    lastError,
    mergedAt,
  );
}
