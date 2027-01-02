import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/staged_file.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/aggregates.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/remembered.dart';
import 'package:fl_clash/ui/ui.dart' show BannerLevel;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final aggregateProfilesProvider =
    NotifierProvider<AggregateProfilesNotifier, Map<int, AggregateProfileSpec>>(
      AggregateProfilesNotifier.new,
    );

@immutable
class AggregateSaveResult {
  final Profile? profile;
  final AggregateMergeOutcome? outcome;
  final String? error;

  const AggregateSaveResult({this.profile, this.outcome, this.error});

  bool get succeeded => profile != null && error == null;
}

@immutable
class AggregateSyncResult {
  final AggregateMergeOutcome? outcome;
  final List<String> syncErrors;
  final String? error;

  const AggregateSyncResult({
    this.outcome,
    this.syncErrors = const [],
    this.error,
  });

  bool get succeeded => error == null && syncErrors.isEmpty;
}

typedef _MergeTaskArgs = ({
  List<AggregateSourceInput> inputs,
  bool enablePrefix,
  bool excludeAdNodes,
  AggregateProfileSpec? previousSpec,
  DateTime now,
});

AggregateMergeOutcome _mergeAggregateTask(_MergeTaskArgs args) =>
    mergeAggregateSources(
      inputs: args.inputs,
      enablePrefix: args.enablePrefix,
      excludeAdNodes: args.excludeAdNodes,
      previousSpec: args.previousSpec,
      now: args.now,
    );

String formatAggregateTagIssue(AggregateTagIssue issue, AppLocalizations l) =>
    switch (issue) {
      AggregateTagIssue.empty => l.kirz_aggregateTagEmpty,
      AggregateTagIssue.tooLong => l.kirz_aggregateTagTooLong,
      AggregateTagIssue.hasWhitespace => l.kirz_aggregateTagWhitespace,
      AggregateTagIssue.duplicate => l.kirz_aggregateTagDuplicate,
      AggregateTagIssue.looksLikeDomain => l.kirz_aggregateTagDomain,
      AggregateTagIssue.containsAdKeyword => l.kirz_aggregateTagAd,
      AggregateTagIssue.containsRegionKeyword => l.kirz_aggregateTagRegion,
      AggregateTagIssue.looksLikeMultiplier => l.kirz_aggregateTagMultiplier,
    };

String formatAggregateSourceIssue(
  AggregateSourceIssue issue,
  AppLocalizations l,
) => switch (issue) {
  AggregateSourceIssue.empty => l.kirz_aggregateSourcesEmpty,
  AggregateSourceIssue.selfReference => l.kirz_aggregateSourceSelf,
  AggregateSourceIssue.duplicateSource => l.kirz_aggregateSourceDuplicate,
  AggregateSourceIssue.customProfile => l.kirz_aggregateSourceCustom,
  AggregateSourceIssue.nestedAggregate => l.kirz_aggregateSourceNested,
  AggregateSourceIssue.usedByOtherAggregate => l.kirz_aggregateSourceNested,
  AggregateSourceIssue.cycle => l.kirz_aggregateSourceCycle,
};

String formatAggregateMergeError(
  AggregateMergeReport report,
  AppLocalizations l,
) {
  if (report.failedSources.isNotEmpty) {
    return report.failedSources.join('; ');
  }
  final raw = report.lastError;
  if (raw == 'all_nodes_filtered') {
    return l.kirz_aggregateErrorAllFiltered(report.filteredAdCount);
  }
  if (raw == 'no_proxies' || raw == 'all_sources_missing') {
    return l.kirz_aggregateErrorNoProxies;
  }
  if (raw.startsWith('dialer_loop:')) {
    final nodes = raw.substring('dialer_loop:'.length).trim();
    return l.kirz_aggregateErrorDialerLoop(nodes);
  }
  return sanitizeAggregateLogError(raw);
}

Map<int, AggregateProfileSpec> _decodeSpecs(Map<String, String> raw) {
  final result = <int, AggregateProfileSpec>{};
  for (final entry in raw.entries) {
    final id = int.tryParse(entry.key);
    if (id == null) continue;
    final spec = AggregateProfileSpec.fromJsonString(
      entry.value,
      expectedId: id,
    );
    if (spec != null) {
      result[id] = spec;
    }
  }
  return Map<int, AggregateProfileSpec>.unmodifiable(result);
}

