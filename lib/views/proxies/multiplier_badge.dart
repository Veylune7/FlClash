/* Licensed under GPL v3. Multiplier parsing adapted from Bettbox. */

import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

enum ProxyMultiplierTier { standard, regular, high }

@immutable
class ProxyMultiplier {
  final double value;

  const ProxyMultiplier(this.value);

  static const _epsilon = 1e-6;
  static const _highThreshold = 10.0;

  double get _normalized => value == 0 ? 0.0 : value;

  bool get _isValid => value.isFinite && value >= 0;

  // Hide anything that formats to '1x' so 0.999 / 1.004 never render a tinted '1x' pill.
  bool get isStandard => _isValid && label == '1x';

  bool get isRenderable => _isValid && !isStandard;

  bool get shouldDisplay => isRenderable;

  ProxyMultiplierTier get tier {
    if (isStandard) return ProxyMultiplierTier.standard;
    if (value >= _highThreshold - _epsilon) return ProxyMultiplierTier.high;
    return ProxyMultiplierTier.regular;
  }

  String get label {
    if (!_isValid) return '';
    if (value == 0) return '0x';
    final rounded = value.roundToDouble();
    if ((value - rounded).abs() < _epsilon) {
      return '${rounded.toInt()}x';
    }
    var digits = 2;
    var trimmed = _trimFixed(value, digits);
    if (value > 0 && value < 0.01) {
      while (trimmed == '0' && digits < 12) {
        digits += 1;
        trimmed = _trimFixed(value, digits);
      }
    }
    return '${trimmed}x';
  }

  static String _trimFixed(double value, int digits) {
    return value.toStringAsFixed(digits).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ProxyMultiplier) return false;
    if (value.isNaN && other.value.isNaN) return true;
    return _normalized == other._normalized;
  }

  @override
  int get hashCode => value.isNaN ? double.nan.hashCode : _normalized.hashCode;
}

final _multiplierPatterns = <({RegExp pattern, double max})>[
  (
    pattern: RegExp(
      r'倍率\s*[:：]?\s*(0(?:\.\d+)?|[1-9]\d*(?:\.\d+)?)\s*(?:[xX×]|倍率|倍(?![速增加频数]))?(?![A-Za-z0-9.])',
    ),
    max: 999,
  ),
  (
    pattern: RegExp(
      r'(?<![A-Za-z0-9.])(0(?:\.\d+)?|[1-9]\d*(?:\.\d+)?)\s*(?:[xX×]|倍率|倍(?![速增加频数]))(?![A-Za-z0-9])',
    ),
    max: 999,
  ),
  (
    pattern: RegExp(
      r'(?<![A-Za-z0-9])×\s*(0(?:\.\d+)?|[1-9]\d*(?:\.\d+)?)(?![A-Za-z0-9.])',
    ),
    max: 100,
  ),
  // Pipe-anchored |xN/|XN accepts ints; bare xN skips 64/86 and bare XN needs a decimal.
  (
    pattern: RegExp(
      r'\|\s*[xX]\s*(?!(?:64|86)(?![A-Za-z0-9._]))(0(?:\.\d+)?|[1-9]\d*(?:\.\d+)?)(?![A-Za-z0-9._])',
    ),
    max: 100,
  ),
  (
    pattern: RegExp(
      r'(?<![A-Za-z0-9])[xX]\s*((?:0|[1-9]\d*)\.\d+)(?![A-Za-z0-9.])',
    ),
    max: 100,
  ),
  (
    pattern: RegExp(
      r'(?<![A-Za-z0-9_])x\s*(?!(?:64|86)(?![A-Za-z0-9._]))(0|[1-9]\d*)(?![A-Za-z0-9._])',
    ),
    max: 100,
  ),
];

