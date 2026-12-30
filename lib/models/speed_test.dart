import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

typedef SpeedTestJson = Map<String, Object?>;

const speedTestDurations = [5, 10, 15, 20];
const speedTestStreamOptions = [1, 4, 8];
const speedTestGaugeMarks = [
  0.0,
  5.0,
  10.0,
  50.0,
  100.0,
  250.0,
  500.0,
  750.0,
  1000.0,
];
const speedTestConnectTimeoutMs = 12000;
const speedTestStallTimeoutMs = 5000;
const speedTestRetentionDays = 14;
const speedTestMaxRecords = 100;

enum SpeedTestProvider {
  cloudflare('cloudflare', 'Cloudflare', 'speed.cloudflare.com（25 MB 续下）'),
  apple('apple', 'Apple', 'mensura.cdn-apple.com'),
  speedtest('speedtest', 'Speedtest', 'Ookla 自动测延选服');

  const SpeedTestProvider(this.id, this.label, this.description);

  final String id;
  final String label;
  final String description;

  static SpeedTestProvider parse(Object? raw) {
    final name = raw?.toString().toLowerCase() ?? '';
    return values.firstWhere(
      (item) => item.id == name,
      orElse: () => SpeedTestProvider.cloudflare,
    );
  }
}

enum SpeedTestFuse {
  mb500(500 * 1024 * 1024, '500 MB'),
  gb1(1024 * 1024 * 1024, '1 GB'),
  gb2(2 * 1024 * 1024 * 1024, '2 GB');

  const SpeedTestFuse(this.bytes, this.label);

  final int bytes;
  final String label;

  static SpeedTestFuse parse(Object? raw) {
    if (raw is int) {
      return values.firstWhere(
        (item) => item.bytes == raw,
        orElse: () => SpeedTestFuse.mb500,
      );
    }
    final name = raw?.toString() ?? '';
    return values.firstWhere(
      (item) => item.name == name,
      orElse: () => SpeedTestFuse.mb500,
    );
  }
}

SpeedTestFuse defaultSpeedTestFuseFor({required bool isHighMultiplier}) {
  return SpeedTestFuse.mb500;
}

bool _isPrivateOrReservedSpeedTestHost(String rawHost) {
  final host = rawHost.trim().toLowerCase();
  if (host.isEmpty) return true;
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      host.endsWith('.internal')) {
    return true;
  }
  final unbracketed = host.startsWith('[') && host.endsWith(']')
      ? host.substring(1, host.length - 1)
      : host;
  final addr = InternetAddress.tryParse(unbracketed);
  if (addr == null) return false;
  final b = addr.rawAddress;
  bool isBlockedV4(List<int> v) {
    final (x, y) = (v[0], v[1]);
    return x == 0 ||
        x == 10 ||
        x == 127 ||
        x >= 224 ||
        (x == 100 && y >= 64 && y < 128) ||
        (x == 169 && y == 254) ||
        (x == 172 && y >= 16 && y < 32) ||
        (x == 192 && y == 0 && v[2] == 0) ||
        (x == 192 && y == 168) ||
        (x == 198 && (y == 18 || y == 19));
  }

  if (b.length == 4) return isBlockedV4(b);
  final mapped =
      b.take(10).every((x) => x == 0) && b[10] == 255 && b[11] == 255;
  if (mapped) return isBlockedV4(b.sublist(12));
  return (b[0] & 0xE0) != 0x20;
}

String? validateCustomSpeedTestUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return '请输入测速地址';
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    return '测速地址格式无效';
  }
  if (uri.scheme != 'https') {
    return '自定义测速源仅支持 https://';
  }
  if (uri.userInfo.isNotEmpty) {
    return '自定义测速源不允许包含账号或密码';
  }
  if (_isPrivateOrReservedSpeedTestHost(uri.host)) {
    return '不允许对内网或本机地址测速';
  }
  return null;
}

int billedTrafficBytes(int bytes, double multiplier) {
  if (bytes <= 0) return 0;
  if (!multiplier.isFinite || multiplier <= 0) return 0;
  return (bytes * multiplier).round();
}

String formatSpeedValue(double mbps) {
  final safe = mbps.isFinite && mbps > 0 ? mbps : 0.0;
  if (safe >= 1000) {
    return (safe / 1000).toStringAsFixed(2);
  }
  return safe.toStringAsFixed(safe >= 100 ? 0 : 1);
}

