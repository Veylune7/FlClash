part of 'speed_test_page.dart';

mixin _SpeedTestPageCards on _SpeedTestPageHost {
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
          _InfoLine(glyph: AppGlyphs.rules, label: '路由', value: _routeLabel()),
          _InfoLine(glyph: AppGlyphs.dns, label: '服务器', value: _serverLabel()),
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
            color: _isHighMultiplier ? colorScheme.error : colorScheme.primary,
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
                      icon: GlyphIcon(AppGlyphs.playPause(0), fill: 1),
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
                          children: [outbound, fuse, ?chart, footer],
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
              if (chart case final c?) ...[const SizedBox(height: 10), c],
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
