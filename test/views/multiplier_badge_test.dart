import 'package:fl_clash/views/proxies/multiplier_badge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import '../helpers/test_app.dart';

void main() {
  group('parseProxyMultiplier & tier', () {
    test('reads a multiplier into its tier', () {
      final cases = <(String, double?, ProxyMultiplierTier?, bool)>[
        ('[Derlin]-[中转0.1x]香港·41', 0.1, ProxyMultiplierTier.mistBlue, true),
        ('[Derlin]-[中转0.2x]香港·42', 0.2, ProxyMultiplierTier.mistBlue, true),
        ('[Derlin]-[直连0.5x]香港·33', 0.5, ProxyMultiplierTier.cobaltBlue, true),
        ('香港 01 0.8倍', 0.8, ProxyMultiplierTier.cobaltBlue, true),
        ('[Derlin]-[中转1x]香港·10', 1.0, ProxyMultiplierTier.standard, false),
        ('香港 IEPL 1.0x', 1.0, ProxyMultiplierTier.standard, false),
        ('山海 | 香港 01 1.5x', 1.5, ProxyMultiplierTier.indigoPurple, true),
        ('专线 4.5x 香港', 4.5, ProxyMultiplierTier.indigoPurple, true),
        ('[Derlin]-[灵车专线2x]香港·50', 2.0, ProxyMultiplierTier.indigoPurple, true),
        ('专线 4x 香港', 4.0, ProxyMultiplierTier.indigoPurple, true),
        ('专线 5x 日本', 5.0, ProxyMultiplierTier.deepPurple, true),
        ('专线 8x 新加坡', 8.0, ProxyMultiplierTier.deepPurple, true),
        ('专线 9x 台湾', 9.0, ProxyMultiplierTier.deepPlum, true),
        ('专线 10x 韩国', 10.0, ProxyMultiplierTier.deepPlum, true),
        ('极速专线 12x 英国', 12.0, ProxyMultiplierTier.deepPlum, true),
        ('尊享 IPLC 25x 香港', 25.0, ProxyMultiplierTier.deepPlum, true),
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
        '',
      ];
      for (final name in noMultiplierNames) {
        expect(parseProxyMultiplier(name), isNull, reason: name);
      }
    });

    test('each tier has its color in both themes, capped past 8x', () {
      expect(
        resolveMultiplierColor(ProxyMultiplierTier.standard, Brightness.light),
        isNull,
      );
      expect(
        resolveMultiplierColor(ProxyMultiplierTier.standard, Brightness.dark),
        isNull,
      );

      final lightColors = [
        for (final tier in ProxyMultiplierTier.values)
          if (tier != ProxyMultiplierTier.standard)
            resolveMultiplierColor(tier, Brightness.light),
      ];
      final darkColors = [
        for (final tier in ProxyMultiplierTier.values)
          if (tier != ProxyMultiplierTier.standard)
            resolveMultiplierColor(tier, Brightness.dark),
      ];

      expect(lightColors.every((c) => c != null), isTrue);
      expect(darkColors.every((c) => c != null), isTrue);
      expect(lightColors.toSet().length, 5);
      expect(darkColors.toSet().length, 5);

      expect(
        parseProxyMultiplier('专线 15x 香港')!.tier,
        equals(parseProxyMultiplier('专线 9x 香港')!.tier),
      );
      expect(
        resolveMultiplierColor(
          parseProxyMultiplier('专线 15x 香港')!.tier,
          Brightness.light,
        ),
        equals(const Color(0xFF4E1D6E)),
      );
      expect(
        resolveMultiplierColor(
          parseProxyMultiplier('专线 15x 香港')!.tier,
          Brightness.dark,
        ),
        equals(const Color(0xFFCD86EA)),
      );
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

  testWidgets('the badge shows the multiplier in the color of its tier', (
    tester,
  ) async {
    await tester.pumpWidget(
      const TestApp(
        child: Column(
          children: [
            ProxyMultiplierBadge(multiplier: ProxyMultiplier(1.0)),
            ProxyMultiplierBadge(multiplier: ProxyMultiplier(0.5)),
            ProxyMultiplierBadge(multiplier: ProxyMultiplier(15.0)),
          ],
        ),
      ),
    );

    final brightness = tester.element(find.text('0.5x')).colorScheme.brightness;
    expect(find.text('1x'), findsNothing);
    expect(
      tester.widget<Text>(find.text('0.5x')).style?.color,
      resolveMultiplierColor(ProxyMultiplierTier.cobaltBlue, brightness),
    );
    expect(
      tester.widget<Text>(find.text('15x')).style?.color,
      resolveMultiplierColor(ProxyMultiplierTier.deepPlum, brightness),
    );
  });

  testWidgets('dot and label stay vertically centered and pinned to top-right', (
    tester,
  ) async {
    await tester.pumpWidget(
      const TestApp(
        child: SizedBox(
          width: 140,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: Text('很长的节点标题用于测试两行换行时倍率徽章固定在右上角', maxLines: 2),
                ),
              ),
              ProxyMultiplierBadge(multiplier: ProxyMultiplier(1.5), height: 20),
            ],
          ),
        ),
      ),
    );

    final badgeFinder = find.byType(ProxyMultiplierBadge);
    final rowFinder = find.descendant(of: badgeFinder, matching: find.byType(Row));
    final dotFinder = find.descendant(
      of: badgeFinder,
      matching: find.byType(DecoratedBox),
    );
    final textFinder = find.text('1.5x');

    final row = tester.widget<Row>(rowFinder);
    final text = tester.widget<Text>(textFinder);
    expect(row.crossAxisAlignment, CrossAxisAlignment.center);
    expect(text.style?.height, 1.0);
    expect(text.style?.leadingDistribution, TextLeadingDistribution.even);

    final dotCenterY = tester.getCenter(dotFinder).dy;
    final textCenterY = tester.getCenter(textFinder).dy;
    expect((dotCenterY - textCenterY).abs(), lessThanOrEqualTo(0.5));

    final badgeRect = tester.getRect(badgeFinder);
    final outerRowRect = tester.getRect(find.byType(Row).first);
    expect(badgeRect.top, closeTo(outerRowRect.top, 0.5));
    expect(badgeRect.height, closeTo(20, 0.5));
  });
}
