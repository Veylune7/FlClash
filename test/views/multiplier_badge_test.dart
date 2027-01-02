import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/multiplier_badge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

ProxyMultiplierColors _colors(double value, Brightness brightness) {
  return resolveMultiplierColors(
    ProxyMultiplier(value),
    ColorScheme.fromSeed(
      seedColor: const Color(0xFFF44847),
      brightness: brightness,
    ),
  )!;
}

void main() {
  group('parseProxyMultiplier & tier', () {
    test('sorts a multiplier into standard, regular or high', () {
      final cases = <(String, double?, ProxyMultiplierTier?, bool)>[
        ('公益 0x', 0.0, ProxyMultiplierTier.regular, true),
        ('[Derlin]-[中转0.1x]香港·41', 0.1, ProxyMultiplierTier.regular, true),
        ('香港 01 0.8倍', 0.8, ProxyMultiplierTier.regular, true),
        ('节点 0.994x', 0.994, ProxyMultiplierTier.regular, true),
        ('节点 0.999x', 0.999, ProxyMultiplierTier.standard, false),
        ('[Derlin]-[中转1x]香港·10', 1.0, ProxyMultiplierTier.standard, false),
        ('香港 IEPL 1.0x', 1.0, ProxyMultiplierTier.standard, false),
        ('节点 1.0005x', 1.0005, ProxyMultiplierTier.standard, false),
        ('节点 1.004x', 1.004, ProxyMultiplierTier.standard, false),
        ('节点 1.006x', 1.006, ProxyMultiplierTier.regular, true),
        ('山海 | 香港 01 1.5x', 1.5, ProxyMultiplierTier.regular, true),
        ('节点 ×2', 2.0, ProxyMultiplierTier.regular, true),
        ('节点 x0.5', 0.5, ProxyMultiplierTier.regular, true),
        ('节点 X1.5', 1.5, ProxyMultiplierTier.regular, true),
        ('专线 3x 日本', 3.0, ProxyMultiplierTier.regular, true),
        ('专线 3.5x 香港', 3.5, ProxyMultiplierTier.regular, true),
        ('专线 5x 日本', 5.0, ProxyMultiplierTier.regular, true),
        ('专线 8x 新加坡', 8.0, ProxyMultiplierTier.regular, true),
        ('专线 10x 韩国', 10.0, ProxyMultiplierTier.high, true),
        ('尊享 IPLC 25x 香港', 25.0, ProxyMultiplierTier.high, true),
        ('尊享 IPLC 100x 香港', 100.0, ProxyMultiplierTier.high, true),
        ('尊享 IPLC 150x 香港', 150.0, ProxyMultiplierTier.high, true),
        ('倍率150', 150.0, ProxyMultiplierTier.high, true),
        ('香港-2x', 2.0, ProxyMultiplierTier.regular, true),
        ('香港 |x25', 25.0, ProxyMultiplierTier.high, true),
        ('日本 |x5', 5.0, ProxyMultiplierTier.regular, true),
        ('新加坡 | x6', 6.0, ProxyMultiplierTier.regular, true),
        ('韩国 |x3', 3.0, ProxyMultiplierTier.regular, true),
        ('香港 x6', 6.0, ProxyMultiplierTier.regular, true),
        ('香港 |X25', 25.0, ProxyMultiplierTier.high, true),
        ('香港 |x0.5', 0.5, ProxyMultiplierTier.regular, true),
        ('香港 |x1', 1.0, ProxyMultiplierTier.standard, false),
      ];

      for (final (name, expectedValue, expectedTier, shouldDisplay) in cases) {
        final parsed = parseProxyMultiplier(name);
        expect(parsed?.value, expectedValue, reason: name);
        expect(parsed?.tier, expectedTier, reason: name);
        expect(parsed?.shouldDisplay, shouldDisplay, reason: name);
      }
    });

    test('rejects false positives and leaves node names untouched', () {
      const noMultiplierNames = [
        '[Derlin]-[中转]新加坡·38',
        '山海-香港-IEPL-01',
        'SOLO | 🇯🇵 日本 01',
        'aws-x25519-tokyo-01',
        '香港 01 [02]',
        '🇭🇰 自建-香港-CN2',
        '节点 1000x',
        '节点 x150',
        '节点 [150.5]',
        '香港 x86',
        'VPS x64',
        'Linux x86_64',
        '香港 X1',
        '日本 X01',
        '新加坡 X2',
        'IEPL-X1',
        '香港 [1.2]',
        '日本 (2.0)',
        '节假日 [12.25]',
        '香港 2倍速',
        '2倍速专线',
        'x86',
        'x64',
        'X1',
        'X01',
        'X2',
        '[1.2]',
        '(2.0)',
        '[12.25]',
        '2倍速',
        '节点 01x',
        'Wave6 香港',
        '香港 Wave6',
        '香港 |x150',
        'Linux | x86_64',
        '',
      ];
      for (final name in noMultiplierNames) {
        expect(parseProxyMultiplier(name), isNull, reason: name);
        expect(stripProxyMultiplier(name), name, reason: name);
        final resolved = proxyTitleOf(name);
        expect(resolved.badge, isNull, reason: name);
        expect(resolved.title, name, reason: name);
      }
      expect(parseProxyMultiplier('节点 ×100')?.value, 100);
      expect(parseProxyMultiplier('节点 x99.5')?.value, 99.5);
      expect(parseProxyMultiplier('节点 999x')?.value, 999);
    });

    test('labels keep two decimals and never collapse a tiny rate to 0x', () {
      expect(const ProxyMultiplier(0).label, '0x');
      expect(const ProxyMultiplier(0.1).label, '0.1x');
      expect(const ProxyMultiplier(0.994).label, '0.99x');
      expect(const ProxyMultiplier(1.006).label, '1.01x');
      expect(const ProxyMultiplier(1.5).label, '1.5x');
      expect(const ProxyMultiplier(2).label, '2x');
      expect(const ProxyMultiplier(0.001).label, '0.001x');
      expect(const ProxyMultiplier(0.999).shouldDisplay, isFalse);
      expect(const ProxyMultiplier(1.004).shouldDisplay, isFalse);
    });

    test('equality and hashCode satisfy the Object contract', () {
      const a = ProxyMultiplier(1.0);
      const b = ProxyMultiplier(1.0 + 0.7e-6);
      const c = ProxyMultiplier(1.0 + 1.4e-6);
      expect(a == b, isFalse);
      expect(b == c, isFalse);
      expect(a == c, isFalse);

      const left = ProxyMultiplier(1.0049996);
      const right = ProxyMultiplier(1.0050002);
      expect(left == right, isFalse);

      const posZero = ProxyMultiplier(0.0);
      const negZero = ProxyMultiplier(-0.0);
      expect(posZero, equals(negZero));
      expect(posZero.hashCode, equals(negZero.hashCode));

      const intTwo = ProxyMultiplier(2);
      const doubleTwo = ProxyMultiplier(2.0);
      expect(intTwo, equals(doubleTwo));
      expect(intTwo.hashCode, equals(doubleTwo.hashCode));

      final nanA = ProxyMultiplier(double.parse('NaN'));
      final nanB = ProxyMultiplier(double.parse('NaN'));
      expect(identical(nanA, nanB), isFalse);
      expect(nanA, equals(nanB));
      expect(nanA.hashCode, equals(nanB.hashCode));
      final nanSet = <ProxyMultiplier>{};
      expect(nanSet.add(nanA), isTrue);
      expect(nanSet.add(nanB), isFalse);
      expect(nanSet, hasLength(1));
      expect(nanSet, contains(nanA));
      expect(nanSet, contains(nanB));

      const inf = ProxyMultiplier(double.infinity);
      const negInf = ProxyMultiplier(double.negativeInfinity);
      expect(inf.hashCode, isA<int>());
      expect(negInf.hashCode, isA<int>());
      expect(inf == negInf, isFalse);
    });

    test('each visible tier uses the owner-chosen colors', () {
      const light = [
        (0.0, Color(0xFF2B8AE2)),
        (0.99, Color(0xFF2B8AE2)),
        (1.5, Color(0xFFEAB823)),
        (3.0, Color(0xFFEAB823)),
        (3.5, Color(0xFFF29F18)),
        (5.0, Color(0xFFF29F18)),
        (8.0, Color(0xFFF27B1A)),
        (10.0, Color(0xFFEF533B)),
        (150.0, Color(0xFFEF533B)),
      ];
      for (final (value, base) in light) {
        final colors = _colors(value, Brightness.light);
        expect(colors.fill, base.withValues(alpha: 0.82), reason: '$value');
        expect(colors.foreground, const Color(0xFFFFFFFF), reason: '$value');
        expect(
          colors.border,
          const Color(0xFFFFFFFF).withValues(alpha: 0.3),
          reason: '$value',
        );
        expect(colors.shadow, base.withValues(alpha: 0.12), reason: '$value');
      }

      const dark = [
        (0.0, Color(0xFF2B8AE2), 0.24, 0.35, Color(0xFF7CC4FF)),
        (3.0, Color(0xFFF2C430), 0.24, 0.35, Color(0xFFFFE066)),
        (3.5, Color(0xFFF5AD27), 0.24, 0.35, Color(0xFFFFC266)),
        (8.0, Color(0xFFF5891F), 0.24, 0.35, Color(0xFFFF9A66)),
        (10.0, Color(0xFFF15A42), 0.26, 0.38, Color(0xFFFF7A66)),
        (150.0, Color(0xFFF15A42), 0.26, 0.38, Color(0xFFFF7A66)),
      ];
      for (final (value, fill, fillAlpha, borderAlpha, text) in dark) {
        final colors = _colors(value, Brightness.dark);
        expect(
          colors.fill,
          fill.withValues(alpha: fillAlpha),
          reason: '$value',
        );
        expect(colors.foreground, text, reason: '$value');
        expect(
          colors.border,
          fill.withValues(alpha: borderAlpha),
          reason: '$value',
        );
      }

      for (final hidden in [0.999, 1.0, 1.004, -1.0, double.nan]) {
        expect(
          resolveMultiplierColors(
            ProxyMultiplier(hidden),
            ColorScheme.fromSeed(seedColor: const Color(0xFFF44847)),
          ),
          isNull,
          reason: '$hidden',
        );
      }
    });
  });

  test(
    'the title drops only displayed multipliers and what set them apart',
    () {
      const cases = {
        '[Derlin]-[中转0.1x]香港·41': '[Derlin]-[中转]香港·41',
        '🇭🇰 山海-香港-IEPL-01 0.5x': '🇭🇰 山海-香港-IEPL-01',
        '[山海] 香港·IEPL·01 [2x]': '[山海] 香港·IEPL·01',
        '山海 | 日本 02 · 倍率1.5x': '山海 | 日本 02',
        '香港-2x': '香港',
        '公益 0x': '公益',
        '🇺🇸 美国-IPLC-01 12x': '🇺🇸 美国-IPLC-01',
        '香港 |x25': '香港',
        '日本 |x5': '日本',
        '新加坡 | x6': '新加坡',
        '韩国 |x3': '韩国',
        '香港 x6': '香港',
        '香港 |X25': '香港',
        '香港 |x0.5': '香港',
        '2x': '2x',
      };
      cases.forEach((name, title) {
        expect(stripProxyMultiplier(name), title, reason: name);
        expect(proxyTitleOf(name).title, title, reason: name);
      });
    },
  );

  test('a standard multiplier gets no badge and keeps its title intact', () {
    for (final name in [
      '香港 01 1x',
      '香港 01 0.999x',
      '香港 01 1.0005x',
      '香港 01 1.004x',
      '香港 |x1',
    ]) {
      final resolved = proxyTitleOf(name);
      expect(resolved.badge, isNull, reason: name);
      expect(resolved.title, name, reason: name);
      expect(stripProxyMultiplier(name), name, reason: name);
    }
    expect(proxyTitleOf('香港 01 2x').badge, const ProxyMultiplier(2));
    expect(proxyTitleOf('香港 01 0x').badge, const ProxyMultiplier(0));
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'draws each visible tier as a pill in ${brightness.name} mode',
      (tester) async {
        final theme = ThemeData(brightness: brightness);
        final isDark = brightness == Brightness.dark;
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
                  key: ValueKey('0.999x'),
                  multiplier: ProxyMultiplier(0.999),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('1.004x'),
                  multiplier: ProxyMultiplier(1.004),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('nan'),
                  multiplier: ProxyMultiplier(double.nan),
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('neg'),
                  multiplier: ProxyMultiplier(-2),
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('0x'),
                  multiplier: ProxyMultiplier(0),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('0.99x'),
                  multiplier: ProxyMultiplier(0.994),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('3x'),
                  multiplier: ProxyMultiplier(3),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('3.5x'),
                  multiplier: ProxyMultiplier(3.5),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('8x'),
                  multiplier: ProxyMultiplier(8),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('10x'),
                  multiplier: ProxyMultiplier(10),
                  height: 20,
                ),
                ProxyMultiplierBadge(
                  key: ValueKey('150x'),
                  multiplier: ProxyMultiplier(150),
                  height: 20,
                ),
              ],
            ),
          ),
        );

        Finder inside(String key, Type type) => find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(type),
        );

        for (final hiddenKey in ['1x', '0.999x', '1.004x', 'nan', 'neg']) {
          expect(inside(hiddenKey, Text), findsNothing, reason: hiddenKey);
          expect(
            tester.getSize(find.byKey(ValueKey(hiddenKey))),
            Size.zero,
            reason: hiddenKey,
          );
        }

        final visibleSpecs = <(String, String, String, Color, Color, Color)>[
          (
            '0x',
            '0x',
            '倍率 0x',
            isDark
                ? const Color(0xFF2B8AE2).withValues(alpha: 0.24)
                : const Color(0xFF2B8AE2).withValues(alpha: 0.82),
            isDark
                ? const Color(0xFF2B8AE2).withValues(alpha: 0.35)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.3),
            isDark ? const Color(0xFF7CC4FF) : const Color(0xFFFFFFFF),
          ),
          (
            '0.99x',
            '0.99x',
            '倍率 0.99x',
            isDark
                ? const Color(0xFF2B8AE2).withValues(alpha: 0.24)
                : const Color(0xFF2B8AE2).withValues(alpha: 0.82),
            isDark
                ? const Color(0xFF2B8AE2).withValues(alpha: 0.35)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.3),
            isDark ? const Color(0xFF7CC4FF) : const Color(0xFFFFFFFF),
          ),
          (
            '3x',
            '3x',
            '倍率 3x',
            isDark
                ? const Color(0xFFF2C430).withValues(alpha: 0.24)
                : const Color(0xFFEAB823).withValues(alpha: 0.82),
            isDark
                ? const Color(0xFFF2C430).withValues(alpha: 0.35)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.3),
            isDark ? const Color(0xFFFFE066) : const Color(0xFFFFFFFF),
          ),
          (
            '3.5x',
            '3.5x',
            '倍率 3.5x',
            isDark
                ? const Color(0xFFF5AD27).withValues(alpha: 0.24)
                : const Color(0xFFF29F18).withValues(alpha: 0.82),
            isDark
                ? const Color(0xFFF5AD27).withValues(alpha: 0.35)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.3),
            isDark ? const Color(0xFFFFC266) : const Color(0xFFFFFFFF),
          ),
          (
            '8x',
            '8x',
            '倍率 8x',
            isDark
                ? const Color(0xFFF5891F).withValues(alpha: 0.24)
                : const Color(0xFFF27B1A).withValues(alpha: 0.82),
            isDark
                ? const Color(0xFFF5891F).withValues(alpha: 0.35)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.3),
            isDark ? const Color(0xFFFF9A66) : const Color(0xFFFFFFFF),
          ),
          (
            '10x',
            '10x',
            '高倍率 10x',
            isDark
                ? const Color(0xFFF15A42).withValues(alpha: 0.26)
                : const Color(0xFFEF533B).withValues(alpha: 0.82),
            isDark
                ? const Color(0xFFF15A42).withValues(alpha: 0.38)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.3),
            isDark ? const Color(0xFFFF7A66) : const Color(0xFFFFFFFF),
          ),
          (
            '150x',
            '150x',
            '高倍率 150x',
            isDark
                ? const Color(0xFFF15A42).withValues(alpha: 0.26)
                : const Color(0xFFEF533B).withValues(alpha: 0.82),
            isDark
                ? const Color(0xFFF15A42).withValues(alpha: 0.38)
                : const Color(0xFFFFFFFF).withValues(alpha: 0.3),
            isDark ? const Color(0xFFFF7A66) : const Color(0xFFFFFFFF),
          ),
        ];
        for (final (
              key,
              expectedLabel,
              expectedSemantics,
              expectedFill,
              expectedBorder,
              expectedForeground,
            )
            in visibleSpecs) {
          final text = tester.widget<Text>(inside(key, Text));
          expect(text.data, expectedLabel, reason: key);
          expect(text.style?.color, expectedForeground, reason: key);
          expect(text.style?.fontSize, 11, reason: key);
          expect(text.style?.fontWeight, FontWeight.w700, reason: key);
          expect(
            text.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
            reason: key,
          );
          expect(text.maxLines, 1, reason: key);
          expect(text.softWrap, isFalse, reason: key);
          expect(text.semanticsLabel, expectedSemantics, reason: key);

          final box = tester.widget<DecoratedBox>(inside(key, DecoratedBox));
          final decoration = box.decoration as ShapeDecoration;
          expect(decoration.color, expectedFill, reason: key);
          expect(
            decoration.shape,
            isA<RoundedSuperellipseBorder>(),
            reason: key,
          );
          final shape = decoration.shape as RoundedSuperellipseBorder;
          expect(shape.side.color, expectedBorder, reason: key);
          expect(shape.side.width, 0.5, reason: key);
          expect(inside(key, GlyphIcon), findsNothing, reason: key);

          final pill = tester.getSize(inside(key, DecoratedBox));
          expect(pill.height, badgeHeight, reason: key);
          final padding = tester.widget<Padding>(inside(key, Padding));
          expect(
            padding.padding,
            const EdgeInsets.symmetric(horizontal: 6),
            reason: key,
          );
        }
      },
    );
  }

  testWidgets('the pill sits on the first title line and is never squeezed', (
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
                row('low', 0.5, selected: false),
                row('low-selected', 0.5, selected: true),
                row('high', 25.0, selected: false),
                row('high-selected', 25.0, selected: true),
              ],
            ),
          ),
        ),
      ),
    );

    const ids = ['low', 'low-selected', 'high', 'high-selected'];
    for (final id in ids) {
      final rowFinder = find.byKey(ValueKey(id));
      Finder inside(Type type) {
        return find.descendant(of: rowFinder, matching: find.byType(type));
      }

      final rowRect = tester.getRect(rowFinder);
      final titleRect = tester.getRect(find.byKey(ValueKey('$id-title')));
      final badgeRect = tester.getRect(inside(ProxyMultiplierBadge));
      final pillRect = tester.getRect(
        find.descendant(
          of: inside(ProxyMultiplierBadge),
          matching: find.byType(DecoratedBox),
        ),
      );
      final textRect = tester.getRect(
        find.descendant(
          of: inside(ProxyMultiplierBadge),
          matching: find.byType(Text),
        ),
      );

      expect(badgeRect.width, greaterThan(0), reason: id);
      expect(badgeRect.right, closeTo(rowRect.right, 0.5), reason: id);
      expect(titleRect.right, lessThanOrEqualTo(badgeRect.left), reason: id);
      expect(pillRect.top, closeTo(titleRect.top, 0.5), reason: id);
      expect(pillRect.height, badgeHeight, reason: id);
      expect(textRect.width, greaterThan(0), reason: id);
      expect(pillRect.width, greaterThan(textRect.width), reason: id);
      if (id.endsWith('selected')) {
        final markRect = tester.getRect(inside(SelectionBadge));
        expect(titleRect.right, lessThanOrEqualTo(markRect.left), reason: id);
        expect(markRect.right, lessThanOrEqualTo(badgeRect.left), reason: id);
      }
    }
  });
}
