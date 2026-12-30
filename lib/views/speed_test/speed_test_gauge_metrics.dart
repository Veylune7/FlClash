part of 'speed_test_gauge.dart';

class SpeedTestPhaseSteps extends StatelessWidget {
  final String phase;
  final bool includeUpload;

  const SpeedTestPhaseSteps({
    super.key,
    required this.phase,
    required this.includeUpload,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final stages = [
      ('latency', '延迟'),
      ('downloading', '下载'),
      if (includeUpload) ('uploading', '上传'),
    ];
    final currentIndex = switch (phase) {
      'completed' => stages.length,
      _ => stages.indexWhere((s) => s.$1 == phase),
    };

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < stages.length; i++) ...[
          if (i > 0)
            Container(
              width: 18,
              height: 1.5,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: i <= currentIndex
                  ? colorScheme.primary.withValues(alpha: 0.55)
                  : colorScheme.outlineVariant,
            ),
          _PhaseDot(
            label: stages[i].$2,
            done: i < currentIndex,
            active: i == currentIndex,
          ),
        ],
      ],
    );
  }
}

class _PhaseDot extends StatelessWidget {
  final String label;
  final bool done;
  final bool active;

  const _PhaseDot({
    required this.label,
    required this.done,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final color = done || active ? colorScheme.primary : colorScheme.outline;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          width: active ? 16 : 6,
          height: 6,
          decoration: ShapeDecoration(
            color: done || active ? color : colorScheme.outlineVariant,
            shape: AppShape.full,
          ),
        ),
        Text(
          label,
          style: AppTextStyle.caption1
              .of(context, emphasized: active)
              .copyWith(color: color),
        ),
      ],
    );
  }
}

class SpeedTestMetricTiles extends StatelessWidget {
  final SpeedTestEvent? sample;
  final bool running;
  final bool includeUpload;

