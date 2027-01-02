/* Licensed under GPL v3. Multiplier parsing adapted from Bettbox. */

import 'package:flutter/foundation.dart' show immutable;

enum ProxyMultiplierTier { standard, regular, high }

@immutable
class ProxyMultiplier {
  final double value;

  const ProxyMultiplier(this.value);

  static const _epsilon = 1e-6;
  static const _highThreshold = 10.0;

  double get _normalized => value == 0 ? 0.0 : value;

  bool get _isValid => value.isFinite && value >= 0;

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