class AggregateProfilesNotifier extends Notifier<Map<int, AggregateProfileSpec>> {
  late final AggregateRebuildCoordinator _coordinator =
      AggregateRebuildCoordinator(onRun: _runCoalescedRebuilds);
  final Set<int> _suppressAutoRebuildIds = <int>{};
  final Set<int> _activeRebuilds = <int>{};

  @override
  Map<int, AggregateProfileSpec> build() {
    ref.onDispose(_coordinator.dispose);
    final raw = followTopic<Map<String, String>>(
      ref,
      aggregateProfilesTopic,
      usual: const {},
      show: (next) => state = _decodeSpecs(next),
    );
    return _decodeSpecs(raw);
  }

  bool isAggregate(int profileId) => state.containsKey(profileId);

  AggregateProfileSpec? specOf(int profileId) => state[profileId];

  List<Profile> aggregatesUsingSource(int sourceProfileId) {
    final profiles = ref.read(profilesProvider);
    final byId = {for (final p in profiles) p.id: p};
    return [
      for (final entry in state.entries)
        if (entry.value.sourceIds.contains(sourceProfileId))
          if (byId[entry.key] case final aggProfile?) aggProfile,
    ];
  }

  void onProfilesChanged(List<Profile>? previous, List<Profile> next) {
    if (previous == null || state.isEmpty) return;
    final prevById = {for (final p in previous) p.id: p};
    final changedSourceIds = <int>{};
    for (final profile in next) {
      if (state.containsKey(profile.id)) continue;
      if (_suppressAutoRebuildIds.contains(profile.id)) continue;
      final before = prevById[profile.id];
      if (before == null) continue;
      if (before.lastUpdateDate != profile.lastUpdateDate) {
        changedSourceIds.add(profile.id);
      }
    }
    if (changedSourceIds.isEmpty) return;
    final affected = affectedAggregateProfileIds(
      specs: state,
      changedSourceIds: changedSourceIds,
    );
    if (affected.isNotEmpty) {
      _coordinator.schedule(affected);
    }
  }

  Future<void> _runCoalescedRebuilds(Set<int> ids) async {
    final ordered = ids.toList()..sort();
    for (final id in ordered) {
      if (!ref.mounted) return;
      if (!state.containsKey(id)) continue;
      await rebuildAggregate(id, silent: false);
    }
  }

  String? _validateSaveInputs({
    required String label,
    required int targetId,
    required List<AggregateSource> sources,
    required Map<int, Profile> byId,
    required AppLocalizations l,
  }) {
    if (label.isEmpty) return l.kirz_aggregateNameEmpty;
    final sourceIssue = validateAggregateSources(
      profileId: targetId,
      sources: sources,
      profilesById: byId,
      existingSpecs: state,
    );
    if (sourceIssue != null) {
      return formatAggregateSourceIssue(sourceIssue, l);
    }
    final seenTags = <String>{};
    for (final source in sources) {
      final tagIssue = validateAggregateTag(source.tag, existingTags: seenTags);
      if (tagIssue != null) {
        return formatAggregateTagIssue(tagIssue, l);
      }
      seenTags.add(source.tag.trim());
    }
    return null;
  }

  Future<AggregateSaveResult> _commitAggregateSave({
    required int targetId,
    required Profile nextProfile,
    required Profile? existingProfile,
    required AggregateProfileSpec nextSpec,
    required AggregateMergeOutcome outcome,
    required int? scriptId,
    required AppLocalizations l,
  }) async {
    try {
      await withStagedFile(utf8.encode(outcome.yamlText!), (staged) async {
        await host.client.checkAggregateConfig(staged, scriptId: scriptId);
        final saved = await host.saveAggregate(
          profileId: targetId,
          profile: nextProfile,
          previousProfile: existingProfile,
          spec: nextSpec.toJsonString(),
          file: staged,
        );
        if (!saved) throw MessageException(l.updateFailed);
      });
      return AggregateSaveResult(profile: nextProfile, outcome: outcome);
    } catch (error) {
      final detail = sanitizeAggregateLogError(
        userFacingErrorMessage(error, l),
      );
      commonPrint.log(
        'Aggregate save failed for $targetId: $detail',
        logLevel: LogLevel.warning,
      );
      return AggregateSaveResult(outcome: outcome, error: detail);
    }
  }