String formatSpeedUnit(double mbps) =>
    mbps.isFinite && mbps >= 1000 ? 'Gbps' : 'Mbps';

String formatSpeedMbps(double mbps) =>
    '${formatSpeedValue(mbps)} ${formatSpeedUnit(mbps)}';

String formatSpeedBytesPerSec(double mbps) {
  final mbPerSec = mbps.isFinite && mbps > 0 ? mbps / 8.0 : 0.0;
  return '${mbPerSec.toStringAsFixed(mbPerSec >= 10 ? 1 : 2)} MB/s';
}

String formatTransferBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  const kb = 1024;
  if (bytes >= gb) {
    return '${(bytes / gb).toStringAsFixed(2)} GB';
  }
  if (bytes >= mb) {
    final value = bytes / mb;
    return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} MB';
  }
  if (bytes >= kb) {
    return '${(bytes / kb).toStringAsFixed(0)} KB';
  }
  return '$bytes B';
}

double speedGaugeFraction(double mbps) {
  if (!mbps.isFinite || mbps <= 0) return 0;
  final segments = speedTestGaugeMarks.length - 1;
  for (var i = 0; i < segments; i++) {
    final low = speedTestGaugeMarks[i];
    final high = speedTestGaugeMarks[i + 1];
    if (mbps <= high) {
      return (i + (mbps - low) / (high - low)) / segments;
    }
  }
  return 1;
}

List<(double, double)> smoothThroughputPoints(
  List<(double, double)> points, {
  int maxPoints = 40,
}) {
  final len = points.length;
  if (len < 2) return const [];
  final firstX = points.first.$1.clamp(0.0, 1.0);
  final lastX = points.last.$1.clamp(0.0, 1.0);
  final span = lastX - firstX;
  if (span <= 1e-6) return const [];

  final sampled = <(double, double)>[];
  if (len <= maxPoints) {
    final minStep = span * 0.012;
    sampled.add((firstX, math.max(0.0, points.first.$2)));
    for (var i = 1; i < len - 1; i++) {
      final x = points[i].$1.clamp(0.0, 1.0);
      final y = math.max(0.0, points[i].$2);
      if (x - sampled.last.$1 < minStep || x >= lastX - 1e-6) continue;
      sampled.add((x, y));
    }
    if (lastX > sampled.last.$1 + 1e-6) {
      sampled.add((lastX, math.max(0.0, points.last.$2)));
    } else {
      sampled[sampled.length - 1] = (lastX, math.max(0.0, points.last.$2));
    }
  } else {
    final bucketCount = math.max(2, maxPoints - 2);
    final sumX = List<double>.filled(bucketCount, 0.0);
    final sumY = List<double>.filled(bucketCount, 0.0);
    final counts = List<int>.filled(bucketCount, 0);
    for (var i = 1; i < len - 1; i++) {
      final x = points[i].$1.clamp(0.0, 1.0);
      final y = math.max(0.0, points[i].$2);
      final norm = ((x - firstX) / span).clamp(0.0, 0.999999);
      final bucket = (norm * bucketCount).floor();
      sumX[bucket] += x;
      sumY[bucket] += y;
      counts[bucket]++;
    }
    sampled.add((firstX, math.max(0.0, points.first.$2)));
    for (var i = 0; i < bucketCount; i++) {
      final count = counts[i];
      if (count == 0) continue;
      final bx = sumX[i] / count;
      if (bx <= sampled.last.$1 + 1e-6 || bx >= lastX - 1e-6) continue;
      sampled.add((bx, sumY[i] / count));
    }
    if (lastX > sampled.last.$1 + 1e-6) {
      sampled.add((lastX, math.max(0.0, points.last.$2)));
    } else {
      sampled[sampled.length - 1] = (lastX, math.max(0.0, points.last.$2));
    }
  }

  final n = sampled.length;
  if (n < 3) return sampled;
  final smoothed = List<(double, double)>.filled(n, (0.0, 0.0));
  smoothed[0] = sampled[0];
  smoothed[n - 1] = sampled[n - 1];
  for (var i = 1; i < n - 1; i++) {
    final y =
        sampled[i - 1].$2 * 0.2 + sampled[i].$2 * 0.6 + sampled[i + 1].$2 * 0.2;
    smoothed[i] = (sampled[i].$1, math.max(0.0, y));
  }
  return smoothed;
}