  const SpeedTestMetricTiles({
    super.key,
    required this.sample,
    required this.running,
    required this.includeUpload,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final phase = sample?.phase ?? '';
    final dl = phase == 'downloading'
        ? (sample?.instantMbps ?? 0)
        : (sample?.downloadMbps ?? 0);
    final ul = phase == 'uploading'
        ? (sample?.instantMbps ?? 0)
        : (sample?.uploadMbps ?? 0);
    final hasDl = dl > 0;
    final hasUl = includeUpload && ul > 0;
    final lat = sample?.latencyMs ?? 0;
    final jit = sample?.jitterMs ?? 0;
    final hasLat = lat > 0;

    return Column(
      spacing: 8,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _MetricTile(
                glyph: AppGlyphs.arrowDown,
                color: colorScheme.primary,
                label: '下载',
                value: hasDl ? formatSpeedValue(dl) : '—',
                unit: hasDl ? formatSpeedUnit(dl) : 'Mbps',
                active: running && phase == 'downloading',
              ),
            ),
            Expanded(
              child: _MetricTile(
                glyph: AppGlyphs.arrowUp,
                color: colorScheme.tertiary,
                label: '上传',
                value: hasUl ? formatSpeedValue(ul) : '—',
                unit: hasUl ? formatSpeedUnit(ul) : 'Mbps',
                active: running && phase == 'uploading',
              ),
            ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _MetricTile(
                glyph: AppGlyphs.bolt,
                color: colorScheme.primary,
                label: '延迟',
                value: hasLat ? lat.round().toString() : '—',
                unit: hasLat ? 'ms' : '',
                active: running && phase == 'latency',
              ),
            ),
            Expanded(
              child: _MetricTile(
                glyph: AppGlyphs.radar,
                color: colorScheme.secondary,
                label: '抖动',
                value: hasLat ? jit.toStringAsFixed(1) : '—',
                unit: hasLat ? 'ms' : '',
                active: false,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  final Glyph glyph;
  final Color color;
  final String label;
  final String value;
  final String unit;
  final bool active;

  const _MetricTile({
    required this.glyph,
    required this.color,
    required this.label,
    required this.value,
    required this.unit,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: active
            ? color.withValues(alpha: 0.12)
            : colorScheme.surfaceContainer,
        shape: AppShape.md.copyWith(
          side: active
              ? BorderSide(color: color.withValues(alpha: 0.45), width: 1.2)
              : BorderSide.none,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          spacing: 8,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                color: color.withValues(alpha: 0.14),
                shape: AppShape.full,
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: GlyphIcon(glyph, size: 14, color: color),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: value,
                            style: AppTextStyle.subheadline
                                .of(context, emphasized: true)
                                .copyWith(color: colorScheme.onSurface)
                                .toTabular,
                          ),
                          if (unit.isNotEmpty)
                            TextSpan(
                              text: ' $unit',
                              style: AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SpeedTestThroughputChart extends StatelessWidget {
  final List<(double, double)> download;
  final List<(double, double)> upload;
  final String phase;
  final bool includeUpload;

  const SpeedTestThroughputChart({
    super.key,
    required this.download,
    required this.upload,
    required this.phase,
    required this.includeUpload,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Card(
      inert: true,
      radius: AppCorner.lg,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(
            '实时速率曲线',
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: colorScheme.onSurface),
          ),
          _ThroughputLane(
            label: '下载',
            color: colorScheme.primary,
            points: download,
            active: phase == 'downloading',
          ),
          if (includeUpload)
            _ThroughputLane(
              label: '上传',
              color: colorScheme.tertiary,
              points: upload,
              active: phase == 'uploading',
            ),
        ],
      ),
    );
  }
}

class _ThroughputLane extends StatelessWidget {
  final String label;
  final Color color;
  final List<(double, double)> points;
  final bool active;

  const _ThroughputLane({
    required this.label,
    required this.color,
    required this.points,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;
    var peak = 0.0;
    var sum = 0.0;
    for (final pt in points) {
      if (pt.$2 > peak) peak = pt.$2;
      sum += pt.$2;
    }
    final avg = points.isEmpty ? 0.0 : sum / points.length;

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colorScheme.surfaceContainer,
        shape: AppShape.md.copyWith(
          side: BorderSide(
            color: active
                ? color.withValues(alpha: 0.45)
                : colorScheme.outlineVariant.withValues(
                    alpha: isDark ? 0.24 : 0.36,
                  ),
            width: active ? 1.2 : 1,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: color,
                    shape: AppShape.full,
                  ),
                  child: const SizedBox(width: 7, height: 7),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: color),
                ),
                const Spacer(),
                Text(
                  peak > 0
                      ? '均 ${formatSpeedMbps(avg)} · 峰 ${formatSpeedMbps(peak)}'
                      : '—',
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant)
                      .toTabular,
                ),
              ],
            ),
            SizedBox(
              height: 60,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ThroughputLanePainter(
                    points: points,
                    peak: peak,
                    avg: avg,
                    color: color,
                    gridColor: colorScheme.outlineVariant.withValues(
                      alpha: isDark ? 0.22 : 0.35,
                    ),
                    isDark: isDark,
                    active: active,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThroughputLanePainter extends CustomPainter {
  final List<(double, double)> points;
  final double peak;
  final double avg;
  final Color color;
  final Color gridColor;
  final bool isDark;
  final bool active;

  const _ThroughputLanePainter({
    required this.points,
    required this.peak,
    required this.avg,
    required this.color,
    required this.gridColor,
    required this.isDark,
    required this.active,
  });

  static void _drawDashed(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length <= 0) return;
    final ux = dx / length;
    final uy = dy / length;
    var dist = 0.0;
    while (dist < length) {
      final next = math.min(dist + dash, length);
      canvas.drawLine(
        Offset(start.dx + ux * dist, start.dy + uy * dist),
        Offset(start.dx + ux * next, start.dy + uy * next),
        paint,
      );
      dist = next + gap;
    }
  }

  static void _buildMonotoneSpline(
    Path path,
    List<double> px,
    List<double> py,
    double minY,
    double maxY,
  ) {
    final n = px.length;
    if (n < 2) return;
    final dx = List<double>.filled(n - 1, 0.0);
    final d = List<double>.filled(n - 1, 0.0);
    for (var i = 0; i < n - 1; i++) {
      final stepX = px[i + 1] - px[i];
      dx[i] = stepX;
      d[i] = stepX > 1e-6 ? (py[i + 1] - py[i]) / stepX : 0.0;
    }
    final m = List<double>.filled(n, 0.0);
    m[0] = d[0];
    m[n - 1] = d[n - 2];
    for (var i = 1; i < n - 1; i++) {
      if (d[i - 1] * d[i] <= 0) {
        m[i] = 0.0;
      } else {
        final w1 = 2 * dx[i] + dx[i - 1];
        final w2 = dx[i] + 2 * dx[i - 1];
        m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i]);
      }
    }
    for (var i = 0; i < n - 1; i++) {
      final slope = d[i];
      if (slope.abs() <= 1e-9) {
        m[i] = 0.0;
        m[i + 1] = 0.0;
      } else {
        final a = m[i] / slope;
        final b = m[i + 1] / slope;
        final h = math.sqrt(a * a + b * b);
        if (h > 3.0) {
          final t = 3.0 / h;
          m[i] = t * a * slope;
          m[i + 1] = t * b * slope;
        }
      }
    }
    path.moveTo(px[0], py[0]);
    for (var i = 0; i < n - 1; i++) {
      final seg = dx[i] / 3.0;
      final cp1y = (py[i] + m[i] * seg).clamp(minY, maxY);
      final cp2y = (py[i + 1] - m[i + 1] * seg).clamp(minY, maxY);
      path.cubicTo(
        px[i] + seg,
        cp1y,
        px[i + 1] - seg,
        cp2y,
        px[i + 1],
        py[i + 1],
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;
    if (width <= 0 || height <= 0) return;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var r = 1; r <= 2; r++) {
      final y = (height / 3.0) * r;
      _drawDashed(
        canvas,
        Offset(0, y),
        Offset(width, y),
        gridPaint,
        dash: 2,
        gap: 3,
      );
    }
    if (points.length < 2 || peak <= 0) return;

    final prepared = smoothThroughputPoints(points);
    if (prepared.length < 2) return;

    var maxVal = peak;
    for (final pt in prepared) {
      if (pt.$2 > maxVal) maxVal = pt.$2;
    }
    maxVal *= 1.16;

    const padLeft = 3.0;
    const padRight = 5.0;
    const padTop = 5.0;
    const padBottom = 2.0;
    final drawW = math.max(1.0, width - padLeft - padRight);
    final drawH = math.max(1.0, height - padTop - padBottom);

    if (points.length >= 3 && avg > 0) {
      final avgY = (height - padBottom - (avg / maxVal) * drawH).clamp(
        padTop,
        height - padBottom,
      );
      final avgPaint = Paint()
        ..color = color.withValues(alpha: isDark ? 0.45 : 0.38)
        ..strokeWidth = 1;
      _drawDashed(
        canvas,
        Offset(0, avgY),
        Offset(width, avgY),
        avgPaint,
        dash: 3,
        gap: 3,
      );
    }

    final n = prepared.length;
    final px = List<double>.filled(n, 0.0);
    final py = List<double>.filled(n, 0.0);
    var minY = height;
    for (var i = 0; i < n; i++) {
      px[i] = padLeft + prepared[i].$1 * drawW;
      final y = (height - padBottom - (prepared[i].$2 / maxVal) * drawH).clamp(
        padTop * 0.5,
        height - padBottom,
      );
      py[i] = y;
      if (y < minY) minY = y;
    }

    final strokePath = Path();
    _buildMonotoneSpline(strokePath, px, py, padTop * 0.5, height - padBottom);
    final fillPath = Path()
      ..addPath(strokePath, Offset.zero)
      ..lineTo(px[n - 1], height)
      ..lineTo(px[0], height)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: isDark ? 0.28 : 0.20),
            color.withValues(alpha: 0.01),
          ],
        ).createShader(Rect.fromLTRB(0, minY, width, height)),
    );
    canvas.drawPath(
      strokePath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final lastOffset = Offset(px[n - 1], py[n - 1]);
    canvas.drawCircle(
      lastOffset,
      4.5,
      Paint()..color = color.withValues(alpha: active ? 0.28 : 0.18),
    );
    canvas.drawCircle(lastOffset, 2.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ThroughputLanePainter oldDelegate) =>
      !identical(oldDelegate.points, points) ||
      oldDelegate.points.length != points.length ||
      oldDelegate.peak != peak ||
      oldDelegate.avg != avg ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.isDark != isDark ||
      oldDelegate.active != active;
}