  Future<AggregateSaveResult> saveAggregate({
    int? editingProfileId,
    required String label,
    required List<AggregateSource> sources,
    required bool enablePrefix,
    required bool excludeAdNodes,
    required int? scriptId,
  }) async {
    final l = currentAppLocalizations;
    final trimmedLabel = label.trim();
    final byId = {for (final p in ref.read(profilesProvider)) p.id: p};
    final existingProfile = editingProfileId == null
        ? null
        : byId[editingProfileId];
    final targetId = existingProfile?.id ?? snowflake.id;
    final validationError = _validateSaveInputs(
      label: trimmedLabel,
      targetId: targetId,
      sources: sources,
      byId: byId,
      l: l,
    );
    if (validationError != null) {
      return AggregateSaveResult(error: validationError);
    }
    final previousSpec = existingProfile == null ? null : state[targetId];
    final inputs = await _readSourceInputs(sources, byId);
    final now = DateTime.now();
    final outcome = await compute(_mergeAggregateTask, (
      inputs: inputs,
      enablePrefix: enablePrefix,
      excludeAdNodes: excludeAdNodes,
      previousSpec: previousSpec,
      now: now,
    ));
    if (!outcome.succeeded || outcome.report.failedSources.isNotEmpty) {
      final err = formatAggregateMergeError(outcome.report, l);
      commonPrint.log(
        'Aggregate save refused for $targetId: ${sanitizeAggregateLogError(err)}',
        logLevel: LogLevel.warning,
      );
      return AggregateSaveResult(outcome: outcome, error: err);
    }
    final nextProfile = _buildSavedProfile(
      targetId: targetId,
      existingProfile: existingProfile,
      label: trimmedLabel,
      scriptId: scriptId,
      now: now,
      nameRemap: outcome.nameRemap,
    );
    final nextSpec = AggregateProfileSpec(
      profileId: targetId,
      sources: List<AggregateSource>.unmodifiable(sources),
      invalidSources: const [],
      enablePrefix: enablePrefix,
      excludeAdNodes: excludeAdNodes,
      migrationInlineNodes: previousSpec?.migrationInlineNodes ?? const [],
      lastReport: outcome.report,
    );
    return _commitAggregateSave(
      targetId: targetId,
      nextProfile: nextProfile,
      existingProfile: existingProfile,
      nextSpec: nextSpec,
      outcome: outcome,
      scriptId: scriptId,
      l: l,
    );
  }

  Profile _buildSavedProfile({
    required int targetId,
    required Profile? existingProfile,
    required String label,
    required int? scriptId,
    required DateTime now,
    required Map<String, String> nameRemap,
  }) => existingProfile == null
      ? Profile(
          id: targetId,
          type: ProfileType.file,
          label: label,
          autoUpdate: false,
          autoUpdateDuration: defaultUpdateDuration,
          lastUpdateDate: now,
          scriptId: scriptId,
        )
      : existingProfile.copyWith(
          label: label,
          scriptId: scriptId,
          lastUpdateDate: now,
          overrides: remapAggregateOverridesDialers(
            existingProfile.overrides,
            nameRemap,
          ),
        );

  Future<AggregateMergeOutcome?> rebuildAggregate(
    int profileId, {
    bool silent = false,
  }) async {
    if (_activeRebuilds.contains(profileId)) return null;
    _activeRebuilds.add(profileId);
    try {
      return await _rebuildAggregateUnlocked(profileId, silent: silent);
    } finally {
      _activeRebuilds.remove(profileId);
    }
  }

  Future<AggregateMergeOutcome> _failAndPreserve({
    required Profile profile,
    required AggregateProfileSpec spec,
    required AggregateMergeReport report,
    required String error,
    required bool hasExisting,
    required bool silent,
    required AppLocalizations l,
  }) async {
    final preservedReport = report.copyWith(
      totalProxies: hasExisting
          ? (spec.lastReport?.totalProxies ?? report.totalProxies)
          : 0,
      lastError: error,
    );
    await _persistReportOnly(spec.copyWith(lastReport: preservedReport));
    commonPrint.log(
      'Aggregate rebuild failed for ${profile.id}: '
      '${sanitizeAggregateLogError(error)}',
      logLevel: LogLevel.warning,
    );
    if (!silent) {
      dialogs.showBanner(
        l.kirz_aggregateRebuildFailed(profile.realLabel, error),
        level: BannerLevel.error,
      );
    }
    return AggregateMergeOutcome(yamlText: null, report: preservedReport);
  }

