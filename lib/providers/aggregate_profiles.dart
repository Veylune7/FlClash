import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/aggregate_profile.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';

typedef _MergeWorkerArgs = ({
  List<AggregateSourceInput> sources,
  List<AggregateInlineNodeSource> inlineNodes,
  bool enablePrefix,
  bool excludeAdNodes,
});

AggregateMergeOutcome _mergeWorker(_MergeWorkerArgs args) =>
    mergeAggregateSources(
      sources: args.sources,
      inlineNodes: args.inlineNodes,
      enablePrefix: args.enablePrefix,
      excludeAdNodes: args.excludeAdNodes,
    );

class AggregateProfilesNotifier
    extends Notifier<Map<int, AggregateProfileSpec>> {
  final _writes = SerialTaskScheduler();
  final _pendingRebuilds = <int>{};
  final _chainNoticeIds = <int>{};
  Timer? _debounceTimer;
  Future<Map<int, AggregateProfileSpec>>? _loadFuture;
  bool _loaded = false;
  int? _unsupportedDiskVersion;

  int? get unsupportedDiskVersion => _unsupportedDiskVersion;

  bool get isWriteBlockedByVersion => _unsupportedDiskVersion != null;

  String? get unsupportedVersionMessage => _unsupportedDiskVersion == null
      ? null
      : '聚合配方文件版本（v$_unsupportedDiskVersion）高于当前应用支持的版本（v$aggregateSpecsSchemaVersion），已拒绝写回以防覆盖，请升级 FlClash Fork 后再编辑。';

  @override
  Map<int, AggregateProfileSpec> build() {
    _loaded = false;
    _loadFuture = null;
    _unsupportedDiskVersion = null;
    ref.onDispose(() {
      _debounceTimer?.cancel();
      _debounceTimer = null;
    });
    unawaited(ensureLoaded());
    return const <int, AggregateProfileSpec>{};
  }

  Future<Map<int, AggregateProfileSpec>> ensureLoaded() async {
    if (_loaded) return state;
    return _loadFuture ??= _loadFromDisk();
  }

  Future<Map<int, AggregateProfileSpec>> reloadFromDisk() {
    _loaded = false;
    _loadFuture = null;
    _unsupportedDiskVersion = null;
    return ensureLoaded();
  }

  Future<Map<int, AggregateProfileSpec>> _loadFromDisk() async {
    try {
      final file = File(await appPath.aggregateProfilesPath);
      final decoded = await file.exists()
          ? decodeAggregateSpecsJsonWithVersion(await file.readAsString())
          : const AggregateSpecsDecodeResult(
              specs: {},
              version: aggregateSpecsSchemaVersion,
            );
      if (!ref.mounted) return decoded.specs;
      if (decoded.unsupportedVersion) {
        _unsupportedDiskVersion = decoded.version;
        _loaded = true;
        final kept = Map<int, AggregateProfileSpec>.unmodifiable(decoded.specs);
        state = kept;
        commonPrint.log(
          'aggregate_profiles.json version v${decoded.version} exceeds supported v$aggregateSpecsSchemaVersion; writes blocked',
          logLevel: LogLevel.warning,
        );
        return state;
      }
      _unsupportedDiskVersion = null;
      final next = Map<int, AggregateProfileSpec>.unmodifiable(decoded.specs);
      _loaded = true;
      state = next;
      return next;
    } catch (e) {
      commonPrint.log(
        'load aggregate profiles failed: ${sanitizeAggregateLogError(e)}',
        logLevel: LogLevel.warning,
      );
      if (ref.mounted) _loaded = true;
      return state;
    }
  }

  Future<void> _persist(Map<int, AggregateProfileSpec> specs) async {
    if (_unsupportedDiskVersion != null) {
      throw MessageException(unsupportedVersionMessage!);
    }
    final next = Map<int, AggregateProfileSpec>.unmodifiable(specs);
    if (ref.mounted) {
      state = next;
    }
    final file = File(await appPath.aggregateProfilesPath);
    if (next.isEmpty) {
      await file.safeDelete();
      return;
    }
    final encoded = encodeAggregateSpecsJson(next);
    if (await file.exists()) {
      final existing = await file.readAsString();
      if (existing == encoded) {
        return;
      }
    }
    await file.parent.create(recursive: true);
    await file.writeAsStringAtomically(encoded);
  }

  bool isAggregate(int profileId) => state.containsKey(profileId);

  AggregateProfileSpec? specOf(int profileId) => state[profileId];

  List<Profile> usersOfSource(int sourceProfileId) {
    final profiles = ref.read(profilesProvider);
    final affectedIds = affectedAggregateProfileIds(
      specs: state,
      changedSourceIds: {sourceProfileId},
    );
    return [
      for (final profile in profiles)
        if (affectedIds.contains(profile.id) && profile.id != sourceProfileId)
          profile,
    ];
  }

  Future<void> removeAggregate(int profileId) {
    return _writes.run(() async {
      final current = await ensureLoaded();
      if (_unsupportedDiskVersion != null) return;
      if (!current.containsKey(profileId)) return;
      final next = Map<int, AggregateProfileSpec>.from(current)
        ..remove(profileId);
      await _persist(next);
    });
  }

  Future<List<AggregateDialerCandidate>> readAggregateDialerCandidates(
    int aggregateProfileId,
  ) async {
    final path = await appPath.getProfilePath('$aggregateProfileId');
    final text = await readTextFileTask(path);
    if (text == null || text.trim().isEmpty) {
      return const [];
    }
    return extractAggregateDialerCandidates(text);
  }

  Future<AggregateMergeReport> saveAggregate({
    int? profileId,
    required String label,
    required List<AggregateSource> sources,
    List<AggregateInlineNodeSource> inlineNodes = const [],
    required bool enablePrefix,
    required bool excludeAdNodes,
    required int? scriptId,
  }) async {
    if (sources.isEmpty && inlineNodes.isEmpty) {
      throw const MessageException('请至少选择 1 个源订阅或单节点');
    }
    final seenTags = <String>{};
    for (final source in sources) {
      final err = validateAggregateTag(source.tag, existingTags: seenTags);
      if (err != null) {
        throw MessageException('短标签「${source.tag}」无效：$err');
      }
      seenTags.add(source.tag);
    }
    for (final node in inlineNodes) {
      final err = validateAggregateTag(node.tag, existingTags: seenTags);
      if (err != null) {
        throw MessageException('单节点短标签「${node.tag}」无效：$err');
      }
      seenTags.add(node.tag);
    }

    return _writes.run(() async {
      final currentSpecs = await ensureLoaded();
      if (_unsupportedDiskVersion != null) {
        throw MessageException(unsupportedVersionMessage!);
      }
      final isNew = profileId == null;
      final existingProfile = profileId == null
          ? null
          : ref.read(profilesProvider).getProfile(profileId);
      final targetProfile =
          (existingProfile ?? Profile.normal(label: label.trim())).copyWith(
            label: label.trim(),
            scriptId: scriptId,
          );
      final spec = AggregateProfileSpec(
        profileId: targetProfile.id,
        sources: List<AggregateSource>.unmodifiable(sources),
        inlineNodes: List<AggregateInlineNodeSource>.unmodifiable(inlineNodes),
        enablePrefix: enablePrefix,
        excludeAdNodes: excludeAdNodes,
        lastReport: currentSpecs[targetProfile.id]?.lastReport,
      );

      final outcome = await _buildAndCommit(
        profile: targetProfile,
        spec: spec,
        isNew: isNew,
        throwOnError: true,
      );
      if (!ref.mounted) return outcome.report;

      final nextSpecs = Map<int, AggregateProfileSpec>.from(currentSpecs)
        ..[targetProfile.id] = spec.copyWith(lastReport: outcome.report);
      await _persist(nextSpecs);

      if (isNew) {
        ref
            .read(profilesActionProvider.notifier)
            .putProfile(targetProfile.copyWith(lastUpdateDate: DateTime.now()));
      } else {
        final refreshed = ref
            .read(profilesProvider)
            .getProfile(targetProfile.id);
        final updated = (refreshed ?? targetProfile).copyWith(
          label: targetProfile.label,
          scriptId: scriptId,
          lastUpdateDate: outcome.changed
              ? DateTime.now()
              : (refreshed ?? targetProfile).lastUpdateDate,
        );
        ref.read(profilesProvider.notifier).put(updated);
        final scriptChanged = existingProfile?.scriptId != scriptId;
        if ((outcome.changed || scriptChanged) &&
            ref.read(currentProfileIdProvider) == targetProfile.id) {
          ref
              .read(setupActionProvider.notifier)
              .applyProfileDebounce(silence: true);
        }
      }
      return outcome.report;
    });
  }

  Future<AggregateMergeReport> addInlineNodeToAggregate({
    required int aggregateProfileId,
    required AggregateInlineNodeSource node,
  }) {
    return _writes.run(() async {
      final currentSpecs = await ensureLoaded();
      if (_unsupportedDiskVersion != null) {
        throw MessageException(unsupportedVersionMessage!);
      }
      final spec = currentSpecs[aggregateProfileId];
      final profile = ref.read(profilesProvider).getProfile(aggregateProfileId);
      if (spec == null || profile == null) {
        throw const MessageException('未找到目标聚合配置');
      }
      final tagErr = validateAggregateTag(node.tag, existingTags: spec.allTags);
      if (tagErr != null) {
        throw MessageException('单节点短标签「${node.tag}」无效：$tagErr');
      }
      final updatedSpec = spec.copyWith(
        inlineNodes: List<AggregateInlineNodeSource>.unmodifiable([
          ...spec.inlineNodes,
          node,
        ]),
      );
      final outcome = await _buildAndCommit(
        profile: profile,
        spec: updatedSpec,
        isNew: false,
        throwOnError: true,
      );
      if (!ref.mounted) return outcome.report;

      final nextSpecs = Map<int, AggregateProfileSpec>.from(currentSpecs)
        ..[aggregateProfileId] = updatedSpec.copyWith(
          lastReport: outcome.report,
        );
      await _persist(nextSpecs);

      if (outcome.changed) {
        ref.read(profilesActionProvider.notifier).touchProfile(profile.id);
        if (ref.read(currentProfileIdProvider) == profile.id) {
          ref
              .read(setupActionProvider.notifier)
              .applyProfileDebounce(silence: true);
        }
      }
      return outcome.report;
    });
  }

  Future<({AggregateMergeReport report, List<UpdatingMessage> syncFailures})>
  syncSourcesAndRebuild(int aggregateProfileId) async {
    final currentSpecs = await ensureLoaded();
    final spec = currentSpecs[aggregateProfileId];
    if (spec == null) {
      throw const MessageException('未找到聚合配置配方');
    }
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final profiles = ref.read(profilesProvider);
    final failures = <UpdatingMessage>[];
    final keys = ref.read(updatingKeysProvider.notifier);
    final updatingKey = 'profile_$aggregateProfileId';
    final op = keys.start(updatingKey);
    try {
      await Future.wait([
        for (final source in spec.sources)
          if (profiles.getProfile(source.profileId) case final p?
              when p.type == ProfileType.url)
            profilesAction.updateProfile(p).catchError((Object error) {
              failures.add(
                UpdatingMessage(
                  label: p.realLabel,
                  message: userFacingErrorMessage(
                    error,
                    currentAppLocalizations,
                  ),
                ),
              );
            }),
      ]);
      final report = await rebuildAggregate(
        aggregateProfileId,
        throwOnError: false,
      );
      return (report: report, syncFailures: failures);
    } finally {
      keys.stop(updatingKey, op);
    }
  }

  Future<AggregateMergeReport> rebuildAggregate(
    int aggregateProfileId, {
    bool throwOnError = false,
  }) {
    return _writes.run(() async {
      final currentSpecs = await ensureLoaded();
      if (_unsupportedDiskVersion != null) {
        if (throwOnError) {
          throw MessageException(unsupportedVersionMessage!);
        }
        return AggregateMergeReport(lastError: unsupportedVersionMessage!);
      }
      final spec = currentSpecs[aggregateProfileId];
      final profile = ref.read(profilesProvider).getProfile(aggregateProfileId);
      if (spec == null || profile == null) {
        return const AggregateMergeReport(lastError: '聚合配置不存在');
      }
      final outcome = await _buildAndCommit(
        profile: profile,
        spec: spec,
        isNew: false,
        throwOnError: throwOnError,
      );
      if (!ref.mounted) return outcome.report;
      final latestSpecs = Map<int, AggregateProfileSpec>.from(state);
      if (latestSpecs.containsKey(aggregateProfileId)) {
        latestSpecs[aggregateProfileId] = spec.copyWith(
          lastReport: outcome.report,
        );
        await _persist(latestSpecs);
      }
      if (outcome.changed) {
        ref.read(profilesActionProvider.notifier).touchProfile(profile.id);
        if (ref.read(currentProfileIdProvider) == profile.id) {
          ref
              .read(setupActionProvider.notifier)
              .applyProfileDebounce(silence: true);
        }
      }
      if (_chainNoticeIds.remove(aggregateProfileId) &&
          (outcome.report.droppedDialerCount > 0 ||
              outcome.report.lastError.contains('链式环路'))) {
        dialogs.showBanner(
          '源订阅已删除，聚合「${profile.realLabel}」的链式前置已失效。请打开聚合配置查看合并报告。',
          level: BannerLevel.warning,
        );
      }
      return outcome.report;
    });
  }

  void onProfilesChanged(List<Profile>? previous, List<Profile> next) {
    if (state.isEmpty) return;
    final nextById = {for (final p in next) p.id: p};
    final prevById = {
      if (previous != null)
        for (final p in previous) p.id: p,
    };

    final deletedAggregateIds = <int>[
      for (final id in state.keys)
        if (!nextById.containsKey(id)) id,
    ];
    if (deletedAggregateIds.isNotEmpty) {
      unawaited(
        _writes.run(() async {
          final current = await ensureLoaded();
          if (_unsupportedDiskVersion != null) return;
          final updated = Map<int, AggregateProfileSpec>.from(current);
          var removed = false;
          for (final id in deletedAggregateIds) {
            if (updated.remove(id) != null) removed = true;
          }
          if (removed) await _persist(updated);
        }),
      );
    }

    final deletedSourceIds = <int>{};
    final updatedSourceIds = <int>{};
    for (final spec in state.values) {
      for (final source in spec.sources) {
        final id = source.profileId;
        final curr = nextById[id];
        if (curr == null) {
          deletedSourceIds.add(id);
          continue;
        }
        final prev = prevById[id];
        if (prev != null && prev.lastUpdateDate != curr.lastUpdateDate) {
          updatedSourceIds.add(id);
        }
      }
    }

    if (deletedSourceIds.isNotEmpty) {
      unawaited(_handleDeletedSources(deletedSourceIds));
    }
    if (updatedSourceIds.isNotEmpty) {
      final affected = affectedAggregateProfileIds(
        specs: state,
        changedSourceIds: updatedSourceIds,
      );
      _scheduleRebuilds(affected);
    }
  }

  Future<void> _handleDeletedSources(Set<int> deletedSourceIds) {
    return _writes.run(() async {
      final current = await ensureLoaded();
      if (_unsupportedDiskVersion != null) return;
      final nextSpecs = Map<int, AggregateProfileSpec>.from(current);
      final toRebuild = <int>{};
      var dirty = false;
      for (final entry in current.entries) {
        final spec = entry.value;
        if (!spec.sourceIds.any(deletedSourceIds.contains)) continue;
        final kept = [
          for (final s in spec.sources)
            if (!deletedSourceIds.contains(s.profileId)) s,
        ];
        dirty = true;
        if (kept.isEmpty && spec.inlineNodes.isEmpty) {
          final prevReport = spec.lastReport ?? const AggregateMergeReport();
          nextSpecs[entry.key] = spec.copyWith(
            sources: const [],
            lastReport: prevReport.copyWith(
              allSourcesMissing: true,
              lastError: '所有源订阅与单节点均已被移除，已保留上一版配置，请编辑补充来源',
            ),
          );
        } else {
          nextSpecs[entry.key] = spec.copyWith(sources: kept);
          toRebuild.add(entry.key);
        }
      }
      if (dirty) {
        await _persist(nextSpecs);
      }
      if (toRebuild.isNotEmpty) {
        _chainNoticeIds.addAll(toRebuild);
        _scheduleRebuilds(toRebuild);
      }
    });
  }

  void reconcileAllDebounced() {
    unawaited(
      ensureLoaded().then((specs) {
        if (!ref.mounted || specs.isEmpty) return;
        final existingIds = {for (final p in ref.read(profilesProvider)) p.id};
        final missingSources = <int>{};
        final liveAggregates = <int>{};
        for (final entry in specs.entries) {
          if (!existingIds.contains(entry.key)) continue;
          var remainingSources = 0;
          for (final source in entry.value.sources) {
            if (!existingIds.contains(source.profileId)) {
              missingSources.add(source.profileId);
            } else {
              remainingSources++;
            }
          }
          if (remainingSources > 0 || entry.value.inlineNodes.isNotEmpty) {
            liveAggregates.add(entry.key);
          }
        }
        if (missingSources.isNotEmpty) {
          unawaited(_handleDeletedSources(missingSources));
        }
        if (liveAggregates.isNotEmpty) {
          _scheduleRebuilds(liveAggregates);
        }
      }),
    );
  }

  void _scheduleRebuilds(Set<int> aggregateIds) {
    if (aggregateIds.isEmpty) return;
    _pendingRebuilds.addAll(aggregateIds);
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 450), () {
      if (!ref.mounted) return;
      final batch = Set<int>.of(_pendingRebuilds);
      _pendingRebuilds.clear();
      for (final id in batch) {
        unawaited(rebuildAggregate(id, throwOnError: false));
      }
    });
  }

  Future<
    ({
      AggregateMergeOutcome? outcome,
      ({AggregateMergeReport report, bool changed})? failure,
    })
  >
  _mergeOrFailure({
    required List<AggregateSourceInput> inputs,
    required AggregateProfileSpec spec,
    required bool throwOnError,
  }) async {
    try {
      final outcome = await compute(_mergeWorker, (
        sources: inputs,
        inlineNodes: spec.inlineNodes,
        enablePrefix: spec.enablePrefix,
        excludeAdNodes: spec.excludeAdNodes,
      ));
      return (outcome: outcome, failure: null);
    } catch (error) {
      final message = '合并失败（已保留上一版配置）：${sanitizeAggregateLogError(error)}';
      if (throwOnError) {
        throw MessageException(message);
      }
      return (
        outcome: null,
        failure: (
          report: AggregateMergeReport(lastError: message),
          changed: false,
        ),
      );
    }
  }

  Future<List<AggregateSourceInput>> _collectAggregateSourceInputs(
    AggregateProfileSpec spec,
  ) async {
    final core = ref.read(coreHandlerProvider);
    final profiles = ref.read(profilesProvider);
    final inputs = <AggregateSourceInput>[];
    for (final source in spec.sources) {
      final srcProfile = profiles.getProfile(source.profileId);
      if (srcProfile == null) {
        inputs.add(
          AggregateSourceInput(
            profileId: source.profileId,
            label: '#${source.profileId}',
            tag: source.tag,
            normalizedYaml: null,
            readFailed: true,
          ),
        );
        continue;
      }
      final srcPath = await appPath.getProfilePath('${srcProfile.id}');
      final srcFile = File(srcPath);
      if (!await srcFile.exists()) {
        inputs.add(
          AggregateSourceInput(
            profileId: source.profileId,
            label: srcProfile.realLabel,
            tag: source.tag,
            normalizedYaml: null,
            readFailed: true,
          ),
        );
        continue;
      }
      String? normalized;
      try {
        final preview = await core.previewProfile(
          Recipe(source: srcPath),
          document: true,
        );
        normalized = preview.document;
      } catch (e) {
        commonPrint.log(
          'aggregate source preview(${source.tag}) failed: ${sanitizeAggregateLogError(e)}',
          logLevel: LogLevel.warning,
        );
      }
      inputs.add(
        AggregateSourceInput(
          profileId: source.profileId,
          label: srcProfile.realLabel,
          tag: source.tag,
          normalizedYaml: normalized,
          readFailed: normalized == null,
        ),
      );
    }
    return inputs;
  }

  Future<({AggregateMergeReport report, bool changed})> _buildAndCommit({
    required Profile profile,
    required AggregateProfileSpec spec,
    required bool isNew,
    required bool throwOnError,
  }) async {
    final core = ref.read(coreHandlerProvider);
    final inputs = await _collectAggregateSourceInputs(spec);

    final merge = await _mergeOrFailure(
      inputs: inputs,
      spec: spec,
      throwOnError: throwOnError,
    );
    if (merge.failure != null) return merge.failure!;
    final outcome = merge.outcome!;

    final targetFile = await profile.file;
    final existingFilePresent = !isNew && await targetFile.exists();
    if (shouldPreserveExistingAggregate(
      isNew: isNew,
      existingFilePresent: existingFilePresent,
      outcome: outcome,
    )) {
      final reason = outcome.report.failedSources.isNotEmpty
          ? '部分源订阅读取失败（${outcome.report.failedSources.join('、')}），已保留上一版配置不覆盖'
          : (outcome.report.lastError.isNotEmpty
                ? outcome.report.lastError
                : '合并结果无可用节点，已保留上一版配置');
      final preservedReport = outcome.report.copyWith(lastError: reason);
      if (throwOnError) {
        throw MessageException(reason);
      }
      return (report: preservedReport, changed: false);
    }

    final mergedYaml = outcome.yamlText;
    if (mergedYaml == null) {
      if (throwOnError) {
        throw MessageException(
          outcome.report.lastError.isNotEmpty
              ? outcome.report.lastError
              : '合并结果无可用节点',
        );
      }
      return (report: outcome.report, changed: false);
    }

    if (existingFilePresent) {
      final existing = await targetFile.readAsString();
      if (existing == mergedYaml ||
          aggregateYamlSemanticallyEqual(existing, mergedYaml)) {
        return (report: outcome.report, changed: false);
      }
    }

    final tempPath = await appPath.coreTempFilePath;
    final tempFile = File(tempPath);
    try {
      await tempFile.parent.create(recursive: true);
      await tempFile.safeWriteAsString(mergedYaml);
      final scriptPath = await _activeScriptPath(profile.scriptId);
      await core.previewProfile(
        Recipe(source: tempPath, script: scriptPath),
        document: true,
      );
      await targetFile.parent.create(recursive: true);
      await targetFile.writeAsStringAtomically(mergedYaml);
      return (report: outcome.report, changed: true);
    } catch (error) {
      final message = sanitizeAggregateLogError(
        userFacingErrorMessage(error, currentAppLocalizations),
      );
      final failedReport = outcome.report.copyWith(
        lastError: '预校验未通过（已保留上一版配置）：$message',
      );
      if (throwOnError) {
        throw MessageException(failedReport.lastError);
      }
      return (report: failedReport, changed: false);
    } finally {
      await tempFile.safeDelete();
    }
  }

  Future<String?> _activeScriptPath(int? scriptId) async {
    if (scriptId == null) return null;
    final path = await appPath.getScriptPath('$scriptId');
    final text = await readTextFileTask(path);
    return text != null && text.trim().isEmpty ? null : path;
  }
}

final aggregateProfilesProvider =
    NotifierProvider<AggregateProfilesNotifier, Map<int, AggregateProfileSpec>>(
      AggregateProfilesNotifier.new,
    );
