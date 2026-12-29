import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/function.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/models/speed_test.dart';

class SpeedTestStore {
  SpeedTestStore._();

  static final instance = SpeedTestStore._();
  final _serial = SerialTaskScheduler();

  Future<SpeedTestData> _readRaw() async {
    try {
      final path = await appPath.speedTestDataPath;
      final file = File(path);
      if (!await file.exists()) {
        return const SpeedTestData();
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return const SpeedTestData();
      }
      final data = SpeedTestData.fromJson(Map<String, Object?>.from(decoded));
      return SpeedTestData(
        settings: data.settings,
        records: pruneSpeedTestRecords(data.records),
      );
    } catch (_) {
      return const SpeedTestData();
    }
  }

  Future<void> _writeRaw(SpeedTestData data) async {
    final path = await appPath.speedTestDataPath;
    final file = File(path);
    await file.parent.create(recursive: true);
    final temp = File('$path.tmp');
    await temp.writeAsString(jsonEncode(data.toJson()));
    await temp.rename(path);
  }

  Future<SpeedTestData> load() => _serial.run(_readRaw);

  Future<SpeedTestData> saveSettings(SpeedTestSettings settings) =>
      _serial.run(() async {
        final current = await _readRaw();
        final next = SpeedTestData(
          settings: settings,
          records: current.records,
        );
        await _writeRaw(next);
        return next;
      });

  Future<SpeedTestData> addRecord(SpeedTestRecord record) =>
      _serial.run(() async {
        final current = await _readRaw();
        final next = SpeedTestData(
          settings: current.settings,
          records: pruneSpeedTestRecords([record, ...current.records]),
        );
        await _writeRaw(next);
        return next;
      });

  Future<SpeedTestData> clearRecords() => _serial.run(() async {
    final current = await _readRaw();
    final next = SpeedTestData(settings: current.settings);
    await _writeRaw(next);
    return next;
  });
}

final speedTestStore = SpeedTestStore.instance;
