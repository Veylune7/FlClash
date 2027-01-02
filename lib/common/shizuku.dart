import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'constant.dart';
import 'system.dart';

enum ShizukuConnectionState {
  notInstalled,
  notRunning,
  unauthorized,
  ready,
}

enum KeepAliveItemId {
  deviceidle,
  runInBackground,
  runAnyInBackground,
  standbyBucket,
}

@immutable
class KeepAliveItemMeta {
  final String title;
  final String commandHint;
  final String expected;

  const KeepAliveItemMeta({
    required this.title,
    required this.commandHint,
    required this.expected,
  });
}

const Map<KeepAliveItemId, KeepAliveItemMeta> keepAliveItemMetas = {
  KeepAliveItemId.deviceidle: KeepAliveItemMeta(
    title: '电池优化白名单',
    commandHint: 'dumpsys deviceidle whitelist',
    expected: '已加入白名单',
  ),
  KeepAliveItemId.runInBackground: KeepAliveItemMeta(
    title: '允许后台运行',
    commandHint: 'appops RUN_IN_BACKGROUND',
    expected: 'allow',
  ),
  KeepAliveItemId.runAnyInBackground: KeepAliveItemMeta(
    title: '允许任意后台运行',
    commandHint: 'appops RUN_ANY_IN_BACKGROUND',
    expected: 'allow',
  ),
  KeepAliveItemId.standbyBucket: KeepAliveItemMeta(
    title: '活跃待机桶',
    commandHint: 'standby-bucket',
    expected: 'active (10)',
  ),
};

@immutable
class ShizukuEnvironment {
  final ShizukuConnectionState state;
  final bool installed;
  final bool binderAlive;
  final bool permissionGranted;
  final int shizukuUid;
  final int shizukuVersion;
  final String packageName;
  final bool isIgnoringBatteryOptimizations;
  final String manufacturer;
  final String brand;
  final String model;
  final int sdkInt;

  const ShizukuEnvironment({
    required this.state,
    required this.installed,
    required this.binderAlive,
    required this.permissionGranted,
    required this.shizukuUid,
    required this.shizukuVersion,
    required this.packageName,
    required this.isIgnoringBatteryOptimizations,
    required this.manufacturer,
    required this.brand,
    required this.model,
    required this.sdkInt,
  });

  static const empty = ShizukuEnvironment(
    state: ShizukuConnectionState.notInstalled,
    installed: false,
    binderAlive: false,
    permissionGranted: false,
    shizukuUid: -1,
    shizukuVersion: -1,
    packageName: '',
    isIgnoringBatteryOptimizations: false,
    manufacturer: '',
    brand: '',
    model: '',
    sdkInt: 0,
  );

  bool get isReady => state == ShizukuConnectionState.ready;

  bool get isVivoOrIqoo {
    final m = manufacturer.toLowerCase();
    final b = brand.toLowerCase();
    return m.contains('vivo') ||
        m.contains('iqoo') ||
        b.contains('vivo') ||
        b.contains('iqoo');
  }

  String get stateLabel => switch (state) {
    ShizukuConnectionState.notInstalled => '未安装',
    ShizukuConnectionState.notRunning => '未运行',
    ShizukuConnectionState.unauthorized => '未授权',
    ShizukuConnectionState.ready => '已就绪',
  };

  String get runningStatusLabel => switch (state) {
    ShizukuConnectionState.notInstalled => '未安装',
    ShizukuConnectionState.notRunning => '未运行',
    ShizukuConnectionState.unauthorized ||
    ShizukuConnectionState.ready => binderAlive ? '已运行' : '未运行',
  };

  String get permissionStatusLabel => permissionGranted ? '已授权' : '未授权';

  String get versionStatusLabel {
    if (shizukuVersion <= 0) {
      return '未知';
    }
    if (shizukuUid >= 0) {
      return 'v$shizukuVersion（UID $shizukuUid）';
    }
    return 'v$shizukuVersion';
  }

  String get stateDescription => switch (state) {
    ShizukuConnectionState.notInstalled =>
      '未检测到 Shizuku / Shizuku-Next；不影响 VPN 正常使用，下方系统设置引导仍可用',
    ShizukuConnectionState.notRunning =>
      '已安装但服务未运行，请先在 Shizuku / Shizuku-Next 中启动无线调试服务',
    ShizukuConnectionState.unauthorized =>
      'Shizuku 服务已运行但尚未授权（或授权已被撤销），点击下方按钮重新授权',
    ShizukuConnectionState.ready =>
      shizukuUid >= 0
          ? '已连接 Shizuku（UID $shizukuUid），可执行标准四项保活与逐项回读'
          : '已连接 Shizuku，可执行标准四项保活与逐项回读',
  };

  String get entrySubtitle => switch (state) {
    ShizukuConnectionState.notInstalled => '未安装 Shizuku · 含系统保活引导',
    ShizukuConnectionState.notRunning => 'Shizuku 未运行 · 点击查看引导',
    ShizukuConnectionState.unauthorized => 'Shizuku 未授权 · 点击授权并配置',
    ShizukuConnectionState.ready => 'Shizuku 已就绪 · 点击管理保活与回读',
  };

