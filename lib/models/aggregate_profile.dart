import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/custom_profile_issues.dart';
import 'package:fl_clash/models/profile.dart';
import 'package:flutter/foundation.dart';

part 'aggregate_profile_merge.dart';
part 'aggregate_profile_report.dart';

const aggregateMigrationRememberedKey = 'kirz_aggregate_migration';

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
  r'(?:\u673a\u573a|\u8ba2\u9605|\u5907\u7528|\u5b98\u7f51|\u6d41\u91cf|'
  r'\u5269\u4f59|\u5230\u671f|\u91cd\u7f6e|\u7ef4\u62a4|\u5931\u8054|'
  r'\u516c\u544a|\u7f51\u5740|\u5957\u9910|\u8fd4\u5229)',
);
final _adNodePattern = RegExp(
  r'(?:\u5269\u4f59|\u5269\u9918|\u5df2\u7528|\u6d41\u91cf\s*[:\uff1a]|'
  r'\u5230\u671f|\u8fc7\u671f|\u904e\u671f|\u6709\u6548\u671f|\u91cd\u7f6e|'
  r'\u5b98\u7f51|\u5b98\u7db2|\u7f51\u5740|\u7db2\u5740|\u57df\u540d|'
  r'\u516c\u544a|\u5957\u9910|\u5ba2\u670d|\u7fa4\u7ec4|\u7fa4\u7d44|'
  r'\u9891\u9053|\u983b\u9053|\u5931\u8054|\u8fd4\u5229|'
  r'traffic|remaining|expir|reset|website|telegram|(?<![a-z])tg(?![a-z]))',
  caseSensitive: false,
);
final _tagRegionPattern = RegExp(
  r'(?:\u9999\u6e2f|\u53f0\u6e7e|\u53f0\u7063|\u65e5\u672c|\u65b0\u52a0\u5761|'
  r'\u72ee\u57ce|\u7345\u57ce|\u7f8e\u56fd|\u7f8e\u570b|\u97e9\u56fd|'
  r'\u97d3\u570b|\u82f1\u56fd|\u82f1\u570b|\u5fb7\u56fd|\u5fb7\u570b|'
  r'\u6cd5\u56fd|\u6cd5\u570b|'
  r'(?<![A-Za-z])(?:HK|TW|JP|SG|US|USA|KR|UK|GB|DE|FR|CA|AU)(?![A-Za-z]))',
  caseSensitive: false,
);

enum AggregateTagIssue {
  empty,
  tooLong,
  hasWhitespace,
  duplicate,
  looksLikeDomain,
  containsAdKeyword,
  containsRegionKeyword,
  looksLikeMultiplier,
}

enum AggregateSourceIssue {
  empty,
  selfReference,
  duplicateSource,
  customProfile,
  nestedAggregate,
  usedByOtherAggregate,
  cycle,
}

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
class AggregateInvalidSource {
  final int profileId;
  final String tag;
  final String label;

  const AggregateInvalidSource({
    required this.profileId,
    required this.tag,
    this.label = '',
  });

  String get displayName {
    if (tag.isNotEmpty && label.isNotEmpty) return '$tag ($label)';
    if (label.isNotEmpty) return label;
    if (tag.isNotEmpty) return tag;
    return '$profileId';
  }

  Map<String, Object?> toJson() => {
    'profileId': profileId,
    'tag': tag,
    if (label.isNotEmpty) 'label': label,
  };

  static AggregateInvalidSource? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['profileId'];
    if (id is! int) return null;
    final tag = raw['tag'] is String ? (raw['tag']! as String).trim() : '';
    final label = raw['label'] is String
        ? (raw['label']! as String).trim()
        : '';
    return AggregateInvalidSource(profileId: id, tag: tag, label: label);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AggregateInvalidSource &&
          other.profileId == profileId &&
          other.tag == tag &&
          other.label == label;

  @override
  int get hashCode => Object.hash(profileId, tag, label);
}

@immutable
class AggregateProfileSpec {
  final int profileId;
  final List<AggregateSource> sources;
  final List<AggregateInvalidSource> invalidSources;
  final bool enablePrefix;
  final bool excludeAdNodes;
  final List<String> migrationInlineNodes;
  final AggregateMergeReport? lastReport;

  const AggregateProfileSpec({
    required this.profileId,
    required this.sources,
    this.invalidSources = const [],
    this.enablePrefix = true,
    this.excludeAdNodes = false,
    this.migrationInlineNodes = const [],
    this.lastReport,
  });

  Set<int> get sourceIds => {for (final s in sources) s.profileId};