String speedTestErrorText(String error) {
  if (error.startsWith('HTTP ')) {
    return '测速服务器拒绝请求（$error），可换一个测速源重试';
  }
  if (error.contains('HTML')) {
    return '测速服务器返回了网页而不是测速数据，可换一个测速源重试';
  }
  if (error.contains('REJECT') || error.contains('PASS')) {
    return '当前规则命中拦截策略，请换一个出站节点后重试';
  }
  if (error.contains('speedtest server')) {
    return '没有可用的 Speedtest 服务器，可换一个测速源或手动搜服';
  }
  if (error.contains('apple')) {
    return '无法获取 Apple 测速地址，可换一个测速源重试';
  }
  return '测速失败：$error';
}

@immutable
class SpeedTestServerNode {
  final String host;
  final String name;
  final String cc;
  final String sponsor;
  final double latencyMs;

  const SpeedTestServerNode({
    required this.host,
    this.name = '',
    this.cc = '',
    this.sponsor = '',
    this.latencyMs = 0,
  });

  SpeedTestJson toJson() => {
    'host': host,
    if (name.isNotEmpty) 'name': name,
    if (cc.isNotEmpty) 'cc': cc,
    if (sponsor.isNotEmpty) 'sponsor': sponsor,
    'latencyMs': latencyMs,
  };

  factory SpeedTestServerNode.fromJson(SpeedTestJson json) =>
      SpeedTestServerNode(
        host: json['host'] as String? ?? '',
        name: json['name'] as String? ?? '',
        cc: json['cc'] as String? ?? '',
        sponsor: json['sponsor'] as String? ?? '',
        latencyMs: (json['latencyMs'] as num?)?.toDouble() ?? 0,
      );

  String get displayLabel {
    final s = sponsor.trim();
    final n = name.trim();
    final c = cc.trim();
    if (s.isNotEmpty && n.isNotEmpty) {
      return c.isNotEmpty ? '$s · $n ($c)' : '$s · $n';
    }
    if (s.isNotEmpty) return s;
    if (n.isNotEmpty) return n;
    return host;
  }
}

@immutable
class SpeedTestSettings {
  final SpeedTestProvider provider;
  final int durationSec;
  final int streams;
  final SpeedTestFuse fuse;
  final bool includeUpload;
  final SpeedTestServerNode? pinnedServer;

  const SpeedTestSettings({
    this.provider = SpeedTestProvider.cloudflare,
    this.durationSec = 10,
    this.streams = 4,
    this.fuse = SpeedTestFuse.mb500,
    this.includeUpload = true,
    this.pinnedServer,
  });

  SpeedTestSettings copyWith({
    SpeedTestProvider? provider,
    int? durationSec,
    int? streams,
    SpeedTestFuse? fuse,
    bool? includeUpload,
    SpeedTestServerNode? pinnedServer,
    bool clearPinnedServer = false,
  }) => SpeedTestSettings(
    provider: provider ?? this.provider,
    durationSec: durationSec ?? this.durationSec,
    streams: streams ?? this.streams,
    fuse: fuse ?? this.fuse,
    includeUpload: includeUpload ?? this.includeUpload,
    pinnedServer: clearPinnedServer
        ? null
        : (pinnedServer ?? this.pinnedServer),
  );

  SpeedTestJson toJson() => {
    'provider': provider.id,
    'durationSec': durationSec,
    'streams': streams,
    'fuse': fuse.name,
    'includeUpload': includeUpload,
    if (pinnedServer case final server?) 'pinnedServer': server.toJson(),
  };

  factory SpeedTestSettings.fromJson(SpeedTestJson json) {
    final rawDuration = (json['durationSec'] as num?)?.toInt() ?? 10;
    final duration = speedTestDurations.contains(rawDuration)
        ? rawDuration
        : 10;
    final rawStreams = (json['streams'] as num?)?.toInt() ?? 4;
    final streams = speedTestStreamOptions.contains(rawStreams)
        ? rawStreams
        : 4;
    final rawServer = json['pinnedServer'];
    return SpeedTestSettings(
      provider: SpeedTestProvider.parse(json['provider']),
      durationSec: duration,
      streams: streams,
      fuse: SpeedTestFuse.parse(json['fuse']),
      includeUpload: json['includeUpload'] as bool? ?? true,
      pinnedServer: rawServer is Map
          ? SpeedTestServerNode.fromJson(Map<String, Object?>.from(rawServer))
          : null,
    );
  }
}