  static ShizukuConnectionState parseState(Object? raw) {
    return switch (raw) {
      'ready' => ShizukuConnectionState.ready,
      'unauthorized' => ShizukuConnectionState.unauthorized,
      'notRunning' => ShizukuConnectionState.notRunning,
      'notInstalled' => ShizukuConnectionState.notInstalled,
      _ => ShizukuConnectionState.notInstalled,
    };
  }

  factory ShizukuEnvironment.fromMap(Map<Object?, Object?> map) {
    return ShizukuEnvironment(
      state: parseState(map['state']),
      installed: map['installed'] == true,
      binderAlive: map['binderAlive'] == true,
      permissionGranted: map['permissionGranted'] == true,
      shizukuUid: _asInt(map['shizukuUid'], fallback: -1),
      shizukuVersion: _asInt(map['shizukuVersion'], fallback: -1),
      packageName: _asString(map['packageName']),
      isIgnoringBatteryOptimizations:
          map['isIgnoringBatteryOptimizations'] == true,
      manufacturer: _asString(map['manufacturer']),
      brand: _asString(map['brand']),
      model: _asString(map['model']),
      sdkInt: _asInt(map['sdkInt']),
    );
  }
}

@immutable
class KeepAliveItemResult {
  final KeepAliveItemId id;
  final bool applied;
  final bool verified;
  final bool unknown;
  final String rawValue;
  final String error;

  const KeepAliveItemResult({
    required this.id,
    required this.applied,
    required this.verified,
    required this.rawValue,
    required this.error,
    this.unknown = false,
  });

  KeepAliveItemMeta get meta => keepAliveItemMetas[id]!;

  static KeepAliveItemId? parseId(Object? raw) {
    return switch (raw) {
      'deviceidle' => KeepAliveItemId.deviceidle,
      'runInBackground' => KeepAliveItemId.runInBackground,
      'runAnyInBackground' => KeepAliveItemId.runAnyInBackground,
      'standbyBucket' => KeepAliveItemId.standbyBucket,
      _ => null,
    };
  }

  static KeepAliveItemResult? fromMap(Map<Object?, Object?> map) {
    final id = parseId(map['id']);
    if (id == null) return null;
    return KeepAliveItemResult(
      id: id,
      applied: map['applied'] == true,
      verified: map['verified'] == true,
      unknown: map['unknown'] == true,
      rawValue: _asString(map['rawValue']),
      error: _asString(map['error']),
    );
  }
}

@immutable
class KeepAliveReport {
  final bool ok;
  final String error;
  final int uid;
  final String packageName;
  final List<KeepAliveItemResult> items;
  final ShizukuEnvironment? environment;
  final DateTime? updatedAt;

  const KeepAliveReport({
    required this.ok,
    required this.error,
    required this.uid,
    required this.packageName,
    required this.items,
    this.environment,
    this.updatedAt,
  });

  int get totalCount => KeepAliveItemId.values.length;

  int get verifiedCount => items.where((item) => item.verified).length;

  int get unknownCount =>
      items.where((item) => item.unknown && !item.verified).length;

  bool get allVerified =>
      ok && items.length == totalCount && verifiedCount == totalCount;

  KeepAliveItemResult? itemOf(KeepAliveItemId id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  String get summaryLabel {
    if (!ok) {
      return error.isNotEmpty ? error : '执行失败';
    }
    if (allVerified) {
      return '全部生效（$verifiedCount/$totalCount）';
    }
    if (unknownCount > 0) {
      return '部分生效（$verifiedCount/$totalCount，含 $unknownCount 项未知）';
    }
    return '部分生效（$verifiedCount/$totalCount）';
  }

  factory KeepAliveReport.fromMap(
    Map<Object?, Object?> map, {
    DateTime? updatedAt,
  }) {
    final rawItems = map['items'];
    final parsedItems = <KeepAliveItemResult>[];
    if (rawItems is List<Object?>) {
      for (final entry in rawItems) {
        if (entry is Map<Object?, Object?>) {
          final parsed = KeepAliveItemResult.fromMap(entry);
          if (parsed != null) parsedItems.add(parsed);
        }
      }
    }
    final rawEnv = map['environment'];
    final env = rawEnv is Map<Object?, Object?>
        ? ShizukuEnvironment.fromMap(rawEnv)
        : null;
    return KeepAliveReport(
      ok: map['ok'] == true,
      error: _asString(map['error']),
      uid: _asInt(map['uid'], fallback: -1),
      packageName: _asString(map['packageName']),
      items: List<KeepAliveItemResult>.unmodifiable(parsedItems),
      environment: env,
      updatedAt: updatedAt,
    );
  }
}

String keepAliveServiceStatusLabel(
  ShizukuEnvironment env,
  KeepAliveReport? report,
) {
  if (!env.installed) {
    return '未运行（未安装 Shizuku）';
  }
  if (!env.binderAlive) {
    return '未运行（Shizuku 未启动）';
  }
  if (!env.permissionGranted) {
    return '未授权（授权后按需拉起）';
  }
  if (report == null) {
    return '就绪（按需拉起，用完即退出）';
  }
  if (!report.ok) {
    return report.error.isNotEmpty ? '异常：${report.error}' : '调用异常';
  }
  final uidPart = report.uid >= 0 ? 'UID ${report.uid} · ' : '';
  if (report.allVerified) {
    return '已验证（$uidPart${report.verifiedCount}/${report.totalCount} 项生效）';
  }
  return '已连接（$uidPart${report.verifiedCount}/${report.totalCount} 项生效）';
}

@immutable
class ShizukuPermissionResult {
  final bool granted;
  final String error;
  final ShizukuEnvironment? environment;

