import 'dart:math' as math;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/multiplier_badge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

double _relativeLuminance(Color color) {
  double linearize(double channel) => channel <= 0.03928
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linearize(color.r) +
      0.7152 * linearize(color.g) +
      0.0722 * linearize(color.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('parseProxyMultiplier & tier', () {
    test('sorts a multiplier into standard, regular or high', () {
      final cases = <(String, double?, ProxyMultiplierTier?, bool)>[
        ('[Derlin]-[中转0.1x]香港·41', 0.1, ProxyMultiplierTier.regular, true),
        ('[Derlin]-[中转0.2x]香港·42', 0.2, ProxyMultiplierTier.regular, true),
        ('[Derlin]-[直连0.5x]香港·33', 0.5, ProxyMultiplierTier.regular, true),
        ('香港 01 0.8倍', 0.8, ProxyMultiplierTier.regular, true),
        ('[Derlin]-[中转1x]香港·10', 1.0, ProxyMultiplierTier.standard, false),
        ('香港 IEPL 1.0x', 1.0, ProxyMultiplierTier.standard, false),
        ('山海 | 香港 01 1.5x', 1.5, ProxyMultiplierTier.regular, true),
        ('[Derlin]-[灵车专线2x]香港·50', 2.0, ProxyMultiplierTier.regular, true),
        ('专线 4.5x 香港', 4.5, ProxyMultiplierTier.regular, true),
        ('专线 5x 日本', 5.0, ProxyMultiplierTier.regular, true),
        ('专线 8x 新加坡', 8.0, ProxyMultiplierTier.regular, true),
        ('专线 9.9x 台湾', 9.9, ProxyMultiplierTier.regular, true),
        ('专线 10x 韩国', 10.0, ProxyMultiplierTier.high, true),
        ('极速专线 12x 英国', 12.0, ProxyMultiplierTier.high, true),
        ('尊享 IPLC 25x 香港', 25.0, ProxyMultiplierTier.high, true),
        ('尊享 IPLC 100x 香港', 100.0, ProxyMultiplierTier.high, true),
      ];

      for (final (name, expectedValue, expectedTier, shouldDisplay) in cases) {
        final parsed = parseProxyMultiplier(name);
        expect(parsed?.value, expectedValue, reason: name);
        expect(parsed?.tier, expectedTier, reason: name);
        expect(parsed?.shouldDisplay, shouldDisplay, reason: name);
      }
    });

    test('reads none from names without one', () {
      const noMultiplierNames = [
        '[Derlin]-[中转]新加坡·38',
        '山海-香港-IEPL-01',
        'SOLO | 🇯🇵 日本 01',
        'aws-x25519-tokyo-01',
        '香港 01 [02]',
        '🇭🇰 自建-香港-CN2',
        '公益 0x',
        '免费 0.0x',
        '节点 倍率:0',
        '',
      ];
      for (final name in noMultiplierNames) {
        expect(parseProxyMultiplier(name), isNull, reason: name);
      }
    });

    test('each visible tier meets WCAG AA contrast in both themes', () {
      for (final brightness in Brightness.values) {
        final isDark = brightness == Brightness.dark;
        for (final style in ColorStyle.values) {
          final scheme = seededColorScheme(
            seedColor: const Color(0xFFF44847),
            brightness: brightness,
            style: style,
          );
          expect(
            resolveMultiplierColors(ProxyMultiplierTier.standard, scheme),
            isNull,
          );

          final regular = resolveMultiplierColors(
            ProxyMultiplierTier.regular,
            scheme,
          )!;
          expect(regular.background, isNull);
          expect(
            regular.foreground,
            scheme.onSurface.withValues(alpha: isDark ? 0.6 : 0.65),
          );
          for (final level in [SurfaceLevel.card, SurfaceLevel.block]) {
            final surface = level.colorOf(scheme);
            expect(
              _contrastRatio(
                Color.alphaBlend(regular.foreground, surface),
                surface,
              ),
              greaterThanOrEqualTo(4.5),
              reason: 'regular/$brightness/$style/$level',
            );
          }

          final high = resolveMultiplierColors(
            ProxyMultiplierTier.high,
            scheme,
          )!;
          expect(
            high.background,
            isDark ? const Color(0xFFBD5600) : const Color(0xFFB85408),
          );
          expect(high.foreground, const Color(0xFFFFFFFF));
          expect(
            _contrastRatio(high.foreground, high.background!),
            greaterThanOrEqualTo(4.5),
            reason: 'high/$brightness contrast below WCAG AA',
          );
        }
      }
    });
  });

  test('the title drops the multiplier and what set it apart', () {
    const cases = {
      '[Derlin]-[中转0.1x]香港·41': '[Derlin]-[中转]香港·41',
      '[Derlin]-[中转0.1x]🇭🇰 香港·41': '[Derlin]-[中转]🇭🇰 香港·41',
      '🇭🇰 山海-香港-IEPL-01 0.5x': '🇭🇰 山海-香港-IEPL-01',
      '[山海] 香港·IEPL·01 [2x]': '[山海] 香港·IEPL·01',
      '山海 | 日本 02 · 倍率1.5x': '山海 | 日本 02',
      '山海 | 香港 01 | 2x | IEPL': '山海 | 香港 01 | IEPL',
      '山海-新加坡-03': '山海-新加坡-03',
      'SOLO | 🇯🇵 日本 01': 'SOLO | 🇯🇵 日本 01',
      '[SOLO] 🇸🇬 新加坡 02 (1.5x)': '[SOLO] 🇸🇬 新加坡 02',
      'aws-tokyo-vless-x25519': 'aws-tokyo-vless-x25519',
      '自建-洛杉矶-CN2': '自建-洛杉矶-CN2',
      '香港-IEPL-01-2x': '香港-IEPL-01',
      '台湾 05 0.1x': '台湾 05',
      '🇯🇵 日本-01 [1x]': '🇯🇵 日本-01',
      '🇺🇸 美国-IPLC-01 12x': '🇺🇸 美国-IPLC-01',
      '2x': '2x',
    };
    cases.forEach((name, title) {
      expect(stripProxyMultiplier(name), title, reason: name);
      expect(proxyTitleOf(name).title, title, reason: name);
    });
  });

  test('a standard multiplier gets no badge', () {
    expect(proxyTitleOf('香港 01 1x').badge, isNull);
    expect(proxyTitleOf('香港 01 2x').badge, const ProxyMultiplier(2));
  });

  for (final brightness in Brightness.values) {
    testWidgets('draws each tier in its own shape in ${brightness.name} mode', (
      tester,
    ) async {
      final theme = ThemeData(brightness: brightness);
      final scheme = theme.colorScheme;
      await tester.pumpWidget(
        TestApp(
          theme: theme,
          child: const Column(
            children: [
              ProxyMultiplierBadge(
                key: ValueKey('1x'),
                multiplier: ProxyMultiplier(1.0),
                height: 20,
              ),
              ProxyMultiplierBadge(
                key: ValueKey('0.5x'),
                multiplier: ProxyMultiplier(0.5),
                height: 20,
              ),
              ProxyMultiplierBadge(
                key: ValueKey('5x'),
                multiplier: ProxyMultiplier(5.0),
                height: 20,
              ),
              ProxyMultiplierBadge(
                key: ValueKey('9.9x'),
                multiplier: ProxyMultiplier(9.9),
                height: 20,
              ),
              ProxyMultiplierBadge(
                key: ValueKey('10x'),
                multiplier: ProxyMultiplier(10.0),
                height: 20,
              ),
              ProxyMultiplierBadge(
                key: ValueKey('25x'),
                multiplier: ProxyMultiplier(25.0),
                height: 20,
              ),
            ],
          ),
        ),
      );

      Finder inside(String label, Type type) => find.descendant(
        of: find.byKey(ValueKey(label)),
        matching: find.byType(type),
      );

      expect(find.text('1x'), findsNothing);
      expect(tester.getSize(find.byKey(const ValueKey('1x'))), Size.zero);

      final isDark = brightness == Brightness.dark;
      final gray = scheme.onSurface.withValues(alpha: isDark ? 0.6 : 0.65);
      for (final label in ['0.5x', '5x', '9.9x']) {
        final text = tester.widget<Text>(find.text(label));
        expect(text.style?.color, gray, reason: label);
        expect(text.style?.fontSize, 11, reason: label);
        expect(text.style?.fontWeight, FontWeight.w400, reason: label);
        expect(
          text.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
          reason: label,
        );
        expect(text.semanticsLabel, '倍率 $label');
        expect(inside(label, DecoratedBox), findsNothing, reason: label);
        expect(inside(label, ColoredBox), findsNothing, reason: label);
        expect(inside(label, GlyphIcon), findsNothing, reason: label);
      }

      final amber = isDark ? const Color(0xFFBD5600) : const Color(0xFFB85408);
      const white = Color(0xFFFFFFFF);
      for (final label in ['10x', '25x']) {
        final text = tester.widget<Text>(find.text(label));
        expect(text.style?.color, white, reason: label);
        expect(text.style?.fontSize, 11, reason: label);
        expect(text.style?.fontWeight, FontWeight.w700, reason: label);
        expect(
          text.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
          reason: label,
        );
        expect(text.semanticsLabel, '高倍率 $label');

        final box = tester.widget<DecoratedBox>(inside(label, DecoratedBox));
        final decoration = box.decoration as ShapeDecoration;
        expect(decoration.color, amber, reason: label);
        expect(decoration.shape, AppShape.full, reason: label);

        final glyph = tester.widget<GlyphIcon>(inside(label, GlyphIcon));
        expect(glyph.glyph, AppGlyphs.warning, reason: label);
        expect(glyph.fill, 1, reason: label);
        expect(glyph.color, white, reason: label);
      }
    });
  }

  testWidgets('both shapes center on the title line and never overlap it', (
    tester,
  ) async {
    const longTitle = '超长节点标题用于验证倍率徽章与选中标记并排时不会重叠';
    Widget row(String id, double value, {required bool selected}) => Row(
      key: ValueKey(id),
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Expanded(
          child: SizedBox(
            key: ValueKey('$id-title'),
            height: 40,
            child: const Text(longTitle, maxLines: 2),
          ),
        ),
        if (selected) const SelectionBadge(),
        ProxyMultiplierBadge(multiplier: ProxyMultiplier(value), height: 20),
      ],
    );

    await tester.pumpWidget(
      TestApp(
        child: Center(
          child: SizedBox(
            width: 240,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                row('regular', 5.0, selected: false),
                row('regular-selected', 5.0, selected: true),
                row('high', 25.0, selected: false),
                row('high-selected', 25.0, selected: true),
              ],
            ),
          ),
        ),
      ),
    );

    const ids = ['regular', 'regular-selected', 'high', 'high-selected'];
    for (final id in ids) {
      final rowFinder = find.byKey(ValueKey(id));
      Finder inside(Type type) {
        return find.descendant(of: rowFinder, matching: find.byType(type));
      }
      final rowRect = tester.getRect(rowFinder);
      final titleRect = tester.getRect(find.byKey(ValueKey('$id-title')));
      final badgeRect = tester.getRect(inside(ProxyMultiplierBadge));
      final lineCenter = titleRect.top + 10;

      expect(badgeRect.width, greaterThan(0), reason: id);
      expect(badgeRect.right, closeTo(rowRect.right, 0.5), reason: id);
      expect(titleRect.right, lessThanOrEqualTo(badgeRect.left), reason: id);
      if (id.endsWith('selected')) {
        final markRect = tester.getRect(inside(SelectionBadge));
        expect(titleRect.right, lessThanOrEqualTo(markRect.left), reason: id);
        expect(markRect.right, lessThanOrEqualTo(badgeRect.left), reason: id);
      }

      final textRect = tester.getRect(
        find.descendant(
          of: inside(ProxyMultiplierBadge),
          matching: find.byType(Text),
        ),
      );
      expect(textRect.center.dy, closeTo(lineCenter, 0.5), reason: id);

      if (id.startsWith('high')) {
        final pillRect = tester.getRect(
          find.descendant(
            of: inside(ProxyMultiplierBadge),
            matching: find.byType(DecoratedBox),
          ),
        );
        final glyphRect = tester.getRect(
          find.descendant(
            of: inside(ProxyMultiplierBadge),
            matching: find.byType(GlyphIcon),
          ),
        );
        expect(pillRect.center.dy, closeTo(lineCenter, 0.5), reason: id);
        expect(pillRect.height, lessThanOrEqualTo(20), reason: id);
        expect(glyphRect.center.dy, closeTo(pillRect.center.dy, 0.5));
        expect(
          glyphRect.left - pillRect.left,
          closeTo(pillRect.right - textRect.right, 0.5),
          reason: id,
        );
      }
    }
  });
}
