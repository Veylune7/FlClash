/* Licensed under GPL v3. Multiplier parsing adapted from Bettbox. */

import 'package:fl_clash/common/proxy_multiplier.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

export 'package:fl_clash/common/proxy_multiplier.dart';

typedef ProxyMultiplierColors = ({
  Color fill,
  Color border,
  Color foreground,
  Color shadow,
});

const badgeHeight = 18.0;
const _badgePadding = EdgeInsets.symmetric(horizontal: 6);
const _lightFillAlpha = 0.82;
const _lightBorderAlpha = 0.3;
const _shadowAlpha = 0.12;
const _textShadow = Shadow(color: Color(0x1A000000), offset: Offset(0.5, 0.5));

({
  Color light,
  Color darkFill,
  double darkFillAlpha,
  double darkBorderAlpha,
  Color darkText,
})
_paletteOf(double value) {
  if (value < 1) {
    return (
      light: const Color(0xFF2B8AE2),
      darkFill: const Color(0xFF2B8AE2),
      darkFillAlpha: 0.24,
      darkBorderAlpha: 0.35,
      darkText: const Color(0xFF7CC4FF),
    );
  }
  if (value <= 3) {
    return (
      light: const Color(0xFFEAB823),
      darkFill: const Color(0xFFF2C430),
      darkFillAlpha: 0.24,
      darkBorderAlpha: 0.35,
      darkText: const Color(0xFFFFE066),
    );
  }
  if (value <= 5) {
    return (
      light: const Color(0xFFF29F18),
      darkFill: const Color(0xFFF5AD27),
      darkFillAlpha: 0.24,
      darkBorderAlpha: 0.35,
      darkText: const Color(0xFFFFC266),
    );
  }
  if (value < 10) {
    return (
      light: const Color(0xFFF27B1A),
      darkFill: const Color(0xFFF5891F),
      darkFillAlpha: 0.24,
      darkBorderAlpha: 0.35,
      darkText: const Color(0xFFFF9A66),
    );
  }
  return (
    light: const Color(0xFFEF533B),
    darkFill: const Color(0xFFF15A42),
    darkFillAlpha: 0.26,
    darkBorderAlpha: 0.38,
    darkText: const Color(0xFFFF7A66),
  );
}

ProxyMultiplierColors? resolveMultiplierColors(
  ProxyMultiplier multiplier,
  ColorScheme colorScheme,
) {
  if (!multiplier.isRenderable) return null;
  final palette = _paletteOf(multiplier.value);
  if (colorScheme.brightness == Brightness.dark) {
    return (
      fill: palette.darkFill.withValues(alpha: palette.darkFillAlpha),
      border: palette.darkFill.withValues(alpha: palette.darkBorderAlpha),
      foreground: palette.darkText,
      shadow: palette.darkFill.withValues(alpha: _shadowAlpha),
    );
  }
  return (
    fill: palette.light.withValues(alpha: _lightFillAlpha),
    border: const Color(0xFFFFFFFF).withValues(alpha: _lightBorderAlpha),
    foreground: const Color(0xFFFFFFFF),
    shadow: palette.light.withValues(alpha: _shadowAlpha),
  );
}

class ProxyMultiplierBadge extends StatelessWidget {
  final ProxyMultiplier multiplier;

  /// The height of the title line the badge aligns to the top of.
  final double? height;

  const ProxyMultiplierBadge({
    super.key,
    required this.multiplier,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final colors = resolveMultiplierColors(multiplier, context.colorScheme);
    if (colors == null) {
      return const SizedBox.shrink();
    }
    final size = AppTextStyle.caption2.size;
    final style = AppTextStyle.custom(
      context,
      size: size,
      leading: size,
      weight: FontWeight.w700,
    ).copyWith(color: colors.foreground, shadows: const [_textShadow]);
    final pill = SizedBox(
      height: badgeHeight,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colors.fill,
          shadows: [BoxShadow(color: colors.shadow, blurRadius: 5)],
          shape: AppShape.full.copyWith(
            side: BorderSide(color: colors.border, width: 0.5),
          ),
        ),
        child: Padding(
          padding: _badgePadding,
          child: Center(
            widthFactor: 1,
            child: Text(
              multiplier.label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              semanticsLabel: multiplier.tier == ProxyMultiplierTier.high
                  ? '高倍率 ${multiplier.label}'
                  : '倍率 ${multiplier.label}',
              style: style.toTabular,
            ),
          ),
        ),
      ),
    );
    if (height == null) {
      return pill;
    }
    return SizedBox(
      height: height,
      child: Align(alignment: Alignment.topCenter, widthFactor: 1, child: pill),
    );
  }
}
