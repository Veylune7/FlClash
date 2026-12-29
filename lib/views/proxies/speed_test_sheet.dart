import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inspect_sheet.dart';
import 'multiplier_badge.dart';

const speedTestConnectTimeoutMs = 8000;
const speedTestStallTimeoutMs = 5000;

enum SpeedTestProvider {
  cloudflare('cloudflare', 'Cloudflare', 'speed.cloudflare.com'),
  apple('apple', 'Apple', 'mensura.cdn-apple.com，自动获取下载地址'),
  speedtest('speedtest', 'Speedtest', 'Ookla，按节点出口自动选择低延迟服务器');

  const SpeedTestProvider(this.id, this.label, this.description);

  final String id;
  final String label;
  final String description;
}

enum SpeedTestDuration {
  s5(5000, '5 秒'),
  s8(8000, '8 秒'),
  s15(15000, '15 秒');

  const SpeedTestDuration(this.ms, this.label);

  final int ms;
  final String label;
}

enum SpeedTestStreams {
  single(1, '1 连接'),
  multi(4, '4 连接');

  const SpeedTestStreams(this.count, this.label);

  final int count;
  final String label;
}

enum SpeedTestFuse {
  mb50(50 * 1024 * 1024, '50 MB'),
  mb200(200 * 1024 * 1024, '200 MB');

  const SpeedTestFuse(this.bytes, this.label);

  final int bytes;
  final String label;
}

SpeedTestFuse defaultSpeedTestFuseFor(ProxyMultiplier? multiplier) {
  if (multiplier?.tier == ProxyMultiplierTier.high) {
    return SpeedTestFuse.mb50;
  }
  return SpeedTestFuse.mb200;
}

int billedTrafficBytes(int bytes, ProxyMultiplier? multiplier) {
  if (bytes <= 0) return 0;
  final factor = multiplier?.value ?? 1.0;
  if (!factor.isFinite || factor <= 0) return 0;
  return (bytes * factor).round();
}

String formatSpeedMbps(double mbps) {
  final safe = mbps.isFinite && mbps > 0 ? mbps : 0.0;
  return '${safe.toStringAsFixed(safe >= 100 ? 0 : 1)} Mbps';
}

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

double? speedTestProgressOf(
  SpeedTestEvent? sample, {
  required SpeedTestDuration duration,
  required SpeedTestFuse fuse,
}) {
  if (sample == null || sample.phase == 'connecting') {
    return null;
  }
  final timeRatio = sample.elapsedMs / duration.ms;
  final target = sample.totalBytes > 0 ? sample.totalBytes : fuse.bytes;
  final byteRatio = target > 0 ? sample.bytes / target : 0.0;
  final ratio = math.max(timeRatio, byteRatio);
  if (ratio <= 0) {
    return null;
  }
  return ratio.clamp(0.0, 1.0);
}

/// The source and the server a sample came from, or the chosen source alone.
String speedTestSourceText(SpeedTestProvider provider, SpeedTestEvent? sample) {
  final host = Uri.tryParse(sample?.url ?? '')?.host ?? '';
  final server = (sample?.server.isNotEmpty ?? false) ? sample!.server : host;
  if (server.isEmpty) {
    return '${provider.label} · ${provider.description}';
  }
  final status = sample?.httpStatus ?? 0;
  final suffix = status > 0 ? '（HTTP $status）' : '';
  return '${provider.label} · $server$suffix';
}

String speedTestErrorText(String error) {
  if (error.startsWith('HTTP ')) {
    return '测速服务器拒绝请求（$error），可换一个测速源重试';
  }
  if (error.contains('HTML')) {
    return '测速服务器返回了网页而不是测速数据，可换一个测速源重试';
  }
  if (error.contains('built-in policy')) {
    return '实际出口为直连或内置策略，无法测速';
  }
  if (error.contains('speedtest server')) {
    return '没有可用的 Speedtest 服务器，可换一个测速源重试';
  }
  if (error.contains('apple')) {
    return '无法获取 Apple 测速地址，可换一个测速源重试';
  }
  return '测速失败：$error';
}

enum _SpeedTestPhase { idle, running, completed, cancelled, failed }

class ProxySpeedTestSheet extends ConsumerStatefulWidget {
  final String proxyName;

  const ProxySpeedTestSheet({super.key, required this.proxyName});

  @override
  ConsumerState<ProxySpeedTestSheet> createState() =>
      _ProxySpeedTestSheetState();
}