  Future<AggregateMergeOutcome> _commitRebuiltAggregate({
    required Profile profile,
    required AggregateProfileSpec spec,
    required AggregateMergeOutcome outcome,
    required DateTime now,
    required bool silent,
    required AppLocalizations l,
  }) async {
    try {
      await withStagedFile(utf8.encode(outcome.yamlText!), (staged) async {
        await host.client.checkAggregateConfig(
          staged,
          scriptId: profile.scriptId,
        );
        final updatedProfile = profile.copyWith(
          lastUpdateDate: now,
          overrides: remapAggregateOverridesDialers(
            profile.overrides,
            outcome.nameRemap,
          ),
        );
        final saved = await host.saveAggregate(
          profileId: profile.id,
          profile: updatedProfile,
          previousProfile: profile,
          spec: spec.copyWith(lastReport: outcome.report).toJsonString(),
          file: staged,
        );
        if (!saved) throw MessageException(l.updateFailed);
      });
      return outcome;
    } catch (error) {
      final detail = sanitizeAggregateLogError(
        userFacingErrorMessage(error, l),
      );
      return _failAndPreserve(
        profile: profile,
        spec: spec,
        report: outcome.report,
        error: detail,
        hasExisting: true,
        silent: silent,
        l: l,
      );
    }
  }

  Future<AggregateMergeOutcome?> _rebuildAggregateUnlocked(
    int profileId, {
    required bool silent,
  }) async {
    final l = currentAppLocalizations;
    final spec = state[profileId];
    final byId = {for (final p in ref.read(profilesProvider)) p.id: p};
    final profile = byId[profileId];
    if (spec == null || profile == null) return null;

    final existingYaml = await _readProfileYamlOrNull(profile);
    final hasExisting = existingYaml != null && existingYaml.trim().isNotEmpty;
    final now = DateTime.now();
    if (spec.sources.isEmpty) {
      final report = (spec.lastReport ?? const AggregateMergeReport()).copyWith(
        allSourcesMissing: true,
        lastError: 'all_sources_missing',
        mergedAt: now,
      );
      return _failAndPreserve(
        profile: profile,
        spec: spec,
        report: report,
        error: l.kirz_aggregateErrorNoProxies,
        hasExisting: hasExisting,
        silent: silent,
        l: l,
      );
    }
    final inputs = await _readSourceInputs(spec.sources, byId);
    final outcome = await compute(_mergeAggregateTask, (
      inputs: inputs,
      enablePrefix: spec.enablePrefix,
      excludeAdNodes: spec.excludeAdNodes,
      previousSpec: spec,
      now: now,
    ));
    if (shouldPreserveExistingAggregate(
          outcome,
          hasExistingConfig: hasExisting,
        ) ||
        !outcome.succeeded) {
      return _failAndPreserve(
        profile: profile,
        spec: spec,
        report: outcome.report,
        error: formatAggregateMergeError(outcome.report, l),
        hasExisting: hasExisting,
        silent: silent,
        l: l,
      );
    }
    if (existingYaml != null &&
        outcome.nameRemap.isEmpty &&
        aggregateYamlSemanticallyEqual(existingYaml, outcome.yamlText!)) {
      await _persistReportOnly(spec.copyWith(lastReport: outcome.report));
      return outcome;
    }
    return _commitRebuiltAggregate(
      profile: profile,
      spec: spec,
      outcome: outcome,
      now: now,
      silent: silent,
      l: l,
    );
  }