  const ShizukuPermissionResult({
    required this.granted,
    required this.error,
    this.environment,
  });

  factory ShizukuPermissionResult.fromMap(Map<Object?, Object?> map) {
    final rawEnv = map['environment'];
    return ShizukuPermissionResult(
      granted: map['granted'] == true,
      error: _asString(map['error']),
      environment: rawEnv is Map<Object?, Object?>
          ? ShizukuEnvironment.fromMap(rawEnv)
          : null,
    );
  }
}

@immutable
class SettingsJumpResult {
  final bool opened;
  final bool fallback;
  final String message;

  const SettingsJumpResult({
    required this.opened,
    required this.fallback,
    required this.message,
  });

  factory SettingsJumpResult.fromMap(Map<Object?, Object?> map) {
    return SettingsJumpResult(
      opened: map['opened'] == true,
      fallback: map['fallback'] == true,
      message: _asString(map['message']),
    );
  }
}

int _asInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw) ?? fallback;
  return fallback;
}

String _asString(Object? raw) => raw is String ? raw : '';

typedef ShizukuStatusCallback = void Function(ShizukuEnvironment environment);

class ShizukuBridge {
  static final ShizukuBridge instance = ShizukuBridge._();

  final MethodChannel _channel = const MethodChannel('$packageName/shizuku');
  final ObserverList<ShizukuStatusCallback> _listeners =
      ObserverList<ShizukuStatusCallback>();

  ShizukuBridge._() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method != 'statusChanged') return;
    final args = call.arguments;
    if (args is! Map<Object?, Object?>) return;
    final env = ShizukuEnvironment.fromMap(args);
    for (final listener in List<ShizukuStatusCallback>.of(_listeners)) {
      listener(env);
    }
  }

  void addStatusListener(ShizukuStatusCallback listener) {
    _listeners.add(listener);
  }

  void removeStatusListener(ShizukuStatusCallback listener) {
    _listeners.remove(listener);
  }

  Future<ShizukuEnvironment> getEnvironment() async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>(
      'getEnvironment',
    );
    if (raw == null) return ShizukuEnvironment.empty;
    return ShizukuEnvironment.fromMap(raw);
  }

  Future<ShizukuPermissionResult> requestPermission() async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>(
      'requestPermission',
    );
    if (raw == null) {
      return const ShizukuPermissionResult(
        granted: false,
        error: '请求 Shizuku 授权无响应',
      );
    }
    return ShizukuPermissionResult.fromMap(raw);
  }

  Future<KeepAliveReport> queryKeepAliveStatus() async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>(
      'queryKeepAliveStatus',
    );
    if (raw == null) {
      return const KeepAliveReport(
        ok: false,
        error: '回读保活状态无响应',
        uid: -1,
        packageName: '',
        items: [],
      );
    }
    return KeepAliveReport.fromMap(raw, updatedAt: DateTime.now());
  }

  Future<KeepAliveReport> applyKeepAlive() async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>(
      'applyKeepAlive',
    );
    if (raw == null) {
      return const KeepAliveReport(
        ok: false,
        error: '执行保活命令无响应',
        uid: -1,
        packageName: '',
        items: [],
      );
    }
    return KeepAliveReport.fromMap(raw, updatedAt: DateTime.now());
  }

  Future<SettingsJumpResult> openVpnSettings() =>
      _invokeJump('openVpnSettings');

  Future<SettingsJumpResult> openOriginOsPowerSettings() =>
      _invokeJump('openOriginOsPowerSettings');

  Future<SettingsJumpResult> openOriginOsAutoStartSettings() =>
      _invokeJump('openOriginOsAutoStartSettings');

  Future<SettingsJumpResult> openBatteryOptimizationDialog() =>
      _invokeJump('openBatteryOptimizationDialog');

  Future<SettingsJumpResult> openAppDetails() => _invokeJump('openAppDetails');

  Future<SettingsJumpResult> _invokeJump(String method) async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>(method);
    if (raw == null) {
      return const SettingsJumpResult(
        opened: false,
        fallback: true,
        message: '跳转系统设置失败，请手动前往系统设置配置',
      );
    }
    return SettingsJumpResult.fromMap(raw);
  }
}

final ShizukuBridge? shizuku = system.isAndroid ? ShizukuBridge.instance : null;