class _ProxySpeedTestSheetState extends ConsumerState<ProxySpeedTestSheet> {
  SpeedTestProvider _provider = SpeedTestProvider.cloudflare;
  SpeedTestDuration _duration = SpeedTestDuration.s8;
  SpeedTestStreams _streams = SpeedTestStreams.multi;
  late SpeedTestFuse _fuse;
  _SpeedTestPhase _phase = _SpeedTestPhase.idle;
  SpeedTestEvent? _sample;
  double _peakMbps = 0;
  String? _error;
  int _generation = 0;
  StreamSubscription<SpeedTestEvent>? _subscription;

  ProxyMultiplier? get _multiplier => parseProxyMultiplier(widget.proxyName);

  bool get _isHighMultiplier => _multiplier?.tier == ProxyMultiplierTier.high;

  @override
  void initState() {
    super.initState();
    _fuse = defaultSpeedTestFuseFor(_multiplier);
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }

  void _resetToIdle(VoidCallback update) {
    if (_phase == _SpeedTestPhase.running) return;
    setState(() {
      update();
      _phase = _SpeedTestPhase.idle;
      _sample = null;
      _peakMbps = 0;
      _error = null;
    });
  }

  void _selectProvider(SpeedTestProvider provider) {
    if (provider == _provider) return;
    _resetToIdle(() => _provider = provider);
  }

  void _selectDuration(SpeedTestDuration duration) {
    if (duration == _duration) return;
    _resetToIdle(() => _duration = duration);
  }

  void _selectStreams(SpeedTestStreams streams) {
    if (streams == _streams) return;
    _resetToIdle(() => _streams = streams);
  }

  void _selectFuse(SpeedTestFuse fuse) {
    if (fuse == _fuse) return;
    _resetToIdle(() => _fuse = fuse);
  }

  Future<void> _requestStart() async {
    if (_phase == _SpeedTestPhase.running) return;
    if (_isHighMultiplier) {
      final multiplier = _multiplier!;
      final billedCap = billedTrafficBytes(_fuse.bytes, multiplier);
      final confirmed = await dialogs.showMessage(
        context: context,
        title: '高倍率节点测速确认',
        message: TextSpan(
          text:
              '当前节点倍率为 ${multiplier.label}，'
              '测速 ${_duration.label}、${_streams.label}、'
              '流量上限 ${_fuse.label}。\n'
              '按倍率折算，本次最多消耗约 '
              '${formatTransferBytes(billedCap)} 套餐流量。确定开始测速？',
        ),
        confirmText: '继续测速',
        destructive: true,
      );
      if (!mounted || confirmed != true) return;
    }
    _start();
  }

  void _cancel() {
    if (_phase != _SpeedTestPhase.running) return;
    _generation++;
    unawaited(_subscription?.cancel());
    _subscription = null;
    setState(() {
      _phase = _SpeedTestPhase.cancelled;
    });
  }

