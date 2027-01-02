import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/test_profiles.dart';

JsonMap _failure(String key, String message) => {
  'item': key,
  'message': message,
  'data': {'kind': 'unavailable'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestState store;
  late ProviderContainer container;
  final script = Script(
    id: 7,
    label: 'Mine',
    url: 'https://a.test/a.js',
    lastUpdateTime: DateTime(2026),
  );
  final profile = Profile.normal(label: 'Sub', url: 'https://a.test/sub');

  useTemporaryAppPaths();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() async {
    store = await useTestHost();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
  });

  test('updateAll skips scripts and names what failed', () async {
    const ruleSet = ClashProvider(
      id: 3,
      label: 'Remote rule',
      url: 'https://a.test/rules.yaml',
      behavior: RuleProviderBehavior.domain,
    );
    const localRuleSet = ClashProvider(id: 4, label: 'Local rule');
    final module = MitmModule(
      id: 5,
      name: 'Remote module',
      url: 'https://a.test/mod.sgmodule',
      lastUpdateTime: DateTime(2026),
    );
    final iconSet = IconSet(
      id: 9,
      name: 'Remote icons',
      url: 'https://a.test/icons.json',
      lastUpdateTime: DateTime(2026),
    );
    await store.putScripts([script]);
    await store.putRuleSets([ruleSet, localRuleSet]);
    await store.putModules([module]);
    await store.putIconSets([iconSet]);

    final asked = <JsonMap>[];
    store.run.answers['resources.update_all'] = (_) =>
        throw StateError('resources.update_all must not be called');
    store.run.answers['resources.update'] = (params) {
      asked.add(params);
      if (params['kind'] == 'geo' && params['id'] == GeoResource.ASN.name) {
        throw const CoreMethodException(
          code: 'unavailable',
          message: 'one',
          details: {'kind': 'unavailable'},
        );
      }
      if (params['kind'] == 'icon_set' && params['id'] == iconSet.id) {
        throw const CoreMethodException(
          code: 'unavailable',
          message: 'three',
          details: {'kind': 'unavailable'},
        );
      }
      return null;
    };

    final failures = await container
        .read(resourcesActionProvider.notifier)
        .updateAll();

    expect(asked.where((item) => item['kind'] == 'script'), isEmpty);
    expect(
      asked,
      unorderedEquals([
        for (final geo in GeoResource.values) {'kind': 'geo', 'id': geo.name},
        {'kind': 'rule_set', 'id': ruleSet.id},
        {'kind': 'module', 'id': module.id},
        {'kind': 'icon_set', 'id': iconSet.id},
      ]),
    );

    final l10n = currentAppLocalizations;
    expect(
      [for (final failure in failures) (failure.label, failure.message)],
      [
        ('ASN', l10n.networkRequestFailed('one')),
        ('Remote icons', l10n.networkRequestFailed('three')),
      ],
    );
  });

  test('an update of every subscription tells once what failed', () async {
    store.run.answers['resources.update_profiles'] = (_) => [
      _failure(profile.updatingKey, 'refused'),
    ];
    final logs = <String>[];
    final previous = debugPrint;
    addTearDown(() => debugPrint = previous);
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');

    await container.read(profilesActionProvider.notifier).updateProfiles();

    expect(
      logs.where((line) => line.contains('banner: ')).single,
      allOf(contains('Sub'), contains('refused')),
    );
  });

  test('a change of URL says whether it held, and why it failed', () async {
    final l10n = currentAppLocalizations;
    Future<Object?> answered(String kind, [JsonMap data = const {}]) async {
      store.run.answers['resources.move'] = (params) {
        expect(params['item'], {'kind': 'script', 'id': script.id});
        throw CoreMethodException(
          code: kind,
          message: 'why',
          details: {'kind': kind, ...data},
        );
      };
      try {
        return await container
            .read(scriptsActionProvider.notifier)
            .changeUrl(script, 'https://b.test/b.js');
      } on Exception catch (error) {
        return userFacingErrorMessage(error, l10n);
      }
    }

    expect(await answered('conflict', {'state': 'superseded'}), isFalse);
    expect(await answered('timeout'), l10n.networkTimeoutError);
    expect(await answered('unavailable'), l10n.networkRequestFailed('why'));
    expect(
      await answered('unavailable', {'target': 'core'}),
      l10n.coreUnavailableTip,
    );
    store.run.answers.remove('resources.move');
    final moved = container
        .read(scriptsActionProvider.notifier)
        .changeUrl(script, 'https://b.test/b.js');
    expect(await moved, isTrue);
  });

  test('what the host updates outlives the Core', () async {
    container.listen(updatingKeysProvider, (_, _) {});
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    store.run.showUpdating({script.updatingKey});
    await pumpEventQueue();
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    expect(container.read(updatingKeysProvider), {script.updatingKey});
  });
}