  bool get hasAnySource => sources.isNotEmpty;

  bool get hasInvalidSources => invalidSources.isNotEmpty;

  bool get hasMigrationInlineNodes => migrationInlineNodes.isNotEmpty;

  Set<String> get allTags => {for (final s in sources) s.tag};

  AggregateProfileSpec copyWith({
    int? profileId,
    List<AggregateSource>? sources,
    List<AggregateInvalidSource>? invalidSources,
    bool? enablePrefix,
    bool? excludeAdNodes,
    List<String>? migrationInlineNodes,
    AggregateMergeReport? lastReport,
    bool clearReport = false,
  }) => AggregateProfileSpec(
    profileId: profileId ?? this.profileId,
    sources: sources ?? this.sources,
    invalidSources: invalidSources ?? this.invalidSources,
    enablePrefix: enablePrefix ?? this.enablePrefix,
    excludeAdNodes: excludeAdNodes ?? this.excludeAdNodes,
    migrationInlineNodes: migrationInlineNodes ?? this.migrationInlineNodes,
    lastReport: clearReport ? null : (lastReport ?? this.lastReport),
  );

  Map<String, Object?> toJson() => {
    'profileId': profileId,
    'sources': [for (final s in sources) s.toJson()],
    if (invalidSources.isNotEmpty)
      'invalidSources': [for (final s in invalidSources) s.toJson()],
    'enablePrefix': enablePrefix,
    'excludeAdNodes': excludeAdNodes,
    if (migrationInlineNodes.isNotEmpty)
      'migrationInlineNodes': migrationInlineNodes,
    if (lastReport != null) 'lastReport': lastReport!.toJson(),
  };

  String toJsonString() => json.encode(toJson());

