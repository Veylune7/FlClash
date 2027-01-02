import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/add.dart';
import 'package:fl_clash/views/profiles/aggregate.dart';
import 'package:fl_clash/views/web_dav/restore_sheet.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';
import '../helpers/test_profiles.dart';

class _RecordingAggregateNotifier extends AggregateProfilesNotifier {
  _RecordingAggregateNotifier(this.initial);

  final Map<int, AggregateProfileSpec> initial;
  List<AggregateSource>? savedSources;
  bool? savedEnablePrefix;
  bool? savedExcludeAdNodes;
  int clearedInlineFor = -1;

  @override
  Map<int, AggregateProfileSpec> build() => initial;

  @override
  Future<AggregateSaveResult> saveAggregate({
    int? editingProfileId,
    required String label,
    required List<AggregateSource> sources,
    required bool enablePrefix,
    required bool excludeAdNodes,
    required int? scriptId,
  }) async {
    savedSources = List<AggregateSource>.of(sources);
    savedEnablePrefix = enablePrefix;
    savedExcludeAdNodes = excludeAdNodes;
    return const AggregateSaveResult(
      profile: Profile(
        id: 10,
        type: ProfileType.file,
        label: 'Agg',
        autoUpdateDuration: defaultUpdateDuration,
      ),
    );
  }

  @override
  Future<void> clearMigrationInlineNodes(int profileId) async {
    clearedInlineFor = profileId;
  }
}

class _RecordingBackupAction extends BackupAction {
  final downloads = <(String, RestoreOption, bool)>[];

  @override
  Future<void> download(
    String name,
    RestoreOption option, {
    required bool Function() isCancelled,
    bool compatible = false,
  }) async {
    downloads.add((name, option, compatible));
  }
}

Profile _sub(int id, String label) => Profile(
  id: id,
  type: ProfileType.url,
  label: label,
  url: 'https://sub.example.com/$id',
  autoUpdateDuration: defaultUpdateDuration,
);

ProviderContainer _makeContainer(
  WidgetTester tester, {
  required List<Profile> profiles,
  required _RecordingAggregateNotifier aggNotifier,
  _RecordingBackupAction? backupAction,
}) {
  const size = Size(1200, 900);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(() => TestProfiles(profiles)),
      aggregateProfilesProvider.overrideWith(() => aggNotifier),
      scriptsProvider.overrideWith(TestScripts.new),
      if (backupAction != null)
        backupActionProvider.overrideWith(() => backupAction),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container.read(viewSizeProvider.notifier).update((_) => size);
  return container;
}

void main() {
  testWidgets('deleted source never resurrects on save, cancel, or re-add', (
    tester,
  ) async {
    final p1 = _sub(1, 'Alpha');
    final p2 = _sub(2, 'Beta');
    final agg = Profile(
      id: 10,
      type: ProfileType.file,
      label: 'MyAgg',
      autoUpdateDuration: defaultUpdateDuration,
    );
    final initialSpec = AggregateProfileSpec(
      profileId: 10,
      sources: const [
        AggregateSource(profileId: 1, tag: 'A'),
        AggregateSource(profileId: 2, tag: 'B'),
      ],
    );
    final notifier = _RecordingAggregateNotifier({10: initialSpec});
    final container = _makeContainer(
      tester,
      profiles: [p1, p2, agg],
      aggNotifier: notifier,
    );
    final l = currentAppLocalizations;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: AggregateProfileView(profileId: 10)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(l.kirz_aggregateRemoveSource).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('candidate_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.kirz_aggregateRemoveSource).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.save));
    await tester.pumpAndSettle();
    expect(notifier.savedSources, [const AggregateSource(profileId: 2, tag: 'B')]);

    notifier.savedSources = null;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () =>
                    Navigator.of(context).push<void>(
                      HostPageRoute(
                        builder: (_) =>
                            const AggregateProfileView(profileId: 10),
                      ),
                    ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.kirz_aggregateRemoveSource).first);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(AggregateProfileView))).pop();
    await tester.pumpAndSettle();
    expect(notifier.savedSources, isNull);
    expect(container.read(aggregateProfilesProvider)[10]?.sources, hasLength(2));
  });

  testWidgets('displays invalid source, inline migration notice, and report', (
    tester,
  ) async {
    final p1 = _sub(1, 'Alpha');
    final agg = Profile(
      id: 10,
      type: ProfileType.file,
      label: 'MyAgg',
      autoUpdateDuration: defaultUpdateDuration,
    );
    final spec = AggregateProfileSpec(
      profileId: 10,
      sources: const [AggregateSource(profileId: 1, tag: 'A')],
      invalidSources: const [
        AggregateInvalidSource(profileId: 9, tag: 'Old', label: 'DeletedSub'),
      ],
      excludeAdNodes: true,
      migrationInlineNodes: const ['N1 (Landing)'],
      lastReport: const AggregateMergeReport(
        totalProxies: 12,
        filteredAdCount: 3,
        brokenChainNodes: ['A Broken'],
        droppedDialerCount: 1,
        skippedProxyProviders: 2,
        retainedDnsPolicySources: ['A (Alpha)'],
        dnsPolicyConflictSources: ['+.corp.example.com: A (Alpha) vs B (Beta)'],
        privateDnsSources: ['A (Alpha)'],
        hostsSources: ['A (Alpha)'],
      ),
    );
    final notifier = _RecordingAggregateNotifier({10: spec});
    final container = _makeContainer(
      tester,
      profiles: [p1, agg],
      aggNotifier: notifier,
    );
    final l = currentAppLocalizations;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: AggregateProfileView(profileId: 10)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Old (DeletedSub)'), findsOneWidget);
    expect(find.textContaining('N1 (Landing)'), findsOneWidget);
    expect(find.text(l.kirz_aggregateOpenLandings), findsOneWidget);
    expect(find.text(l.kirz_aggregateReportFilteredAds), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('A Broken'), findsOneWidget);
    expect(find.text(l.kirz_aggregateReportPrivateDnsRetained), findsOneWidget);
    expect(find.text(l.kirz_aggregateReportPrivateDnsConflict), findsOneWidget);
    expect(
      find.text('+.corp.example.com: A (Alpha) vs B (Beta)'),
      findsOneWidget,
    );

    await tester.tap(find.text(l.kirz_aggregateDismissNotice));
    await tester.pumpAndSettle();
    expect(notifier.clearedInlineFor, 10);
  });

  testWidgets('add menu offers aggregate profile and restore sheet passes compatible', (
    tester,
  ) async {
    final notifier = _RecordingAggregateNotifier(const {});
    final backupAction = _RecordingBackupAction();
    final container = _makeContainer(
      tester,
      profiles: const [],
      aggNotifier: notifier,
      backupAction: backupAction,
    );
    final l = currentAppLocalizations;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: Center(
              child: AddProfileMenu(
                builder: (open) =>
                    FilledButton(onPressed: open, child: const Text('add')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();
    expect(find.text(l.kirz_aggregateAddMenu), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          child: HostScaffold(
            body: RestoreSheet(file: BackupFile(name: 'b.zip')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.kirz_aggregateRestoreCompatible));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.restore));
    await tester.pumpAndSettle();
    expect(find.text(l.kirz_aggregateRestoreCompatibleConfirm), findsOneWidget);
    await tester.tap(find.text(l.restore));
    await tester.pumpAndSettle();
    expect(backupAction.downloads, [('b.zip', RestoreOption.all, true)]);
  });
}
