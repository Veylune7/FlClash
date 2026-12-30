import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/preferences.dart';
import '../helpers/test_profiles.dart';

class _NoopSetup extends SetupAction {
  @override
  void applyProfileDebounce({bool silence = false, bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late File sqlite;
  late db.Database store;
  late ProviderContainer container;
  late CoreMocks mocks;
  late HttpServer server;
  final requests = <String>[];
  final bodies = <String, String>{};
  final old = DateTime.utc(2000);

  String url(String key) => 'http://127.0.0.1:${server.port}/$key';

  setUpAll(() {
    loadAppLocalizations(const Locale('en'));
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash Fork',
      packageName: 'com.follow.clash.fork',
      version: '0.9.7',
      buildNumber: '1',
    );
  });

  setUp(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    await mockPreferences();
    home = await Directory.systemTemp.createTemp('flclash-script-lock-');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    final previous = db.database;
    sqlite = File('${home.path}/scripts.sqlite');
    store = db.database = db.Database.onFile(sqlite);
    addTearDown(() async {
      db.database = previous;
      await store.close();
    });
    mocks = coreMocks();
    when(() => mocks.api.updateGeo(any())).thenAnswer((_) async {});
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles(const [])),
        coreHandlerProvider.overrideWithValue(mocks.controller),
        setupActionProvider.overrideWith(_NoopSetup.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(patchClashConfigProvider, (_, _) {});
    container.listen(lockedScriptIdsProvider, (_, _) {});

    requests.clear();
    bodies
      ..clear()
      ..addAll({
        'locked': 'function main(config) { return { remote: "locked" }; }',
        'unlocked': 'function main(config) { return { remote: "unlocked" }; }',
      });
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final key = req.uri.pathSegments.single;
      requests.add(key);
      req.response.write(bodies[key] ?? '');
      await req.response.close();
    });
  });

  test('persists locked script ids across notifier reloads', () async {
    final notifier = container.read(lockedScriptIdsProvider.notifier);
    await notifier.setLocked(10, locked: true);
    expect(await notifier.isLocked(10), isTrue);

    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    reloaded.listen(lockedScriptIdsProvider, (_, _) {});
    expect(
      await reloaded.read(lockedScriptIdsProvider.notifier).ensureLoaded(),
      {10},
    );
  });

  test('updateAll and autoUpdate skip locked scripts', () async {
    final locked = Script(
      id: 1,
      label: 'concordScript',
      order: 0,
      url: url('locked'),
      lastUpdateTime: old,
    );
    final unlocked = Script(
      id: 2,
      label: 'normalScript',
      order: 1,
      url: url('unlocked'),
      lastUpdateTime: old,
    );
    await File(await locked.path).writeAsStringAtomically('local-locked');
    await File(await unlocked.path).writeAsStringAtomically('local-unlocked');
    await store.scriptsDao.setAll([locked, unlocked]);
    await container
        .read(lockedScriptIdsProvider.notifier)
        .setLocked(locked.id, locked: true);

    final resources = container.read(resourcesActionProvider.notifier);
    var skippedCount = 0;
    final failures = await resources.updateAll(
      onLockedScriptsSkipped: (count) => skippedCount = count,
    );
    expect(failures, isEmpty);
    expect(skippedCount, 1);
    expect(requests, ['unlocked']);
    expect(await File(await locked.path).readAsString(), 'local-locked');
    expect(
      await File(await unlocked.path).readAsString(),
      contains('remote: "unlocked"'),
    );

    requests.clear();
    final scriptsAction = container.read(scriptsActionProvider.notifier);
    expect(await scriptsAction.updateScript(locked), isFalse);
    expect(requests, isEmpty);
    expect(await scriptsAction.updateScript(locked, force: true), isTrue);
    expect(requests, ['locked']);

    requests.clear();
    await File(await locked.path).writeAsStringAtomically('local-locked');
    await store.scriptsDao.setAll([locked, unlocked.copyWith(lastUpdateTime: old)]);
    await resources.autoUpdate();
    expect(requests, ['unlocked']);
    expect(await File(await locked.path).readAsString(), 'local-locked');
  });

  test('updating an unlocked script preserves local customProxyConfigs', () async {
    final script = Script(
      id: 3,
      label: 'concordScript',
      order: 0,
      url: url('unlocked'),
      lastUpdateTime: old,
    );
    const localBody = '''
const customProxyConfigs = [
  { name: 'JP-Chain', 'dialer-proxy': 'HK-Entry' },
];

function main(config) {
  return config;
}
''';
    await File(await script.path).writeAsStringAtomically(localBody);
    await store.scriptsDao.setAll([script]);

    var preservedNotified = false;
    final saved = await container
        .read(scriptsActionProvider.notifier)
        .updateScript(
          script,
          onCustomProxyConfigsPreserved: () {
            preservedNotified = true;
          },
        );

    expect(saved, isTrue);
    expect(preservedNotified, isTrue);
    final updated = await File(await script.path).readAsString();
    expect(updated, contains("name: 'JP-Chain'"));
    expect(updated, contains('remote: "unlocked"'));
  });

  test('deleteScript removes its lock id from persistence', () async {
    final script = Script(
      id: 4,
      label: 'tempScript',
      order: 0,
      url: url('unlocked'),
      lastUpdateTime: old,
    );
    await File(await script.path).writeAsStringAtomically('local');
    await store.scriptsDao.setAll([script]);
    final lockNotifier = container.read(lockedScriptIdsProvider.notifier);
    await lockNotifier.setLocked(script.id, locked: true);
    expect(await lockNotifier.isLocked(script.id), isTrue);

    await container.read(scriptsActionProvider.notifier).deleteScript(script.id);
    expect(await lockNotifier.isLocked(script.id), isFalse);
    expect(await preferences.getLockedScriptIds(), isEmpty);
  });

  test('changeUrl respects script lock unless force is true', () async {
    final script = Script(
      id: 5,
      label: 'lockedScript',
      order: 0,
      url: url('locked'),
      lastUpdateTime: old,
    );
    await File(await script.path).writeAsStringAtomically('local-content');
    await store.scriptsDao.setAll([script]);
    await container
        .read(lockedScriptIdsProvider.notifier)
        .setLocked(script.id, locked: true);

    final scriptsAction = container.read(scriptsActionProvider.notifier);
    expect(await scriptsAction.changeUrl(script, url('unlocked')), isFalse);
    expect(requests, isEmpty);
    expect(await File(await script.path).readAsString(), 'local-content');

    expect(
      await scriptsAction.changeUrl(script, url('unlocked'), force: true),
      isTrue,
    );
    expect(requests, ['unlocked']);
    expect(
      await File(await script.path).readAsString(),
      contains('remote: "unlocked"'),
    );
  });

  test('locked script ids encode/parse and replaceAll for backup restore', () async {
    expect(encodeLockedScriptIds({9, 2, 5}), [2, 5, 9]);
    expect(parseLockedScriptIds([2, '5', 9.0, 'bad']), {2, 5, 9});
    expect(parseLockedScriptIds(null), isEmpty);

    final notifier = container.read(lockedScriptIdsProvider.notifier);
    await notifier.replaceAll({11, 22});
    expect(await notifier.currentLockedIds(), {11, 22});
    expect(await preferences.getLockedScriptIds(), {11, 22});
  });
}
