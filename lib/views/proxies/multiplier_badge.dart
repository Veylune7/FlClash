/* Licensed under GPL v3. Multiplier parsing adapted from Bettbox. */

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

enum ProxyMultiplierTier { standard, regular, high }

@immutable
class ProxyMultiplier {
  final double value;

  const ProxyMultiplier(this.value);

  static const _epsilon = 1e-6;
  static const _highThreshold = 10.0;

  bool get isStandard => (value - 1.0).abs() <= _epsilon;

  bool get shouldDisplay => !isStandard;

  ProxyMultiplierTier get tier {
    if (isStandard) return ProxyMultiplierTier.standard;
    if (value >= _highThreshold - _epsilon) return ProxyMultiplierTier.high;
    return ProxyMultiplierTier.regular;
  }

  String get label {
    final rounded = value.roundToDouble();
    if ((value - rounded).abs() < _epsilon) {
      return '${rounded.toInt()}x';
    }
    final trimmed = value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return '${trimmed}x';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProxyMultiplier && (other.value - value).abs() < _epsilon;

  @override
  int get hashCode => (value * 100).round().hashCode;
}

final _multiplierPatterns = <RegExp>[
  RegExp(r'倍率\s*[:：]?\s*(\d+(?:\.\d+)?)\s*(?:[xX×]|倍率?)?(?![A-Za-z0-9])'),
  RegExp(r'(?<![A-Za-z0-9.])(\d+(?:\.\d+)?)\s*(?:[xX×]|倍率?)(?![A-Za-z0-9])'),
  RegExp(r'(?<![A-Za-z0-9])(?:[xX×])\s*(\d+(?:\.\d+)?)(?![A-Za-z0-9.])'),
  RegExp(r'[\[\(（【]\s*(\d+\.\d+)\s*[\]\)）】]'),
];

const _maxValidMultiplier = 100.0;

({ProxyMultiplier multiplier, RegExpMatch match})? _matchMultiplier(
  String name,
) {
  if (name.isEmpty) return null;
  for (final pattern in _multiplierPatterns) {
    for (final match in pattern.allMatches(name)) {
      final raw = match.group(1);
      if (raw == null) continue;
      final parsed = double.tryParse(raw);
      if (parsed == null || parsed.isNaN || parsed.isInfinite) continue;
      if (parsed > ProxyMultiplier._epsilon && parsed <= _maxValidMultiplier) {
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
  if (matched == null) return name;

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
  return _titles[name] = (
    badge: multiplier != null && multiplier.shouldDisplay ? multiplier : null,
    title: multiplier == null ? name : stripProxyMultiplier(name),
  );
}

typedef ProxyMultiplierColors = ({Color? background, Color foreground});

const _highBadgePadding = EdgeInsets.symmetric(horizontal: 6, vertical: 3);
const _highIconSize = 12.0;
const _highIconGap = 3.0;

// Both alphas keep 4.5:1 on the card and block surfaces a proxy card takes.
const _lightRegularAlpha = 0.65;
const _darkRegularAlpha = 0.6;

ProxyMultiplierColors? resolveMultiplierColors(
  ProxyMultiplierTier tier,
  ColorScheme colorScheme,
) {
  final isDark = colorScheme.brightness == Brightness.dark;
  return switch (tier) {
    ProxyMultiplierTier.standard => null,
    ProxyMultiplierTier.regular => (
      background: null,
      foreground: colorScheme.onSurface.withValues(
        alpha: isDark ? _darkRegularAlpha : _lightRegularAlpha,
      ),
    ),
    ProxyMultiplierTier.high => (
      background: isDark ? const Color(0xFFBD5600) : const Color(0xFFB85408),
      foreground: Colors.white,
    ),
  };
}

class ProxyMultiplierBadge extends StatelessWidget {
  final ProxyMultiplier multiplier;

  /// The height of the title line the badge centers on.
  final double? height;

  const ProxyMultiplierBadge({
    super.key,
    required this.multiplier,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final tier = multiplier.tier;
    final colors = resolveMultiplierColors(tier, context.colorScheme);
    if (colors == null) {
      return const SizedBox.shrink();
    }
    final isHigh = tier == ProxyMultiplierTier.high;
    final size = AppTextStyle.caption2.size;
    final style = AppTextStyle.custom(
      context,
      size: size,
      leading: size,
      weight: isHigh ? FontWeight.w700 : FontWeight.w400,
    ).copyWith(color: colors.foreground);
    final label = Text(
      multiplier.label,
      maxLines: 1,
      softWrap: false,
      semanticsLabel: isHigh
          ? '高倍率 ${multiplier.label}'
          : '倍率 ${multiplier.label}',
      style: style.toTabular,
    );
    final Widget badge = isHigh
        ? DecoratedBox(
            decoration: ShapeDecoration(
              color: colors.background,
              shape: AppShape.full,
            ),
            child: Padding(
              padding: _highBadgePadding,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: _highIconGap,
                children: [
                  GlyphIcon(
                    AppGlyphs.warning,
                    size: _highIconSize,
                    fill: 1,
                    color: colors.foreground,
                  ),
                  label,
                ],
              ),
            ),
          )
        : label;
    if (height == null) {
      return badge;
    }
    return SizedBox(
      height: height,
      child: Center(widthFactor: 1, child: badge),
    );
  }
}
