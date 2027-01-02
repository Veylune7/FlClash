import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