  Future<AggregateSyncResult> syncSourcesAndRebuild(int profileId) async {
    final l = currentAppLocalizations;
    final spec = state[profileId];
    final profiles = ref.read(profilesProvider);
    final byId = {for (final p in profiles) p.id: p};
    final aggregateProfile = byId[profileId];
    if (spec == null || aggregateProfile == null) {
      return AggregateSyncResult(error: l.kirz_aggregateErrorNoProxies);
    }
    final remoteSources = [
      for (final source in spec.sources)
        if (byId[source.profileId] case final p? when p.type == ProfileType.url)
          (source: source, profile: p),
    ];
    final suppressed = {for (final item in remoteSources) item.profile.id};
    _suppressAutoRebuildIds.addAll(suppressed);
    final syncErrors = <String>[];
    try {
      final profilesAction = ref.read(profilesActionProvider.notifier);
      for (final item in remoteSources) {
        try {
          await profilesAction.updateProfile(item.profile);
        } catch (error) {
          final reason = sanitizeAggregateLogError(
            userFacingErrorMessage(error, l),
          );
          syncErrors.add('${item.source.tag} (${item.profile.realLabel}): $reason');
        }
      }
    } finally {
      _suppressAutoRebuildIds.removeAll(suppressed);
    }

    if (remoteSources.isNotEmpty && syncErrors.length == remoteSources.length) {
      final joined = syncErrors.join('; ');
      final failedReport = (spec.lastReport ?? const AggregateMergeReport())
          .copyWith(lastError: joined, mergedAt: DateTime.now());
      await _persistReportOnly(spec.copyWith(lastReport: failedReport));
      dialogs.showBanner(
        l.kirz_aggregateSyncPartial(aggregateProfile.realLabel, joined),
        level: BannerLevel.error,
      );
      return AggregateSyncResult(syncErrors: syncErrors, error: joined);
    }

    final outcome = await rebuildAggregate(profileId, silent: true);
    if (outcome == null || !outcome.succeeded) {
      final err = outcome == null
          ? l.kirz_aggregateErrorNoProxies
          : formatAggregateMergeError(outcome.report, l);
      dialogs.showBanner(
        l.kirz_aggregateRebuildFailed(aggregateProfile.realLabel, err),
        level: BannerLevel.error,
      );
      return AggregateSyncResult(
        outcome: outcome,
        syncErrors: syncErrors,
        error: err,
      );
    }

    if (syncErrors.isNotEmpty) {
      dialogs.showBanner(
        l.kirz_aggregateSyncPartial(
          aggregateProfile.realLabel,
          syncErrors.join('; '),
        ),
        level: BannerLevel.warning,
      );
    } else {
      dialogs.showBanner(
        l.kirz_aggregateSyncDone(
          aggregateProfile.realLabel,
          outcome.report.totalProxies,
        ),
      );
    }
    return AggregateSyncResult(outcome: outcome, syncErrors: syncErrors);
  }

  Future<void> clearMigrationInlineNodes(int profileId) async {
    final spec = state[profileId];
    if (spec == null || spec.migrationInlineNodes.isEmpty || !hasHost) return;
    await _persistReportOnly(spec.copyWith(migrationInlineNodes: const []));
  }

  void dismissMigrationNotice() {
    ref.read(rememberedProvider.notifier).keep(
      aggregateMigrationRememberedKey,
      const {'status': 'dismissed'},
    );
  }

  Future<void> _persistReportOnly(AggregateProfileSpec spec) async {
    if (!hasHost) return;
    try {
      await host.putAggregateSpec(
        profileId: spec.profileId,
        spec: spec.toJsonString(),
      );
    } catch (error) {
      commonPrint.log(
        'Aggregate report was not persisted: '
        '${sanitizeAggregateLogError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<List<AggregateSourceInput>> _readSourceInputs(
    List<AggregateSource> sources,
    Map<int, Profile> byId,
  ) async {
    final inputs = <AggregateSourceInput>[];
    for (final source in sources) {
      final profile = byId[source.profileId];
      if (profile == null) {
        inputs.add(
          AggregateSourceInput(
            profileId: source.profileId,
            tag: source.tag,
            label: '${source.profileId}',
          ),
        );
        continue;
      }
      try {
        final content = await _readProfileYamlOrNull(profile);
        inputs.add(
          AggregateSourceInput(
            profileId: source.profileId,
            tag: source.tag,
            label: profile.realLabel,
            yamlText: content,
          ),
        );
      } catch (error) {
        inputs.add(
          AggregateSourceInput(
            profileId: source.profileId,
            tag: source.tag,
            label: profile.realLabel,
            readError: sanitizeAggregateLogError(error),
          ),
        );
      }
    }
    return inputs;
  }

  Future<String?> _readProfileYamlOrNull(Profile profile) async {
    final sourceFile = await profile.file;
    if (!await sourceFile.exists()) return null;
    return sourceFile.readAsString();
  }
}
