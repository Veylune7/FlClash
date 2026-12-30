import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/speed_test_store.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/speed_test.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/multiplier_badge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'speed_test_gauge.dart';
import 'speed_test_sheets.dart';

part 'speed_test_page_cards.dart';

enum _RunState { idle, running, completed, cancelled, failed }

class SpeedTestEntryItem extends ConsumerWidget {
  const SpeedTestEntryItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supported = ref
        .watch(coreHandlerProvider)
        .api
        .supportsMethod('probe.speedTest');
    if (!supported) {
      return const SizedBox.shrink();
    }
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.speed),
      title: const Text('网络测速'),
      widget: const SpeedTestPage(),
    );
  }
}

class SpeedTestPage extends ConsumerStatefulWidget {
  final String initialProxy;

  const SpeedTestPage({super.key, this.initialProxy = ''});

  @override
  ConsumerState<SpeedTestPage> createState() => _SpeedTestPageState();
}

abstract class _SpeedTestPageHost extends ConsumerState<SpeedTestPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinner = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late String _proxy = widget.initialProxy;
  SpeedTestSettings _settings = const SpeedTestSettings();
  SpeedTestFuse _activeFuse = SpeedTestFuse.mb500;
  bool _fuseManuallyOverridden = false;
  List<SpeedTestRecord> _records = const [];
  _RunState _runState = _RunState.idle;
  SpeedTestEvent? _sample;
  double _peakMbps = 0;
  String? _error;
  List<(double, double)> _downloadPoints = const [];
  List<(double, double)> _uploadPoints = const [];
  int _generation = 0;
  StreamSubscription<SpeedTestEvent>? _subscription;
  ModalRoute<Object?>? _route;
  Animation<double>? _routeAnimation;
  bool _haltedOnPop = false;

  ProxyMultiplier? get _multiplier => _proxy.isEmpty || _proxy == 'DIRECT'
      ? null
      : parseProxyMultiplier(_proxy);

  bool get _isHighMultiplier => _multiplier?.tier == ProxyMultiplierTier.high;

  void _handleRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse &&
        !(_route?.navigator?.userGestureInProgress ?? false)) {
      _haltForPop();
    } else if (status == AnimationStatus.dismissed) {
      _haltForPop();
    } else if (status == AnimationStatus.completed && _haltedOnPop) {
      _haltedOnPop = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _haltForPop() {
    if (_subscription == null &&
        !_spinner.isAnimating &&
        _runState != _RunState.running) {
      return;
    }
    _generation++;
    _cancelActiveSubscription();
    if (_spinner.isAnimating) {
      _spinner.stop();
    }
    if (_runState == _RunState.running) {
      _runState = _RunState.cancelled;
      _haltedOnPop = true;
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_handleRouteStatus);
    unawaited(_subscription?.cancel());
    _subscription = null;
    _spinner.dispose();
    super.dispose();
  }

  void _cancelActiveSubscription() {
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  Future<void> _loadStore() async {
    final data = await speedTestStore.load();
    if (!mounted) return;
    setState(() {
      _settings = data.settings;
      _records = data.records;
      if (!_fuseManuallyOverridden) {
        _activeFuse = _isHighMultiplier
            ? SpeedTestFuse.mb500
            : data.settings.fuse;
      }
    });
  }

  void _syncSpinner() {
    final phase = _sample?.phase ?? '';
    final shouldSpin =
        _runState == _RunState.running &&
        phase != 'downloading' &&
        phase != 'uploading';
    if (shouldSpin && !_spinner.isAnimating) {
      _spinner.repeat(reverse: true);
    } else if (!shouldSpin && _spinner.isAnimating) {
      _spinner.stop();
    }
  }

  String _effectiveProxy(List<Group> groups) {
    if (_proxy.isEmpty || _proxy == 'DIRECT') return _proxy;
    final exists = groups.any(
      (g) => g.name == _proxy || g.all.any((p) => p.name == _proxy),
    );
    return exists ? _proxy : '';
  }

  Future<void> _pickOutbound() async {
    if (_runState == _RunState.running) return;
    final groups = ref.read(groupsProvider);
    final picked = await showSpeedTestOutboundPicker(
      context,
      selected: _effectiveProxy(groups),
      groups: groups,
    );
    if (!mounted || picked == null || picked == _proxy) return;
    setState(() {
      _proxy = picked;
      _fuseManuallyOverridden = false;
      _activeFuse = _isHighMultiplier ? SpeedTestFuse.mb500 : _settings.fuse;
      _sample = null;
      _error = null;
      _runState = _RunState.idle;
      _downloadPoints = const [];
      _uploadPoints = const [];
    });
  }

  Future<void> _openSettings() async {
    if (_runState == _RunState.running) return;
    final core = ref.read(coreHandlerProvider);
    final updated = await showSpeedTestSettingsSheet(
      context,
      settings: _settings.copyWith(fuse: _activeFuse),
      proxy: _proxy,
      api: core.api,
    );
    if (!mounted || updated == null) return;
    setState(() {
      _settings = updated;
      _activeFuse = updated.fuse;
      _fuseManuallyOverridden = true;
    });
    final data = await speedTestStore.saveSettings(updated);
    if (mounted) {
      setState(() => _records = data.records);
    }
  }

  Future<void> _openHistory() async {
    await showSpeedTestHistorySheet(
      context,
      records: _records,
      onClear: _clearHistory,
    );
  }

  Future<bool> _clearHistory() async {
    final confirmed = await dialogs.showMessage(
      context: context,
      title: '清空测速历史',
      message: const TextSpan(text: '确定要清空全部本地测速历史记录吗？'),
      confirmText: '清空',
      destructive: true,
    );
    if (confirmed != true) return false;
    final data = await speedTestStore.clearRecords();
    if (mounted) {
      setState(() => _records = data.records);
    }
    return true;
  }

  void _selectProvider(SpeedTestProvider provider) {
    if (_runState == _RunState.running || provider == _settings.provider) {
      return;
    }
    final next = _settings.copyWith(provider: provider);
    setState(() {
      _settings = next;
      _sample = null;
      _error = null;
      _runState = _RunState.idle;
    });
    unawaited(speedTestStore.saveSettings(next));
  }

  void _cycleStreams() {
    if (_runState == _RunState.running) return;
    final idx = speedTestStreamOptions.indexOf(_settings.streams);
    final nextStreams =
        speedTestStreamOptions[(idx + 1) % speedTestStreamOptions.length];
    final next = _settings.copyWith(streams: nextStreams);
    setState(() => _settings = next);
    unawaited(speedTestStore.saveSettings(next));
  }

  void _cycleFuse() {
    if (_runState == _RunState.running) return;
    final idx = SpeedTestFuse.values.indexOf(_activeFuse);
    final nextFuse =
        SpeedTestFuse.values[(idx + 1) % SpeedTestFuse.values.length];
    setState(() {
      _activeFuse = nextFuse;
      _fuseManuallyOverridden = true;
    });
  }

  Future<void> _requestStart() async {
    if (_runState == _RunState.running) return;
    if (_isHighMultiplier) {
      final mult = _multiplier!;
      final billedCap = billedTrafficBytes(_activeFuse.bytes, mult.value);
      final confirmed = await dialogs.showMessage(
        context: context,
        title: '高倍率节点测速确认',
        message: TextSpan(
          text:
              '当前节点倍率为 ${mult.label}，单方向 ${_settings.durationSec} 秒、'
              '${_settings.streams} 连接、流量保险丝 ${_activeFuse.label}。\n'
              '按倍率折算，本次最多消耗约 ${formatTransferBytes(billedCap)} 套餐流量。确定开始测速？',
        ),
        confirmText: '继续测速',
        destructive: true,
      );
      if (!mounted || confirmed != true) return;
    }
    _start();
  }

  void _stop() {
    if (_runState != _RunState.running) return;
    _generation++;
    _cancelActiveSubscription();
    setState(() {
      _runState = _RunState.cancelled;
    });
    _syncSpinner();
  }

  void _start() {
    final generation = ++_generation;
    _haltedOnPop = false;
    _cancelActiveSubscription();
    setState(() {
      _runState = _RunState.running;
      _sample = null;
      _peakMbps = 0;
      _error = null;
      _downloadPoints = const [];
      _uploadPoints = const [];
    });
    _syncSpinner();

    final core = ref.read(coreHandlerProvider);
    final pinned = _settings.provider == SpeedTestProvider.speedtest
        ? _settings.pinnedServer
        : null;
    final stream = core.api.speedTest(
      _proxy,
      provider: _settings.provider.id,
      serverHost: pinned?.host,
      serverName: pinned?.displayLabel,
      maxBytes: _activeFuse.bytes,
      durationMs: _settings.durationSec * 1000,
      connectTimeoutMs: speedTestConnectTimeoutMs,
      stallTimeoutMs: speedTestStallTimeoutMs,
      streams: _settings.streams,
      includeUpload: _settings.includeUpload,
    );
    _subscription = stream.listen(
      (event) {
        if (!mounted || generation != _generation) return;
        final peak = math.max(
          _peakMbps,
          math.max(
            event.peakMbps,
            math.max(event.instantMbps, event.averageMbps),
          ),
        );
        var dlPoints = _downloadPoints;
        var ulPoints = _uploadPoints;
        if (event.phase == 'downloading' && event.instantMbps > 0) {
          final pt = (event.progress.clamp(0.0, 1.0), event.instantMbps);
          if (dlPoints.isEmpty || dlPoints.last != pt) {
            dlPoints = [...dlPoints, pt];
          }
        } else if (event.phase == 'uploading' && event.instantMbps > 0) {
          final pt = (event.progress.clamp(0.0, 1.0), event.instantMbps);
          if (ulPoints.isEmpty || ulPoints.last != pt) {
            ulPoints = [...ulPoints, pt];
          }
        }
        if (event.done) {
          _cancelActiveSubscription();
        }
        setState(() {
          _sample = event;
          _peakMbps = peak;
          _downloadPoints = dlPoints;
          _uploadPoints = ulPoints;
          if (event.done) {
            _applyTerminalEvent(event);
          }
        });
        _syncSpinner();
        if (event.done && _runState == _RunState.completed) {
          unawaited(_saveRecord(event, peak));
        }
      },
      onError: (Object error) {
        if (!mounted || generation != _generation) return;
        _cancelActiveSubscription();
        setState(() {
          _error = userFacingErrorMessage(error, currentAppLocalizations);
          _runState = _RunState.failed;
        });
        _syncSpinner();
      },
      onDone: () {
        if (!mounted || generation != _generation) return;
        _subscription = null;
        if (_runState == _RunState.running) {
          setState(() {
            _runState = _RunState.failed;
            _error ??= '测速连接已中断';
          });
          _syncSpinner();
        }
      },
      cancelOnError: true,
    );
  }

  void _applyTerminalEvent(SpeedTestEvent event) {
    final reason = event.endReason;
    if (reason == 'cancelled' || reason == 'preempted') {
      _runState = _RunState.cancelled;
      if (reason == 'preempted') {
        _error = '已被新的测速任务替代';
      }
      return;
    }
    if (reason == 'networkChanged') {
      _runState = _RunState.failed;
      _error = '网络已切换，测速已中断';
      return;
    }
    if (reason == 'stalled') {
      _runState = _RunState.failed;
      _error = '下载或上传停滞超过 5 秒';
      return;
    }
    if (reason == 'timeout') {
      _runState = _RunState.failed;
      _error = '连接测速服务器超时，可切换测速源重试';
      return;
    }
    if (reason == 'completed' ||
        reason == 'durationLimit' ||
        reason == 'byteLimit') {
      _runState = _RunState.completed;
      if (event.error case final err? when err.isNotEmpty) {
        _error = '上传测速失败：${speedTestErrorText(err)}';
      } else if (_settings.includeUpload &&
          reason == 'byteLimit' &&
          event.uploadMbps < 0) {
        _error = '下行已触发流量熔断，本次跳过上传测速';
      } else {
        _error = null;
      }
      return;
    }
    if (event.error case final err? when err.isNotEmpty) {
      _runState = _RunState.failed;
      _error = speedTestErrorText(err);
      return;
    }
    _runState = _RunState.completed;
  }

  Future<void> _saveRecord(SpeedTestEvent event, double peak) async {
    final mult = _multiplier;
    final billed = mult != null
        ? billedTrafficBytes(event.bytes, mult.value)
        : event.bytes;
    final record = SpeedTestRecord(
      time: DateTime.now().millisecondsSinceEpoch,
      proxy: _proxy,
      provider: _settings.provider,
      server: event.server,
      chains: event.chains,
      route: event.route,
      latencyMs: event.latencyMs,
      jitterMs: event.jitterMs,
      downloadMbps: event.downloadMbps,
      uploadMbps: event.uploadMbps,
      peakMbps: peak,
      bytes: event.bytes,
      billedBytes: billed,
      multiplierLabel: mult != null && mult.shouldDisplay ? mult.label : '',
      streams: _settings.streams,
      durationSec: _settings.durationSec,
      endReason: event.endReason ?? 'completed',
    );
    final data = await speedTestStore.addRecord(record);
    if (mounted) {
      setState(() => _records = data.records);
    }
  }

  String _gaugeStatusLabel() {
    final phase = _sample?.phase ?? '';
    return switch (_runState) {
      _RunState.idle => '就绪',
      _RunState.running => switch (phase) {
        'latency' => '测量延迟与抖动…',
        'downloading' => '下载测速中',
        'uploading' => '上传测速中',
        _ =>
          _settings.provider == SpeedTestProvider.speedtest &&
                  _settings.pinnedServer == null
              ? '正在自动选服…'
              : '正在连接…',
      },
      _RunState.completed =>
        _sample?.endReason == 'byteLimit'
            ? '已触发 ${_activeFuse.label} 保险丝'
            : '测速完成',
      _RunState.cancelled => _sample?.endReason == 'preempted' ? '已中断' : '已取消',
      _RunState.failed => switch (_sample?.endReason) {
        'networkChanged' => '网络切换已中断',
        'stalled' => '连接停滞',
        'timeout' => '连接超时',
        _ => '测速失败',
      },
    };
  }

  double _gaugeMbps() {
    final sample = _sample;
    if (sample == null) return 0;
    return switch (sample.phase) {
      'downloading' || 'uploading' => sample.instantMbps,
      'completed' => sample.downloadMbps,
      _ => 0,
    };
  }

  String _outboundNodeLabel() {
    final chains = _sample?.chains ?? const <String>[];
    if (chains.isNotEmpty) {
      return chains.first == 'DIRECT' ? '直连（DIRECT）' : chains.first;
    }
    if (_proxy.isEmpty) return '按规则分流';
    if (_proxy == 'DIRECT') return '直连（DIRECT）';
    return proxyTitleOf(_proxy).title;
  }

  String _routeLabel() {
    final sample = _sample;
    final chains = sample?.chains ?? const <String>[];
    if (_proxy.isNotEmpty) {
      if (_proxy == 'DIRECT') return '手动指定 › 直连';
      if (chains.length > 1) return '手动指定 › ${chains.reversed.join(' → ')}';
      return '手动指定 › $_proxy';
    }
    if (sample != null && sample.route.isNotEmpty) {
      return chains.length > 1
          ? '${sample.route} › ${chains.reversed.join(' → ')}'
          : sample.route;
    }
    return '按当前配置规则分流';
  }

  String _serverLabel() {
    final sample = _sample;
    if (sample != null && sample.server.isNotEmpty) {
      final status = sample.httpStatus > 0
          ? ' (HTTP ${sample.httpStatus})'
          : '';
      return '${_settings.provider.label} · ${sample.server}$status';
    }
    if (_settings.provider == SpeedTestProvider.speedtest &&
        _settings.pinnedServer != null) {
      return 'Speedtest · ${_settings.pinnedServer!.displayLabel}';
    }
    return '${_settings.provider.label} · ${_settings.provider.description}';
  }
}

class _SpeedTestPageState extends _SpeedTestPageHost with _SpeedTestPageCards {
  @override
  void initState() {
    super.initState();
    _activeFuse = defaultSpeedTestFuseFor(isHighMultiplier: _isHighMultiplier);
    unawaited(_loadStore());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _route)) {
      return;
    }
    _routeAnimation?.removeStatusListener(_handleRouteStatus);
    _route = route;
    _routeAnimation = route?.animation?..addStatusListener(_handleRouteStatus);
  }
}