  static AggregateProfileSpec? fromJsonString(String raw, {int? expectedId}) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      final spec = fromJson(decoded);
      if (spec == null) return null;
      if (expectedId != null && spec.profileId != expectedId) {
        return spec.copyWith(profileId: expectedId);
      }
      return spec;
    } catch (_) {
      return null;
    }
  }

  static AggregateProfileSpec? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final profileId = raw['profileId'];
    if (profileId is! int) return null;
    final sources = <AggregateSource>[];
    final seenIds = <int>{};
    if (raw['sources'] case final List rawSources) {
      for (final item in rawSources) {
        final parsed = AggregateSource.fromJson(item);
        if (parsed != null &&
            parsed.profileId != profileId &&
            seenIds.add(parsed.profileId)) {
          sources.add(parsed);
        }
      }
    }
    final invalidSources = <AggregateInvalidSource>[];
    final seenInvalid = <int>{};
    if (raw['invalidSources'] case final List rawInvalid) {
      for (final item in rawInvalid) {
        final parsed = AggregateInvalidSource.fromJson(item);
        if (parsed != null && seenInvalid.add(parsed.profileId)) {
          invalidSources.add(parsed);
        }
      }
    }
    final migrationInline = <String>[
      if (raw['migrationInlineNodes'] case final List rawInline)
        for (final item in rawInline)
          if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
    final report = raw['lastReport'] is Map
        ? AggregateMergeReport.fromJson(
            raw['lastReport']! as Map<Object?, Object?>,
          )
        : null;
    return AggregateProfileSpec(
      profileId: profileId,
      sources: List<AggregateSource>.unmodifiable(sources),
      invalidSources: List<AggregateInvalidSource>.unmodifiable(invalidSources),
      enablePrefix: raw['enablePrefix'] != false,
      excludeAdNodes: raw['excludeAdNodes'] == true,
      migrationInlineNodes: List<String>.unmodifiable(migrationInline),
      lastReport: report,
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
          const ListEquality<AggregateInvalidSource>().equals(
            other.invalidSources,
            invalidSources,
          ) &&
          other.enablePrefix == enablePrefix &&
          other.excludeAdNodes == excludeAdNodes &&
          const ListEquality<String>().equals(
            other.migrationInlineNodes,
            migrationInlineNodes,
          ) &&
          other.lastReport == lastReport;

  @override
  int get hashCode => Object.hash(
    profileId,
    const ListEquality<AggregateSource>().hash(sources),
    const ListEquality<AggregateInvalidSource>().hash(invalidSources),
    enablePrefix,
    excludeAdNodes,
    const ListEquality<String>().hash(migrationInlineNodes),
    lastReport,
  );
}

@immutable
class AggregateMigrationItem {
  final int? profileId;
  final String label;
  final String reason;
  final List<String> inlineNodes;

  const AggregateMigrationItem({
    this.profileId,
    this.label = '',
    this.reason = '',
    this.inlineNodes = const [],
  });

  static AggregateMigrationItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final profileId = raw['profileId'] is int ? raw['profileId']! as int : null;
    final label = raw['label'] is String ? (raw['label']! as String).trim() : '';
    final reason = raw['reason'] is String
        ? (raw['reason']! as String).trim()
        : '';
    final nodes = <String>[
      if (raw['inlineNodes'] case final List rawNodes)
        for (final item in rawNodes)
          if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
    return AggregateMigrationItem(
      profileId: profileId,
      label: label,
      reason: reason,
      inlineNodes: List<String>.unmodifiable(nodes),
    );
  }
}

@immutable
class AggregateMigrationNotice {
  final String status;
  final int migratedCount;
  final int invalidSourceCount;
  final int? unsupportedVersion;
  final String error;
  final List<AggregateMigrationItem> droppedInlineItems;
  final List<AggregateMigrationItem> unmigrated;

  const AggregateMigrationNotice({
    required this.status,
    this.migratedCount = 0,
    this.invalidSourceCount = 0,
    this.unsupportedVersion,
    this.error = '',
    this.droppedInlineItems = const [],
    this.unmigrated = const [],
  });

  bool get isDismissed => status == 'dismissed';

  bool get hasActionableNotice =>
      !isDismissed &&
      (status == 'parse_error' ||
          status == 'unsupported_version' ||
          droppedInlineItems.isNotEmpty ||
          unmigrated.isNotEmpty ||
          invalidSourceCount > 0);

  List<String> get allDroppedInlineNodes => [
    for (final item in droppedInlineItems) ...item.inlineNodes,
    for (final item in unmigrated) ...item.inlineNodes,
  ];

  static AggregateMigrationNotice? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) return null;
      final status = decoded['status'] is String
          ? decoded['status']! as String
          : '';
      if (status.isEmpty) return null;
      List<AggregateMigrationItem> parseItems(Object? value) => [
        if (value is List)
          for (final item in value)
            if (AggregateMigrationItem.fromJson(item) case final parsed?)
              parsed,
      ];
      return AggregateMigrationNotice(
        status: status,
        migratedCount: (decoded['migratedCount'] as num?)?.toInt() ?? 0,
        invalidSourceCount:
            (decoded['invalidSourceCount'] as num?)?.toInt() ?? 0,
        unsupportedVersion: (decoded['version'] as num?)?.toInt(),
        error: decoded['error'] is String ? decoded['error']! as String : '',
        droppedInlineItems: List<AggregateMigrationItem>.unmodifiable(
          parseItems(decoded['droppedInlineItems']),
        ),
        unmigrated: List<AggregateMigrationItem>.unmodifiable(
          parseItems(decoded['unmigrated']),
        ),
      );
    } catch (_) {
      return null;
    }
  }
}

String defaultAggregateTag(int index, {Set<String> existingTags = const {}}) {
  final lowerExisting = {for (final t in existingTags) t.trim().toLowerCase()};
  var n = index + 1;
  while (true) {
    final candidate = 'S$n';
    if (!lowerExisting.contains(candidate.toLowerCase())) {
      return candidate;
    }
    n++;
  }
}