@immutable
class SpeedTestRecord {
  final int time;
  final String proxy;
  final SpeedTestProvider provider;
  final String server;
  final List<String> chains;
  final String route;
  final double latencyMs;
  final double jitterMs;
  final double downloadMbps;
  final double uploadMbps;
  final double peakMbps;
  final int bytes;
  final int billedBytes;
  final String multiplierLabel;
  final int streams;
  final int durationSec;
  final String endReason;

  const SpeedTestRecord({
    required this.time,
    required this.proxy,
    required this.provider,
    this.server = '',
    this.chains = const [],
    this.route = '',
    this.latencyMs = 0,
    this.jitterMs = 0,
    required this.downloadMbps,
    this.uploadMbps = -1,
    this.peakMbps = 0,
    this.bytes = 0,
    this.billedBytes = 0,
    this.multiplierLabel = '',
    this.streams = 4,
    this.durationSec = 10,
    this.endReason = 'completed',
  });

  SpeedTestJson toJson() => {
    'time': time,
    'proxy': proxy,
    'provider': provider.id,
    'server': server,
    'chains': chains,
    'route': route,
    'latencyMs': latencyMs,
    'jitterMs': jitterMs,
    'downloadMbps': downloadMbps,
    'uploadMbps': uploadMbps,
    'peakMbps': peakMbps,
    'bytes': bytes,
    'billedBytes': billedBytes,
    'multiplierLabel': multiplierLabel,
    'streams': streams,
    'durationSec': durationSec,
    'endReason': endReason,
  };

  factory SpeedTestRecord.fromJson(SpeedTestJson json) => SpeedTestRecord(
    time: (json['time'] as num?)?.toInt() ?? 0,
    proxy: json['proxy'] as String? ?? '',
    provider: SpeedTestProvider.parse(json['provider']),
    server: json['server'] as String? ?? '',
    chains: [
      for (final item in json['chains'] as List? ?? const []) item.toString(),
    ],
    route: json['route'] as String? ?? '',
    latencyMs: (json['latencyMs'] as num?)?.toDouble() ?? 0,
    jitterMs: (json['jitterMs'] as num?)?.toDouble() ?? 0,
    downloadMbps: (json['downloadMbps'] as num?)?.toDouble() ?? 0,
    uploadMbps: (json['uploadMbps'] as num?)?.toDouble() ?? -1,
    peakMbps: (json['peakMbps'] as num?)?.toDouble() ?? 0,
    bytes: (json['bytes'] as num?)?.toInt() ?? 0,
    billedBytes: (json['billedBytes'] as num?)?.toInt() ?? 0,
    multiplierLabel: json['multiplierLabel'] as String? ?? '',
    streams: (json['streams'] as num?)?.toInt() ?? 4,
    durationSec: (json['durationSec'] as num?)?.toInt() ?? 10,
    endReason: json['endReason'] as String? ?? 'completed',
  );
}

@immutable
class SpeedTestData {
  final SpeedTestSettings settings;
  final List<SpeedTestRecord> records;

  const SpeedTestData({
    this.settings = const SpeedTestSettings(),
    this.records = const [],
  });

  SpeedTestJson toJson() => {
    'settings': settings.toJson(),
    'records': [for (final record in records) record.toJson()],
  };

  factory SpeedTestData.fromJson(SpeedTestJson json) {
    final rawSettings = json['settings'];
    final rawRecords = json['records'];
    return SpeedTestData(
      settings: rawSettings is Map
          ? SpeedTestSettings.fromJson(Map<String, Object?>.from(rawSettings))
          : const SpeedTestSettings(),
      records: [
        if (rawRecords is List)
          for (final item in rawRecords)
            if (item is Map)
              SpeedTestRecord.fromJson(Map<String, Object?>.from(item)),
      ],
    );
  }
}

List<SpeedTestRecord> pruneSpeedTestRecords(
  List<SpeedTestRecord> records, {
  DateTime? now,
}) {
  final cutoff = (now ?? DateTime.now())
      .subtract(const Duration(days: speedTestRetentionDays))
      .millisecondsSinceEpoch;
  final kept = [
    for (final record in records)
      if (record.time >= cutoff) record,
  ]..sort((a, b) => b.time.compareTo(a.time));
  if (kept.length > speedTestMaxRecords) {
    return kept.sublist(0, speedTestMaxRecords);
  }
  return kept;
}
