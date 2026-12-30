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

enum _RunState { idle, running, completed, cancelled, failed }

class SpeedTestEntryItem extends ConsumerWidget {
  const SpeedTestEntryItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supported = ref
        .read(coreHandlerProvider)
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

class _SpeedTestPageState extends ConsumerState<SpeedTestPage>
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

  ProxyMultiplier? get _multiplier =>
      _proxy.isEmpty || _proxy == 'DIRECT' ? null : parseProxyMultiplier(_proxy);

  bool get _isHighMultiplier => _multiplier?.tier == ProxyMultiplierTier.high;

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

  void _handleRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse) {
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
    return exists ? _proxy : _proxy;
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
      _error = null;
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
      _RunState.cancelled =>
        _sample?.endReason == 'preempted' ? '已中断' : '已取消',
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
      final status = sample.httpStatus > 0 ? ' (HTTP ${sample.httpStatus})' : '';
      return '${_settings.provider.label} · ${sample.server}$status';
    }
    if (_settings.provider == SpeedTestProvider.speedtest &&
        _settings.pinnedServer != null) {
      return 'Speedtest · ${_settings.pinnedServer!.displayLabel}';
    }
    return '${_settings.provider.label} · ${_settings.provider.description}';
  }

  Widget _buildOutboundCard(BuildContext context, bool running) {
    final colorScheme = context.colorScheme;
    final mult = _multiplier;
    return Card(
      radius: AppCorner.lg,
      onPressed: running ? null : () => unawaited(_pickOutbound()),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              GlyphIcon(
                AppGlyphs.proxies,
                size: 16,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: EmojiText(
                        _outboundNodeLabel(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .copyWith(color: colorScheme.onSurface),
                      ),
                    ),
                    if (mult != null && mult.shouldDisplay)
                      ProxyMultiplierBadge(multiplier: mult),
                  ],
                ),
              ),
              GlyphIcon(
                AppGlyphs.picker,
                size: 16,
                color: running
                    ? colorScheme.outlineVariant
                    : colorScheme.onSurfaceVariant,
              ),
            ],
          ),
          _InfoLine(
            glyph: AppGlyphs.rules,
            label: '路由',
            value: _routeLabel(),
          ),
          _InfoLine(
            glyph: AppGlyphs.dns,
            label: '服务器',
            value: _serverLabel(),
          ),
        ],
      ),
    );
  }

  Widget _buildFuseBanner(BuildContext context, bool running) {
    final mult = _multiplier;
    final colorScheme = context.colorScheme;
    final capBilled = mult != null
        ? billedTrafficBytes(_activeFuse.bytes, mult.value)
        : _activeFuse.bytes;
    final actualBytes = _sample?.bytes ?? 0;
    final actualBilled = mult != null
        ? billedTrafficBytes(actualBytes, mult.value)
        : actualBytes;

    final subtitle = mult != null && mult.shouldDisplay
        ? (actualBytes > 0
              ? '实耗 ${formatTransferBytes(actualBytes)} · 折算约 ${formatTransferBytes(actualBilled)}（${mult.label}，保险丝上限约 ${formatTransferBytes(capBilled)}）'
              : '${_activeFuse.label} × ${mult.label} 最多约 ${formatTransferBytes(capBilled)}'
                    '${_isHighMultiplier && _activeFuse == SpeedTestFuse.mb500 ? '（高倍率已自动降至最低档，点此可调高）' : '（点此切换保险丝）'}')
        : (actualBytes > 0
              ? '已用 ${formatTransferBytes(actualBytes)} / ${_activeFuse.label} · 点此切换保险丝'
              : '单次总上限 ${_activeFuse.label}（下载 + 上传合计）· 点此切换');

    return Card(
      radius: AppCorner.lg,
      onPressed: running ? null : _cycleFuse,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        spacing: 10,
        children: [
          GlyphIcon(
            _isHighMultiplier ? AppGlyphs.warning : AppGlyphs.dataUsage,
            size: 18,
            color: _isHighMultiplier
                ? colorScheme.error
                : colorScheme.primary,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  mult != null && mult.shouldDisplay
                      ? '字节保险丝 ${_activeFuse.label} · ${mult.label} 折算提醒'
                      : '字节保险丝 ${_activeFuse.label}',
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: colorScheme.onSurface),
                ),
                Text(
                  subtitle,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(
            _activeFuse.label,
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: colorScheme.primary)
                .toTabular,
          ),
        ],
      ),
    );
  }

  Widget _buildHeroCard(BuildContext context, bool running) {
    final sample = _sample;
    final phase = sample?.phase ?? '';
    final showVal =
        phase == 'downloading' ||
        phase == 'uploading' ||
        _runState == _RunState.completed;
    final again =
        _runState == _RunState.completed ||
        _runState == _RunState.cancelled ||
        _runState == _RunState.failed;

    return Card(
      inert: true,
      radius: AppCorner.lg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Center(
            child: SegmentedControl<SpeedTestProvider>(
              segments: [
                for (final p in SpeedTestProvider.values) (p, p.label),
              ],
              value: _settings.provider,
              onChanged: _selectProvider,
            ),
          ),
          Center(
            child: SpeedTestGauge(
              size: 236,
              phase: phase,
              valueMbps: _gaugeMbps(),
              statusLabel: _gaugeStatusLabel(),
              spinner: _spinner,
              showValue: showVal,
              streams: _settings.streams,
              onCycleStreams: running ? null : _cycleStreams,
            ),
          ),
          SpeedTestPhaseSteps(
            phase: phase,
            includeUpload: _settings.includeUpload,
          ),
          Center(
            child: SizedBox(
              width: 210,
              child: running
                  ? OutlinedButton.icon(
                      onPressed: _stop,
                      icon: const GlyphIcon(AppGlyphs.close),
                      label: const Text('停止测速'),
                    )
                  : FilledButton.icon(
                      onPressed: () => unawaited(_requestStart()),
                      icon: GlyphIcon(AppGlyphs.playPause(0)),
                      label: Text(again ? '重新测速' : '开始测速'),
                    ),
            ),
          ),
          SpeedTestMetricTiles(
            sample: sample,
            running: running,
            includeUpload: _settings.includeUpload,
          ),
          if (_error case final error?)
            Text(
              error,
              textAlign: TextAlign.center,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.error),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final running = _runState == _RunState.running;
    final hasChart = _downloadPoints.isNotEmpty || _uploadPoints.isNotEmpty;
    final chart = hasChart
        ? SpeedTestThroughputChart(
            download: _downloadPoints,
            upload: _uploadPoints,
            phase: _sample?.phase ?? '',
            includeUpload: _settings.includeUpload,
          )
        : null;
    final footer = ListFooter(
      text:
          '测速服务由 Cloudflare、Apple、Speedtest by Ookla 公开提供。'
          '单方向 ${_settings.durationSec}s · ${_settings.streams} 连接 Keep-Alive · 去前 25% 爬坡稳态均速。',
      last: true,
    );

    return Scaffold(
      title: '网络测速',
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.clock,
          tooltip: '测速历史',
          onPressed: () => unawaited(_openHistory()),
        ),
        IconButtonData(
          glyph: AppGlyphs.settings,
          tooltip: '测速设置',
          onPressed: running ? null : () => unawaited(_openSettings()),
        ),
      ],
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 840;
          final hero = _buildHeroCard(context, running);
          final outbound = _buildOutboundCard(context, running);
          final fuse = _buildFuseBanner(context, running);
          if (wide) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 16,
                    children: [
                      Expanded(flex: 11, child: hero),
                      Expanded(
                        flex: 9,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [
                            outbound,
                            fuse,
                            ?chart,
                            footer,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return SectionsView(
            children: [
              outbound,
              const SizedBox(height: 10),
              fuse,
              const SizedBox(height: 10),
              hero,
              if (chart case final c?) ...[
                const SizedBox(height: 10),
                c,
              ],
              footer,
            ],
          );
        },
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final Glyph glyph;
  final String label;
  final String value;

  const _InfoLine({
    required this.glyph,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: GlyphIcon(
            glyph,
            size: 14,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          label,
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        Expanded(
          child: DefaultTextStyle.merge(
            textAlign: TextAlign.end,
            child: EmojiText(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurface),
            ),
          ),
        ),
      ],
    );
  }
}