AggregateTagIssue? validateAggregateTag(
  String raw, {
  Set<String> existingTags = const {},
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return AggregateTagIssue.empty;
  if (trimmed.length > 16) return AggregateTagIssue.tooLong;
  if (_proxyNameBlank.hasMatch(trimmed) || trimmed.contains(' ')) {
    return AggregateTagIssue.hasWhitespace;
  }
  final lower = trimmed.toLowerCase();
  if (existingTags.any((t) => t.trim().toLowerCase() == lower)) {
    return AggregateTagIssue.duplicate;
  }
  if (_tagDomainPattern.hasMatch(trimmed)) {
    return AggregateTagIssue.looksLikeDomain;
  }
  if (_tagAdPattern.hasMatch(trimmed)) {
    return AggregateTagIssue.containsAdKeyword;
  }
  if (_tagRegionPattern.hasMatch(trimmed)) {
    return AggregateTagIssue.containsRegionKeyword;
  }
  if (trimmed.contains('\u500d\u7387') ||
      parseProxyMultiplier(trimmed) != null) {
    return AggregateTagIssue.looksLikeMultiplier;
  }
  return null;
}

AggregateSourceIssue? validateAggregateSources({
  required int profileId,
  required List<AggregateSource> sources,
  required Map<int, Profile> profilesById,
  required Map<int, AggregateProfileSpec> existingSpecs,
}) {
  if (sources.isEmpty) return AggregateSourceIssue.empty;
  final seen = <int>{};
  for (final entry in existingSpecs.entries) {
    if (entry.key != profileId && entry.value.sourceIds.contains(profileId)) {
      return AggregateSourceIssue.usedByOtherAggregate;
    }
  }
  for (final source in sources) {
    if (source.profileId == profileId) {
      return AggregateSourceIssue.selfReference;
    }
    if (!seen.add(source.profileId)) {
      return AggregateSourceIssue.duplicateSource;
    }
    if (existingSpecs.containsKey(source.profileId)) {
      return AggregateSourceIssue.nestedAggregate;
    }
    final profile = profilesById[source.profileId];
    if (profile != null && profile.type == ProfileType.custom) {
      return AggregateSourceIssue.customProfile;
    }
  }
  final graph = <int, List<int>>{
    for (final entry in existingSpecs.entries)
      entry.key: [for (final s in entry.value.sources) s.profileId],
    profileId: [for (final s in sources) s.profileId],
  };
  if (_hasSourceCycle(graph, profileId)) {
    return AggregateSourceIssue.cycle;
  }
  return null;
}

bool _hasSourceCycle(Map<int, List<int>> graph, int start) {
  final visited = <int>{};
  final stack = <int>{};
  bool dfs(int node) {
    if (!stack.add(node)) return true;
    if (visited.add(node)) {
      for (final next in graph[node] ?? const <int>[]) {
        if (dfs(next)) return true;
      }
    }
    stack.remove(node);
    return false;
  }

  return dfs(start);
}

final _sensitiveLinkPattern = RegExp(
  r'''(?:vless|vmess|ss|ssr|trojan|hysteria2?|hy2|tuic|socks5?|https?|anytls|wireguard|wg|snell)://[^\s'")\]\},]+''',
  caseSensitive: false,
);
final _sensitiveDoubleQuotedSecretPattern = RegExp(
  r'''(["']?\b(?:password|username|short[-_]?id|public[-_]?key|private[-_]?key|age[-_]?secret[-_]?key|uuid|secret|token|psk|auth[-_]?str|auth[-_]?key|access[-_]?token|api[-_]?key)\b["']?\s*[:=]\s*)"(?:\\.|[^"\\\r\n])*"''',
  caseSensitive: false,
);
final _sensitiveSingleQuotedSecretPattern = RegExp(
  r"""(["']?\b(?:password|username|short[-_]?id|public[-_]?key|private[-_]?key|age[-_]?secret[-_]?key|uuid|secret|token|psk|auth[-_]?str|auth[-_]?key|access[-_]?token|api[-_]?key)\b["']?\s*[:=]\s*)'(?:\\.|[^'\\\r\n])*'""",
  caseSensitive: false,
);
final _sensitiveUnquotedSecretPattern = RegExp(
  r'''(["']?\b(?:password|username|short[-_]?id|public[-_]?key|private[-_]?key|age[-_]?secret[-_]?key|uuid|secret|token|psk|auth[-_]?str|auth[-_]?key|access[-_]?token|api[-_]?key)\b["']?\s*[:=]\s*)[^\s,}\]"'&;\r\n]+''',
  caseSensitive: false,
);
final _sensitiveDefinitionKeyPattern = RegExp(
  r'''["']?\bdefinition\b["']?\s*[:=][ \t]*''',
  caseSensitive: false,
);

String sanitizeAggregateLogError(Object error) {
  final raw = compactError(error);
  final withoutDefs = _redactDefinitionBlocks(raw);
  return withoutDefs
      .replaceAll(_sensitiveLinkPattern, '[redacted-link]')
      .replaceAllMapped(
        _sensitiveDoubleQuotedSecretPattern,
        (m) => '${m.group(1)}"[redacted]"',
      )
      .replaceAllMapped(
        _sensitiveSingleQuotedSecretPattern,
        (m) => "${m.group(1)}'[redacted]'",
      )
      .replaceAllMapped(
        _sensitiveUnquotedSecretPattern,
        (m) => '${m.group(1)}[redacted]',
      );
}

String _redactDefinitionBlocks(String input) {
  final out = StringBuffer();
  var cursor = 0;
  while (cursor < input.length) {
    final match = _sensitiveDefinitionKeyPattern
        .allMatches(input, cursor)
        .firstOrNull;
    if (match == null) {
      out.write(input.substring(cursor));
      break;
    }
    final end = match.end;
    final rest = input.substring(end);
    final trimmed = rest.trimLeft();
    if (trimmed.startsWith('{')) {
      final leading = rest.length - trimmed.length;
      final closeLen = _findBalancedBrace(trimmed);
      if (closeLen != null) {
        _writeRedactedDefinition(out, input.substring(cursor, end));
        cursor = end + leading + closeLen;
        continue;
      }
    }
    final scalarRest = _stripYamlBlockHeader(rest);
    if (scalarRest.startsWith('\n') || scalarRest.startsWith('\r\n')) {
      final prevNewline = input.lastIndexOf('\n', match.start);
      final lineStart = prevNewline < 0 ? 0 : prevNewline + 1;
      final baseIndent = _leadingIndent(input.substring(lineStart, match.start));
      final blockLen = _indentedYamlBlockLen(scalarRest, baseIndent);
      if (blockLen > 0) {
        _writeRedactedDefinition(out, input.substring(cursor, end));
        cursor = end + (rest.length - scalarRest.length) + blockLen;
        continue;
      }
    }
    out.write(input.substring(cursor, end));
    cursor = end;
  }
  return out.toString();
}

void _writeRedactedDefinition(StringBuffer out, String prefix) {
  out.write(prefix);
  if (!prefix.endsWith(' ') && !prefix.endsWith('\t')) {
    out.write(' ');
  }
  out.write('[redacted]');
}

String _stripYamlBlockHeader(String rest) {
  for (final header in const ['|-', '|+', '>-', '>+', '|', '>']) {
    if (rest.startsWith(header)) {
      return rest.substring(header.length);
    }
  }
  return rest;
}

int? _findBalancedBrace(String text) {
  var depth = 0;
  var inString = false;
  var quote = '';
  var escaped = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == quote) {
        inString = false;
      }
      continue;
    }
    if (ch == '"' || ch == "'") {
      inString = true;
      quote = ch;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return i + 1;
    }
  }
  return null;
}

