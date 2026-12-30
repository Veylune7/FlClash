import 'package:fl_clash/models/speed_test.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('speed test models, gauge math, billing and 14-day pruning', () {
    expect(SpeedTestProvider.values.map((p) => p.id), [
      'cloudflare',
      'apple',
      'speedtest',
    ]);
    expect(speedTestDurations, [5, 10, 15, 20]);
    expect(speedTestStreamOptions, [1, 4, 8]);
    expect(SpeedTestFuse.values, [
      SpeedTestFuse.mb500,
      SpeedTestFuse.gb1,
      SpeedTestFuse.gb2,
    ]);
    expect(
      defaultSpeedTestFuseFor(isHighMultiplier: false),
      SpeedTestFuse.mb500,
    );
    expect(
      defaultSpeedTestFuseFor(isHighMultiplier: true),
      SpeedTestFuse.mb500,
    );
    expect(SpeedTestFuse.parse('mb50'), SpeedTestFuse.mb500);
    expect(SpeedTestFuse.parse('mb200'), SpeedTestFuse.mb500);
    expect(SpeedTestFuse.parse('gb2'), SpeedTestFuse.gb2);
    expect(
      formatTransferBytes(billedTrafficBytes(25 * 1024 * 1024, 25)),
      '625 MB',
    );
    expect(
      formatTransferBytes(billedTrafficBytes(SpeedTestFuse.mb500.bytes, 25)),
      '12.21 GB',
    );

    expect(speedGaugeFraction(0), 0);
    expect(speedGaugeFraction(100), closeTo(0.5, 0.001));
    expect(speedGaugeFraction(1500), 1);
    expect(formatSpeedValue(1250), '1.25');
    expect(formatSpeedUnit(1250), 'Gbps');
    expect(formatSpeedMbps(84.2), '84.2 Mbps');

    expect(
      validateCustomSpeedTestUrl('https://speed.cloudflare.com/__down?bytes=1'),
      isNull,
    );
    expect(validateCustomSpeedTestUrl('http://example.com/a'), isNotNull);
    expect(validateCustomSpeedTestUrl('https://u:p@example.com/a'), isNotNull);
    expect(validateCustomSpeedTestUrl('https://127.0.0.1/a'), isNotNull);
    expect(validateCustomSpeedTestUrl('https://192.168.1.1/a'), isNotNull);
    expect(
      validateCustomSpeedTestUrl('https://169.254.169.254/latest/meta-data'),
      isNotNull,
    );
    expect(validateCustomSpeedTestUrl('https://localhost/a'), isNotNull);
    expect(validateCustomSpeedTestUrl('https://[::1]/a'), isNotNull);

    final now = DateTime(2026, 12, 29);
    final fresh = SpeedTestRecord(
      time: now.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
      proxy: 'HK-01',
      provider: SpeedTestProvider.cloudflare,
      downloadMbps: 120,
      uploadMbps: 40,
    );
    final stale = SpeedTestRecord(
      time: now.subtract(const Duration(days: 20)).millisecondsSinceEpoch,
      proxy: 'OLD',
      provider: SpeedTestProvider.apple,
      downloadMbps: 10,
    );
    final pruned = pruneSpeedTestRecords([stale, fresh], now: now);
    expect(pruned.map((r) => r.proxy), ['HK-01']);

    const settings = SpeedTestSettings(
      provider: SpeedTestProvider.speedtest,
      durationSec: 15,
      streams: 8,
      fuse: SpeedTestFuse.gb2,
      includeUpload: false,
      pinnedServer: SpeedTestServerNode(
        host: 'speed.tokyo.jp:8080',
        name: 'Tokyo',
        cc: 'JP',
        sponsor: 'ISP',
      ),
    );
    final roundTrip = SpeedTestSettings.fromJson(settings.toJson());
    expect(roundTrip.provider, SpeedTestProvider.speedtest);
    expect(roundTrip.durationSec, 15);
    expect(roundTrip.streams, 8);
    expect(roundTrip.fuse, SpeedTestFuse.gb2);
    expect(roundTrip.includeUpload, isFalse);
    expect(roundTrip.pinnedServer?.displayLabel, 'ISP · Tokyo (JP)');
  });
}