({ProxyMultiplier multiplier, RegExpMatch match})? _matchMultiplier(
  String name,
) {
  if (name.isEmpty) return null;
  for (final entry in _multiplierPatterns) {
    for (final match in entry.pattern.allMatches(name)) {
      final raw = match.group(1);
      if (raw == null) continue;
      final parsed = double.tryParse(raw);
      if (parsed == null || parsed.isNaN || parsed.isInfinite) continue;
      if (parsed >= 0 && parsed <= entry.max) {
        return (multiplier: ProxyMultiplier(parsed), match: match);
      }
    }
  }
  return null;
}

ProxyMultiplier? parseProxyMultiplier(String name) {
  return _matchMultiplier(name)?.multiplier;
}

final _emptyBracketsPattern = RegExp(r'[\[\(（【]\s*[-_|·/,:：]*\s*[\]\)）】]');
final _openBracketLeadingSepPattern = RegExp(r'([\[\(（【])\s*[-_|·/,:：]+\s*');
final _closeBracketTrailingSepPattern = RegExp(r'\s*[-_|·/,:：]+\s*([\]\)）】])');
final _openBracketLeadingSpacePattern = RegExp(r'([\[\(（【])\s+');
final _closeBracketTrailingSpacePattern = RegExp(r'\s+([\]\)）】])');
final _duplicateSepPattern = RegExp(r'\s*([|·/])\s*(?:\1\s*)+');
final _duplicateDashPattern = RegExp(r'(?:\s*-\s*){2,}');
final _multiSpacePattern = RegExp(r'\s{2,}');
final _edgeSepPattern = RegExp(r'^[\s\-_|·/,:：]+|[\s\-_|·/,:：]+$');

final _alnumEndPattern = RegExp(r'[A-Za-z0-9]$');
final _alnumStartPattern = RegExp(r'^[A-Za-z0-9]');

String stripProxyMultiplier(String name) {
  final matched = _matchMultiplier(name);
  if (matched == null || !matched.multiplier.shouldDisplay) return name;

  final match = matched.match;
  final before = name.substring(0, match.start);
  final after = name.substring(match.end);
  final needJoinSpace =
      _alnumEndPattern.hasMatch(before) && _alnumStartPattern.hasMatch(after);
  var cleaned = needJoinSpace ? '$before $after' : '$before$after';

  cleaned = cleaned.replaceAll(_emptyBracketsPattern, ' ');
  cleaned = cleaned.replaceAllMapped(
    _openBracketLeadingSepPattern,
    (m) => m.group(1)!,
  );
  cleaned = cleaned.replaceAllMapped(
    _closeBracketTrailingSepPattern,
    (m) => m.group(1)!,
  );
  cleaned = cleaned.replaceAllMapped(
    _openBracketLeadingSpacePattern,
    (m) => m.group(1)!,
  );
  cleaned = cleaned.replaceAllMapped(
    _closeBracketTrailingSpacePattern,
    (m) => m.group(1)!,
  );
  cleaned = cleaned.replaceAllMapped(
    _duplicateSepPattern,
    (m) => ' ${m.group(1)!} ',
  );
  cleaned = cleaned.replaceAll(_duplicateDashPattern, '-');
  cleaned = cleaned.replaceAll(_multiSpacePattern, ' ');
  cleaned = cleaned.replaceAll(_edgeSepPattern, '');

  return cleaned.isEmpty ? name : cleaned;
}

const _cacheLimit = 4096;
final _titles = <String, ({ProxyMultiplier? badge, String title})>{};

/// What a card shows of [name], which stays the proxy's identity.
({ProxyMultiplier? badge, String title}) proxyTitleOf(String name) {
  final cached = _titles[name];
  if (cached != null) return cached;
  if (_titles.length >= _cacheLimit) _titles.clear();
  final multiplier = parseProxyMultiplier(name);
  final badge = multiplier != null && multiplier.shouldDisplay
      ? multiplier
      : null;
  return _titles[name] = (
    badge: badge,
    title: badge == null ? name : stripProxyMultiplier(name),
  );
}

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