  void _start() {
    final generation = ++_generation;
    unawaited(_subscription?.cancel());
    _subscription = null;
    setState(() {
      _phase = _SpeedTestPhase.running;
      _sample = null;
      _peakMbps = 0;
      _error = null;
    });

    final core = ref.read(coreHandlerProvider);
    final stream = core.api.speedTest(
      widget.proxyName,
      provider: _provider.id,
      maxBytes: _fuse.bytes,
      durationMs: _duration.ms,
      connectTimeoutMs: speedTestConnectTimeoutMs,
      stallTimeoutMs: speedTestStallTimeoutMs,
      streams: _streams.count,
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
        setState(() {
          _sample = event;
          _peakMbps = peak;
          if (event.done) {
            _subscription = null;
            _applyTerminalEvent(event);
          }
        });
      },
      onError: (Object error) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _subscription = null;
          _error = userFacingErrorMessage(error, currentAppLocalizations);
          _phase = _SpeedTestPhase.failed;
        });
      },
      onDone: () {
        if (!mounted || generation != _generation) return;
        if (_phase == _SpeedTestPhase.running) {
          setState(() {
            _subscription = null;
            _phase = _SpeedTestPhase.failed;
            _error ??= '测速连接已中断';
          });
        }
      },
      cancelOnError: true,
    );
  }

  void _applyTerminalEvent(SpeedTestEvent event) {
    final reason = event.endReason;
    if (reason == 'cancelled' || reason == 'preempted') {
      _phase = _SpeedTestPhase.cancelled;
      if (reason == 'preempted') {
        _error = '已被新的测速任务替代';
      }
      return;
    }
    if (reason == 'networkChanged') {
      _phase = _SpeedTestPhase.failed;
      _error = '网络已切换，测速已中断';
      return;
    }
    if (reason == 'stalled') {
      _phase = _SpeedTestPhase.failed;
      _error = event.bytes > 0 ? '下载停滞超过 5 秒，以上为已测部分稳态速度' : '下载停滞超过 5 秒';
      return;
    }
    if (reason == 'timeout') {
      _phase = _SpeedTestPhase.failed;
      _error = '连接测速服务器超时，可重试或换一个测速源';
      return;
    }
    if (reason == 'durationLimit' || reason == 'byteLimit') {
      _phase = _SpeedTestPhase.completed;
      _error = null;
      return;
    }
    if (event.error case final err? when err.isNotEmpty) {
      _phase = _SpeedTestPhase.failed;
      _error = speedTestErrorText(err);
      return;
    }
    _phase = _SpeedTestPhase.completed;
  }

  String _statusLabel() {
    final sample = _sample;
    return switch (_phase) {
      _SpeedTestPhase.idle => '就绪，点击开始测速',
      _SpeedTestPhase.running =>
        sample == null || sample.phase == 'connecting'
            ? (_provider == SpeedTestProvider.speedtest &&
                      (sample?.server.isEmpty ?? true)
                  ? '正在自动选择 Speedtest 服务器…'
                  : '正在连接测速服务器…')
            : '测速中…',
      _SpeedTestPhase.completed =>
        sample?.endReason == 'byteLimit' ? '已达 ${_fuse.label} 流量上限' : '测速完成',
      _SpeedTestPhase.cancelled =>
        sample?.endReason == 'preempted' ? '已中断' : '已取消',
      _SpeedTestPhase.failed => switch (sample?.endReason) {
        'networkChanged' => '网络切换已中断',
        'stalled' => '连接停滞',
        'timeout' => '连接超时',
        _ => '测速失败',
      },
    };
  }

  Color _statusColor(ColorScheme colorScheme) {
    return switch (_phase) {
      _SpeedTestPhase.idle => colorScheme.onSurfaceVariant,
      _SpeedTestPhase.running => colorScheme.primary,
      _SpeedTestPhase.completed => colorScheme.success,
      _SpeedTestPhase.cancelled => colorScheme.onSurfaceVariant,
      _SpeedTestPhase.failed => colorScheme.error,
    };
  }

  String _billedText(SpeedTestEvent? sample, ProxyMultiplier multiplier) {
    final cap = formatTransferBytes(billedTrafficBytes(_fuse.bytes, multiplier));
    final actual = sample?.bytes ?? 0;
    if (actual > 0) {
      final used = formatTransferBytes(billedTrafficBytes(actual, multiplier));
      return '已消耗约 $used，上限约 $cap（${multiplier.label}）';
    }
    final lowered = _isHighMultiplier && _fuse == SpeedTestFuse.mb50
        ? '\n高倍率节点已默认降到 50 MB，可手动改回 200 MB'
        : '';
    return '${_fuse.label} × ${multiplier.label}，最多约 $cap$lowered';
  }

  Widget _options<T>(
    BuildContext context,
    String title,
    List<(T, String)> segments,
    T value,
    ValueChanged<T> onChanged,
  ) {
    final running = _phase == _SpeedTestPhase.running;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          title,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
        IgnorePointer(
          ignoring: running,
          child: ExcludeFocus(
            excluding: running,
            child: Opacity(
              opacity: running ? 0.5 : 1,
              child: SegmentedControl<T>(
                segments: segments,
                value: value,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final running = _phase == _SpeedTestPhase.running;
    final idle = _phase == _SpeedTestPhase.idle;
    final sample = _sample;
    final multiplier = _multiplier;
    final heroMbps = running
        ? (sample?.instantMbps ?? 0)
        : (sample?.averageMbps ?? 0);
    final avgMbps = sample?.averageMbps ?? 0;
    final progress = idle
        ? 0.0
        : running
        ? speedTestProgressOf(sample, duration: _duration, fuse: _fuse)
        : _phase == _SpeedTestPhase.completed
        ? 1.0
        : (speedTestProgressOf(sample, duration: _duration, fuse: _fuse) ??
              0.0);
    final chains = sample?.chains ?? const <String>[];
    final showChains =
        chains.isNotEmpty &&
        (chains.length > 1 || chains.first != widget.proxyName);

    return ProxyInspectSheet(
      title: '测速',
      isLoading: running,
      onRefresh: _requestStart,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            vertical: segmentedControlOverhangY,
          ),
          child: Column(
            spacing: 12,
            children: [
              _options<SpeedTestProvider>(
                context,
                '测速源',
                [
                  for (final provider in SpeedTestProvider.values)
                    (provider, provider.label),
                ],
                _provider,
                _selectProvider,
              ),
              _options<SpeedTestDuration>(
                context,
                '测速时长',
                [
                  for (final duration in SpeedTestDuration.values)
                    (duration, duration.label),
                ],
                _duration,
                _selectDuration,
              ),
              _options<SpeedTestStreams>(
                context,
                '连接数',
                [
                  for (final streams in SpeedTestStreams.values)
                    (streams, streams.label),
                ],
                _streams,
                _selectStreams,
              ),
              _options<SpeedTestFuse>(
                context,
                '流量上限',
                [
                  for (final fuse in SpeedTestFuse.values) (fuse, fuse.label),
                ],
                _fuse,
                _selectFuse,
              ),
            ],
          ),
        ),
        Card(
          inert: true,
          radius: AppCorner.lg,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text(
                idle ? '-- Mbps' : formatSpeedMbps(heroMbps),
                style: AppTextStyle.title1
                    .of(context, emphasized: true)
                    .copyWith(color: colorScheme.onSurface)
                    .toTabular,
              ),
              Text(
                _statusLabel(),
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: _statusColor(colorScheme)),
              ),
              Text(
                idle
                    ? '${_provider.label} · ${_duration.label} · '
                          '${_streams.label} · 上限 ${_fuse.label}'
                    : '${running ? '瞬时速度' : '稳态均速'} · '
                          '${formatSpeedBytesPerSec(heroMbps)}',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant)
                    .toTabular,
              ),
              LinearProgressIndicator(value: progress, minHeight: 6),
            ],
          ),
        ),
        const SizedBox(height: infoSectionContentGap),
        generateSection(
          items: [
            ProxyInspectRow(title: '节点', value: widget.proxyName),
            ProxyInspectRow(
              title: '测速源与服务器',
              value: speedTestSourceText(_provider, sample),
            ),
            if (multiplier != null && multiplier.shouldDisplay)
              ProxyInspectRow(
                title: '倍率折算流量',
                value: _billedText(sample, multiplier),
              ),
            if (!idle) ...[
              ProxyInspectRow(
                title: '稳态均速',
                value:
                    '${formatSpeedMbps(avgMbps)} · ${formatSpeedBytesPerSec(avgMbps)}',
              ),
              if (_peakMbps > 0)
                ProxyInspectRow(
                  title: '峰值速度',
                  value: formatSpeedMbps(_peakMbps),
                ),
              if ((sample?.ttfbMs ?? 0) > 0)
                ProxyInspectRow(title: '首字节延迟', value: '${sample!.ttfbMs} ms'),
              ProxyInspectRow(
                title: '已下载',
                value:
                    '${formatTransferBytes(sample?.bytes ?? 0)} / ${_fuse.label}',
              ),
              if ((sample?.elapsedMs ?? 0) > 0)
                ProxyInspectRow(
                  title: '下载耗时',
                  value: '${(sample!.elapsedMs / 1000).toStringAsFixed(1)} 秒',
                ),
            ],
            if (showChains)
              ProxyInspectRow(
                title: '出站链路',
                value: chains.reversed.join(' → '),
              ),
            if (_error case final error?)
              ProxyInspectRow(title: '详情', value: error),
          ],
        ),
        const SizedBox(height: infoSectionContentGap),
        SizedBox(
          width: double.infinity,
          child: running
              ? OutlinedButton(
                  onPressed: _cancel,
                  child: const Text('取消测速'),
                )
              : FilledButton(
                  onPressed: _requestStart,
                  child: Text(idle ? '开始测速' : '重新测速'),
                ),
        ),
        ListFooter(
          text: _streams == SpeedTestStreams.multi
              ? '经该节点下载测速，不切换当前节点。'
                    '稳态均速不计前 25% 的爬坡时间，达到时长或流量上限即停止。'
              : '经该节点下载测速，不切换当前节点。'
                    '单连接在高延迟线路上可能低于 4 连接的结果。',
          last: true,
        ),
      ],
    );
  }
}
