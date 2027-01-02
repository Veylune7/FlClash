import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../core/api/fake_channel.dart';
import '../helpers/app_paths.dart';
import '../helpers/test_profiles.dart';

class _SeededAggregateNotifier extends AggregateProfilesNotifier {
  _SeededAggregateNotifier(this.initial);

  final Map<int, AggregateProfileSpec> initial;
  final rebuiltIds = <int>[];
  AggregateMergeOutcome? nextOutcome;

  @override
  Map<int, AggregateProfileSpec> build() => initial;

  @override
  Future<AggregateMergeOutcome?> rebuildAggregate(
    int profileId, {
    bool silent = false,
  }) async {
    rebuiltIds.add(profileId);
    return nextOutcome;
  }
}

Profile _urlProfile(int id, String label, DateTime updatedAt) => Profile(
  id: id,
  type: ProfileType.url,
  label: label,
  url: 'https://sub.example.com/$id',
  lastUpdateDate: updatedAt,
  autoUpdateDuration: defaultUpdateDuration,
);

void main() {
  test('formats tag, source, and sanitized merge error messages', () {
    final l = currentAppLocalizations;
    for (final issue in AggregateTagIssue.values) {
      expect(formatAggregateTagIssue(issue, l), isNotEmpty);
    }
    for (final issue in AggregateSourceIssue.values) {
      expect(formatAggregateSourceIssue(issue, l), isNotEmpty);
    }
    expect(
      formatAggregateMergeError(
        const AggregateMergeReport(
          filteredAdCount: 4,
          lastError: 'all_nodes_filtered',
        ),
        l,
      ),
      contains('4'),
    );
    expect(
      formatAggregateMergeError(
        const AggregateMergeReport(lastError: 'dialer_loop: A, B'),
        l,
      ),
      contains('A, B'),
    );
    expect(
      formatAggregateMergeError(
        const AggregateMergeReport(
          lastError: 'password: "secret-pw" https://a.test/?token=tok',
        ),
        l,
      ),
      isNot(anyOf(contains('secret-pw'), contains('tok'))),
    );
  });

  test('saveAggregate rejects invalid inputs without touching profiles', () async {
    final t0 = DateTime.utc(2027, 1, 1);
    final profiles = [
      _urlProfile(1, 'Sub1', t0),
      Profile(
        id: 2,
        type: ProfileType.custom,
        label: 'Custom',
        autoUpdateDuration: defaultUpdateDuration,
      ),
      Profile(
        id: 10,
        type: ProfileType.file,
        label: 'Agg',
        autoUpdateDuration: defaultUpdateDuration,
      ),
    ];
    final notifier = _SeededAggregateNotifier({
      10: const AggregateProfileSpec(
        profileId: 10,
        sources: [AggregateSource(profileId: 1, tag: 'S1')],
      ),
    });
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles(profiles)),
        aggregateProfilesProvider.overrideWith(() => notifier),
      ],
    );
    addTearDown(container.dispose);

    final emptyName = await notifier.saveAggregate(
      label: '   ',
      sources: const [AggregateSource(profileId: 1, tag: 'S1')],
      enablePrefix: true,
      excludeAdNodes: false,
      scriptId: null,
    );
    expect(emptyName.succeeded, isFalse);

    final selfRef = await notifier.saveAggregate(
      editingProfileId: 10,
      label: 'Agg',
      sources: const [AggregateSource(profileId: 10, tag: 'S1')],
      enablePrefix: true,
      excludeAdNodes: false,
      scriptId: null,
    );
    expect(selfRef.succeeded, isFalse);

    final customSrc = await notifier.saveAggregate(
      label: 'NewAgg',
      sources: const [AggregateSource(profileId: 2, tag: 'S1')],
      enablePrefix: true,
      excludeAdNodes: false,
      scriptId: null,
    );
    expect(customSrc.succeeded, isFalse);

    final badTag = await notifier.saveAggregate(
      label: 'NewAgg',
      sources: const [AggregateSource(profileId: 1, tag: '2x')],
      enablePrefix: true,
      excludeAdNodes: false,
      scriptId: null,
    );
    expect(badTag.succeeded, isFalse);

    expect(notifier.aggregatesUsingSource(1).map((p) => p.id), [10]);
  });

  test('onProfilesChanged debounces concurrent source updates into one rebuild', () async {
    final t0 = DateTime.utc(2027, 1, 1);
    final t1 = DateTime.utc(2027, 1, 2);
    final p1 = _urlProfile(1, 'Sub1', t0);
    final p2 = _urlProfile(2, 'Sub2', t0);
    final agg = Profile(
      id: 10,
      type: ProfileType.file,
      label: 'Agg',
      lastUpdateDate: t0,
      autoUpdateDuration: defaultUpdateDuration,
    );
    final notifier = _SeededAggregateNotifier({
      10: const AggregateProfileSpec(
        profileId: 10,
        sources: [
          AggregateSource(profileId: 1, tag: 'S1'),
          AggregateSource(profileId: 2, tag: 'S2'),
        ],
      ),
    });
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([p1, p2, agg])),
        aggregateProfilesProvider.overrideWith(() => notifier),
      ],
    );
    addTearDown(container.dispose);
    container.read(aggregateProfilesProvider);

    notifier.onProfilesChanged([p1, p2, agg], [p1, p2, agg]);
    notifier.onProfilesChanged(
      [p1, p2, agg],
      [p1.copyWith(lastUpdateDate: t1), p2, agg],
    );
    notifier.onProfilesChanged(
      [p1.copyWith(lastUpdateDate: t1), p2, agg],
      [
        p1.copyWith(lastUpdateDate: t1),
        p2.copyWith(lastUpdateDate: t1),
        agg,
      ],
    );
    await Future<void>.delayed(const Duration(milliseconds: 650));

    expect(notifier.rebuiltIds, [10]);
  });

  test(
    'removing a source on save drops its nodes and persists across reload',
    () async {
      final root = Directory.systemTemp.createTempSync('agg_persist_test');
      addTearDown(() => root.deleteSync(recursive: true));
      await useAppPaths(root);

      final t0 = DateTime.utc(2027, 1, 1);
      final p1 = _urlProfile(1, 'Alpha', t0);
      final p2 = _urlProfile(2, 'MockM', t0);
      final agg = Profile(
        id: 10,
        type: ProfileType.file,
        label: 'Agg',
        lastUpdateDate: t0,
        autoUpdateDuration: defaultUpdateDuration,
      );
      final f1 = await p1.file;
      await f1.parent.create(recursive: true);
      await f1.writeAsString(
        writeYaml({
          'proxies': [
            {
              'name': 'HK 01',
              'type': 'ss',
              'server': 'a.example.com',
              'port': 443,
            },
          ],
        }),
      );
      final f2 = await p2.file;
      await f2.writeAsString(
        writeYaml({
          'proxies': [
            {
              'name': 'JP 01',
              'type': 'ss',
              'server': 'm.example.com',
              'port': 443,
            },
          ],
        }),
      );

      final specs = <String, String>{
        '10': const AggregateProfileSpec(
          profileId: 10,
          sources: [
            AggregateSource(profileId: 1, tag: 'A'),
            AggregateSource(profileId: 2, tag: 'M'),
          ],
        ).toJsonString(),
      };
      final yamls = <int, String>{};
      var rev = 6;
      final hello = json.decode(
        File('services/host/tests/wire/hello.json').readAsStringSync(),
      );
      final first = json.decode(
        File('services/host/tests/wire/first.json').readAsStringSync(),
      ) as JsonMap;

      Future<AppHost> openFakeHost() async {
        final channel = FakeFrameChannel();
        channel.sentListener = (message) async {
          final id = message['id'];
          if (id == null) return;
          switch (message['method']) {
            case 'host.hello':
              channel.answer(id, hello);
            case 'state.watch':
              final topics = Map<String, Object?>.from(
                first['topics']! as Map,
              );
              topics['aggregate_profiles'] = Map<String, String>.of(specs);
              channel.answer(id, {
                'sub': 1,
                'snapshot': {'rev': rev, 'topics': topics},
              });
            case 'aggregates.save':
              final params = message['params']! as JsonMap;
              final profileId = params['profile_id']! as int;
              final file = params['file'] as String?;
              if (file != null) {
                final staged = File(p.join(await appPath.homeDirPath, file));
                yamls[profileId] = await staged.readAsString();
              }
              specs['$profileId'] = params['spec']! as String;
              rev++;
              channel.event(1, [
                {
                  'rev': rev,
                  'topics': {
                    'aggregate_profiles': Map<String, String>.of(specs),
                  },
                },
              ]);
              channel.answer(id, {'rev': rev, 'result': true});
            default:
              channel.answer(id, {'rev': rev, 'result': null});
          }
        };
        final opened = AppHost(channel, version: 'test');
        host = opened;
        addTearDown(() {
          if (identical(host, opened)) host = null;
        });
        await opened.open();
        return opened;
      }

      await openFakeHost();
      final container1 = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([p1, p2, agg])),
        ],
      );
      addTearDown(container1.dispose);
      expect(
        container1.read(aggregateProfilesProvider)[10]?.sourceIds,
        {1, 2},
      );

      final result = await container1
          .read(aggregateProfilesProvider.notifier)
          .saveAggregate(
            editingProfileId: 10,
            label: 'Agg',
            sources: const [AggregateSource(profileId: 1, tag: 'A')],
            enablePrefix: true,
            excludeAdNodes: false,
            scriptId: null,
          );
      expect(result.succeeded, isTrue);
      expect(yamls[10], contains('A HK 01'));
      expect(yamls[10], isNot(contains('M JP 01')));
      expect(container1.read(aggregateProfilesProvider)[10]?.sourceIds, {1});

      container1.dispose();
      await openFakeHost();
      final container2 = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([p1, p2, agg])),
        ],
      );
      addTearDown(container2.dispose);
      expect(container2.read(aggregateProfilesProvider)[10]?.sourceIds, {1});
    },
  );
}
