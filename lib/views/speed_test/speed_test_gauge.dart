import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/speed_test.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

part 'speed_test_gauge_metrics.dart';

const speedGaugeStartAngle = math.pi * 0.75;
const speedGaugeSweepAngle = math.pi * 1.5;
const speedGaugeCapPad = (math.pi * 2 - speedGaugeSweepAngle) / 2;
const speedGaugeGradientSeam = speedGaugeStartAngle - speedGaugeCapPad;

SweepGradient buildSpeedGaugeArcGradient({
  required Color startColor,
  required Color endColor,
}) {
  return SweepGradient(
    startAngle: speedGaugeCapPad,
    endAngle: speedGaugeCapPad + speedGaugeSweepAngle,
    colors: [startColor, endColor],
    transform: const GradientRotation(speedGaugeGradientSeam),
  );
}

class GaugeScaleLabelCache {
  List<TextPainter> _normal = const [];
  List<TextPainter> _passed = const [];
  TextStyle? _style;
  Color? _passedColor;
  TextScaler? _textScaler;
  int _buildCount = 0;

  int get buildCount => _buildCount;

  List<TextPainter> get normal => _normal;

  List<TextPainter> get passed => _passed;

  void ensure({
    required TextStyle style,
    required Color passedColor,
    required TextScaler textScaler,
  }) {
    if (_style == style &&
        _passedColor == passedColor &&
        _textScaler == textScaler &&
        _normal.length == speedTestGaugeMarks.length &&
        _passed.length == speedTestGaugeMarks.length) {
      return;
    }
    _disposePainters();
    _style = style;
    _passedColor = passedColor;
    _textScaler = textScaler;
    _buildCount++;
    final passedStyle = style.copyWith(color: passedColor);
    final last = speedTestGaugeMarks.length - 1;
    _normal = List<TextPainter>.generate(speedTestGaugeMarks.length, (i) {
      final label = i == last
          ? '1G+'
          : speedTestGaugeMarks[i].toStringAsFixed(0);
      return TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
    }, growable: false);
    _passed = List<TextPainter>.generate(speedTestGaugeMarks.length, (i) {
      final label = i == last
          ? '1G+'
          : speedTestGaugeMarks[i].toStringAsFixed(0);
      return TextPainter(
        text: TextSpan(text: label, style: passedStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
    }, growable: false);
  }

  void _disposePainters() {
    for (final painter in _normal) {
      painter.dispose();
    }
    for (final painter in _passed) {
      painter.dispose();
    }
    _normal = const [];
    _passed = const [];
  }

  void dispose() {
    _disposePainters();
    _style = null;
    _passedColor = null;
    _textScaler = null;
  }
}

class SpeedTestGauge extends StatefulWidget {
  final double size;
  final String phase;
  final double valueMbps;
  final String statusLabel;
  final Animation<double> spinner;
  final bool showValue;
  final int streams;
  final VoidCallback? onCycleStreams;

  const SpeedTestGauge({
    super.key,
    required this.size,
    required this.phase,
    required this.valueMbps,
    required this.statusLabel,
    required this.spinner,
    required this.showValue,
    required this.streams,
    this.onCycleStreams,
  });

  @override
  State<SpeedTestGauge> createState() => _SpeedTestGaugeState();
}

class _SpeedTestGaugeState extends State<SpeedTestGauge> {
  final _labelCache = GaugeScaleLabelCache();

  @override
  void dispose() {
    _labelCache.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final phase = widget.phase;
    final valueMbps = widget.valueMbps;
    final statusLabel = widget.statusLabel;
    final showValue = widget.showValue;
    final streams = widget.streams;
    final colorScheme = context.colorScheme;
    final isUpload = phase == 'uploading';
    final accent = isUpload ? colorScheme.tertiary : colorScheme.primary;
    final startColor =
        Color.lerp(
          accent,
          isUpload ? colorScheme.primary : colorScheme.tertiary,
          0.52,
        ) ??
        accent;
    final markStyle = AppTextStyle.custom(
      context,
      size: (size / 22).clamp(9.0, 12.0),
      leading: (size / 20).clamp(10.0, 14.0),
      weight: FontWeight.w600,
    ).copyWith(color: colorScheme.outline.withValues(alpha: 0.78));
    final textScaler = MediaQuery.textScalerOf(context);
    _labelCache.ensure(
      style: markStyle,
      passedColor: colorScheme.onSurface,
      textScaler: textScaler,
    );
    final numberStyle = AppTextStyle.custom(
      context,
      size: (size / 6.8).clamp(28.0, 44.0),
      leading: (size / 6.2).clamp(32.0, 48.0),
      weight: FontWeight.w300,
    ).copyWith(color: colorScheme.onSurface, letterSpacing: -0.6).toTabular;

    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size * 0.90,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: showValue ? speedGaugeFraction(valueMbps) : 0.0),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          builder: (context, fraction, _) {
            return AnimatedBuilder(
              animation: widget.spinner,
              builder: (context, _) {
                return CustomPaint(
                  painter: _GaugePainter(
                    fraction: fraction,
                    color: accent,
                    startColor: startColor,
                    trackColor: colorScheme.surfaceContainerHighest,
                    needleColor: colorScheme.onSurface,
                    normalLabels: _labelCache.normal,
                    passedLabels: _labelCache.passed,
                    labelBuildCount: _labelCache.buildCount,
                    spin: widget.spinner.isAnimating
                        ? Curves.easeInOut.transform(widget.spinner.value)
                        : null,
                    showNeedle: showValue,
                  ),
                  child: _GaugeReadout(
                    size: size,
                    statusLabel: statusLabel,
                    valueText: showValue ? formatSpeedValue(valueMbps) : '—',
                    numberStyle: numberStyle,
                    accent: accent,
                    isUpload: isUpload,
                    unitLabel: '${formatSpeedUnit(valueMbps)} · $streams 连接',
                    onCycleStreams: widget.onCycleStreams,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _GaugeReadout extends StatelessWidget {
  const _GaugeReadout({
    required this.size,
    required this.statusLabel,
    required this.valueText,
    required this.numberStyle,
    required this.accent,
    required this.isUpload,
    required this.unitLabel,
    required this.onCycleStreams,
  });

  final double size;
  final String statusLabel;
  final String valueText;
  final TextStyle numberStyle;
  final Color accent;
  final bool isUpload;
  final String unitLabel;
  final VoidCallback? onCycleStreams;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: EdgeInsets.only(top: size * 0.54),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            statusLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
          Text(valueText, maxLines: 1, style: numberStyle),
          const SizedBox(height: 2),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onCycleStreams,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: accent.withValues(alpha: 0.12),
                shape: AppShape.full,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    GlyphIcon(
                      isUpload ? AppGlyphs.arrowUp : AppGlyphs.arrowDown,
                      size: 13,
                      color: accent,
                    ),
                    Text(
                      unitLabel,
                      style: AppTextStyle.caption1
                          .of(context, emphasized: true)
                          .copyWith(color: accent)
                          .toTabular,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color startColor;
  final Color trackColor;
  final Color needleColor;
  final List<TextPainter> normalLabels;
  final List<TextPainter> passedLabels;
  final int labelBuildCount;
  final double? spin;
  final bool showNeedle;

  const _GaugePainter({
    required this.fraction,
    required this.color,
    required this.startColor,
    required this.trackColor,
    required this.needleColor,
    required this.normalLabels,
    required this.passedLabels,
    required this.labelBuildCount,
    required this.spin,
    required this.showNeedle,
  });

  static const _start = speedGaugeStartAngle;
  static const _sweep = speedGaugeSweepAngle;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = size.width / 13.5;
    final center = Offset(size.width / 2, size.width / 2);
    final radius = size.width / 2 - strokeWidth / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;

    canvas.drawArc(rect, _start, _sweep, false, stroke..color = trackColor);

    final sweep = _sweep * fraction;
    if (fraction > 0.002) {
      canvas.drawArc(
        rect,
        _start,
        sweep,
        false,
        stroke
          ..shader = buildSpeedGaugeArcGradient(
            startColor: startColor,
            endColor: color,
          ).createShader(rect),
      );
      stroke.shader = null;
    }

    if (spin case final spinValue?) {
      const length = math.pi / 5;
      canvas.drawArc(
        rect,
        _start + (_sweep - length) * spinValue,
        length,
        false,
        stroke..color = color.withValues(alpha: 0.72),
      );
    }

    final labelRadius = radius - strokeWidth / 2 - size.width * 0.085;
    final segments = speedTestGaugeMarks.length - 1;
    for (var i = 0; i < speedTestGaugeMarks.length; i++) {
      final position = i / segments;
      final angle = _start + _sweep * position;
      final painter = position <= fraction + 0.001
          ? passedLabels[i]
          : normalLabels[i];
      final labelCenter =
          center + Offset(math.cos(angle), math.sin(angle)) * labelRadius;
      painter.paint(
        canvas,
        labelCenter - Offset(painter.width / 2, painter.height / 2),
      );
    }

    if (!showNeedle) return;
    final angle = _start + sweep;
    final direction = Offset(math.cos(angle), math.sin(angle));
    final normal = Offset(-direction.dy, direction.dx);
    final outer = size.width / 2;
    final base = center - direction * outer * 0.10;
    final tip = center + direction * outer * 0.48;
    final baseHalf = outer * 0.055;
    final tipHalf = outer * 0.032;
    final needle = Path()
      ..moveTo(base.dx + normal.dx * baseHalf, base.dy + normal.dy * baseHalf)
      ..lineTo(tip.dx + normal.dx * tipHalf, tip.dy + normal.dy * tipHalf)
      ..lineTo(tip.dx - normal.dx * tipHalf, tip.dy - normal.dy * tipHalf)
      ..lineTo(base.dx - normal.dx * baseHalf, base.dy - normal.dy * baseHalf)
      ..close();
    canvas.drawPath(
      needle,
      Paint()
        ..shader = ui.Gradient.linear(
          base,
          tip,
          [
            needleColor.withValues(alpha: 0),
            needleColor.withValues(alpha: 0.35),
            needleColor.withValues(alpha: 0.88),
          ],
          const [0, 0.4, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_GaugePainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.startColor != startColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.needleColor != needleColor ||
      oldDelegate.labelBuildCount != labelBuildCount ||
      oldDelegate.spin != spin ||
      oldDelegate.showNeedle != showNeedle;
}