int _leadingIndent(String text) {
  var count = 0;
  while (count < text.length && (text[count] == ' ' || text[count] == '\t')) {
    count++;
  }
  return count;
}

int _indentedYamlBlockLen(String rest, int baseIndent) {
  var pos = 0;
  var hasChild = false;
  while (pos < rest.length) {
    final nextNl = rest.indexOf('\n', pos);
    final lineEnd = nextNl < 0 ? rest.length : nextNl + 1;
    final rawLine = rest.substring(pos, lineEnd);
    final stripped = rawLine.replaceAll(RegExp(r'[\r\n]+$'), '');
    if (pos == 0 && stripped.isEmpty) {
      pos = lineEnd;
      continue;
    }
    if (stripped.trim().isEmpty) {
      pos = lineEnd;
      continue;
    }
    final indent = _leadingIndent(stripped);
    if (indent > baseIndent) {
      hasChild = true;
      pos = lineEnd;
    } else {
      break;
    }
  }
  if (!hasChild) return 0;
  final slice = rest.substring(0, pos);
  if (slice.endsWith('\r\n')) return pos - 2;
  if (slice.endsWith('\n')) return pos - 1;
  return pos;
}

class AggregateRebuildCoordinator {
  final Duration debounce;
  final Future<void> Function(Set<int> ids) onRun;

  Timer? _timer;
  final Set<int> _pending = <int>{};
  bool _running = false;
  bool _disposed = false;
  Completer<void>? _idle;

  AggregateRebuildCoordinator({
    required this.onRun,
    this.debounce = const Duration(milliseconds: 500),
  });

  bool get isRunning => _running;

  Future<void> get idle => _idle?.future ?? Future<void>.value();

  void schedule(Iterable<int> ids) {
    if (_disposed) return;
    _pending.addAll(ids);
    if (_pending.isEmpty) return;
    _idle ??= Completer<void>();
    if (_running) return;
    _timer?.cancel();
    _timer = Timer(debounce, _drain);
  }

  Future<void> _drain() async {
    if (_disposed || _running) return;
    _running = true;
    try {
      while (!_disposed && _pending.isNotEmpty) {
        final batch = Set<int>.of(_pending);
        _pending.clear();
        await onRun(batch);
      }
    } finally {
      _running = false;
      if (!_disposed && _pending.isNotEmpty) {
        _timer?.cancel();
        _timer = Timer(debounce, _drain);
      } else {
        final completer = _idle;
        _idle = null;
        if (completer != null && !completer.isCompleted) {
          completer.complete();
        }
      }
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    final completer = _idle;
    _idle = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }
}
