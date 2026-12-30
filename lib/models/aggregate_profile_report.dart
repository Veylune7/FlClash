part of 'aggregate_profile.dart';

@immutable
class AggregateMergeReport {
  final int totalProxies;
  final Map<int, int> perSourceCounts;
  final int inlineNodeCount;
  final int droppedDialerCount;
  final List<String> brokenChainNodes;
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
    this.brokenChainNodes = const [],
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
      brokenChainNodes.isNotEmpty ||
      skippedProxyProviders > 0 ||
      privateDnsSources.isNotEmpty ||
      hostsSources.isNotEmpty ||
      failedSources.isNotEmpty;

  AggregateMergeReport copyWith({
    int? totalProxies,
    Map<int, int>? perSourceCounts,
    int? inlineNodeCount,
    int? droppedDialerCount,
    List<String>? brokenChainNodes,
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
    brokenChainNodes: brokenChainNodes ?? this.brokenChainNodes,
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
      'brokenChainNodes': brokenChainNodes,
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
      brokenChainNodes: strList(map['brokenChainNodes']),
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
          const ListEquality<String>().equals(
            other.brokenChainNodes,
            brokenChainNodes,
          ) &&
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
    const ListEquality<String>().hash(brokenChainNodes),
    skippedProxyProviders,
    const ListEquality<String>().hash(privateDnsSources),
    const ListEquality<String>().hash(hostsSources),
    const ListEquality<String>().hash(failedSources),
    allSourcesMissing,
    lastError,
    mergedAt,
  );
}
