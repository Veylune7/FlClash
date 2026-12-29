/* Licensed under GPL v3. Multiplier parsing adapted from Bettbox. */

import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

enum ProxyMultiplierTier {
  mistBlue,
  cobaltBlue,
  standard,
  indigoPurple,
  deepPurple,
  deepPlum,
}

@immutable
class ProxyMultiplier {
  final double value;

  const ProxyMultiplier(this.value);

  static const _epsilon = 1e-6;

  bool get isStandard => (value - 1.0).abs() <= _epsilon;

  bool get shouldDisplay => !isStandard;

  ProxyMultiplierTier get tier {
    if (value <= 0.2 + _epsilon) return ProxyMultiplierTier.mistBlue;
    if (value < 1.0 - _epsilon) return ProxyMultiplierTier.cobaltBlue;
    if (isStandard) return ProxyMultiplierTier.standard;
    if (value < 5.0 - _epsilon) return ProxyMultiplierTier.indigoPurple;
    if (value <= 8.0 + _epsilon) return ProxyMultiplierTier.deepPurple;
    return ProxyMultiplierTier.deepPlum;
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
      if (parsed >= 0 && parsed <= _maxValidMultiplier) {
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

Color? resolveMultiplierColor(ProxyMultiplierTier tier, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return switch (tier) {
    ProxyMultiplierTier.mistBlue =>
      isDark ? const Color(0xFF8FAEC9) : const Color(0xFF6382A6),
    ProxyMultiplierTier.cobaltBlue =>
      isDark ? const Color(0xFF7EA4E6) : const Color(0xFF3B62A8),
    ProxyMultiplierTier.standard => null,
    ProxyMultiplierTier.indigoPurple =>
      isDark ? const Color(0xFFA38DF0) : const Color(0xFF5642A6),
    ProxyMultiplierTier.deepPurple =>
      isDark ? const Color(0xFFB886F2) : const Color(0xFF5B2E91),
    ProxyMultiplierTier.deepPlum =>
      isDark ? const Color(0xFFCD86EA) : const Color(0xFF4E1D6E),
  };
}

class ProxyMultiplierBadge extends StatelessWidget {
  final ProxyMultiplier multiplier;
  final double? height;

  const ProxyMultiplierBadge({
    super.key,
    required this.multiplier,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final color = resolveMultiplierColor(
      multiplier.tier,
      context.colorScheme.brightness,
    );
    if (color == null) {
      return const SizedBox.shrink();
    }
    final textStyle = AppTextStyle.caption2
        .of(context, emphasized: true)
        .copyWith(
          color: color,
          height: 1.0,
          leadingDistribution: TextLeadingDistribution.even,
        )
        .toTabular;
    final badge = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 4,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(color: color, shape: AppShape.circle),
          child: const SizedBox.square(dimension: 5),
        ),
        Text(
          multiplier.label,
          maxLines: 1,
          softWrap: false,
          strutStyle: StrutStyle.fromTextStyle(
            textStyle,
            height: 1.0,
            leading: 0,
            leadingDistribution: TextLeadingDistribution.even,
            forceStrutHeight: true,
          ),
          textHeightBehavior: const TextHeightBehavior(
            applyHeightToFirstAscent: false,
            applyHeightToLastDescent: false,
            leadingDistribution: TextLeadingDistribution.even,
          ),
          style: textStyle,
        ),
      ],
    );
    if (height == null) {
      return badge;
    }
    return SizedBox(
      height: height,
      child: Center(widthFactor: 1, child: badge),
    );
  }
}
