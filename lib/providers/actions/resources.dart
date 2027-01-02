part of '../action.dart';

/// False when what changed meanwhile won over it.
Future<bool> _landed(Future<void> asked) async {
  try {
    await asked;
    return true;
  } on CoreMethodException catch (error) {
    if (error.details case {'state': 'superseded'}) return false;
    throw resourceError(error);
  }
}

/// Why the host does not take what a file holds, or null.
Future<String?> _refusalOf(Future<void> asked) async {
  try {
    await asked;
    return null;
  } on CoreMethodException catch (error) {
    if (error.kind != 'rejected' || _refusesAgeKey(error)) {
      throw resourceError(error);
    }
    return error.message;
  }
}

bool _refusesAgeKey(Object error) =>
    error is CoreMethodException &&
    const {'age_key_invalid', 'age_undecryptable'}.contains(error.code);

Exception resourceError(CoreMethodException error) => switch (error.details) {
  {'path': 'age_secret_key'} => const AgeSecretKeyRequiredException(),
  {'path': 'module'} => MessageException(
    currentAppLocalizations.mitmModuleInvalid,
  ),
  {'path': 'icon_set'} => MessageException(
    currentAppLocalizations.invalidIconSet,
  ),
  {'target': 'core'} => MessageException(
    currentAppLocalizations.coreUnavailableTip,
  ),
  {'kind': 'timeout'} => MessageException(
    currentAppLocalizations.networkTimeoutError,
  ),
  {'kind': 'unavailable' || 'payload_too_large'} => MessageException(
    currentAppLocalizations.networkRequestFailed(error.message),
  ),
  _ => error,
};

UpdatingMessage _failureOf(String label, Object error) => UpdatingMessage(
  label: label,
  message: userFacingErrorMessage(error, currentAppLocalizations),
);

List<UpdatingMessage> _failuresOf(
  List<UpdateFailure> failures,
  Map<String, String> labels,
) => [
  for (final failure in failures)
    _failureOf(
      labels[failure.item] ?? failure.item,
      resourceError(failure.error),
    ),
];

typedef ResourceUpdateTarget = ({
  String key,
  String label,
  Resource resource,
});

/// Scripts are excluded so bulk resource updates never overwrite local scripts.
List<ResourceUpdateTarget> buildResourceUpdateTargets({
  required List<ClashProvider> ruleSets,
  required List<MitmModule> modules,
  required List<IconSet> iconSets,
}) => [
  for (final geo in GeoResource.values)
    (
      key: geo.updatingKey,
      label: geo.name,
      resource: ResourceGeo(id: geo.name),
    ),
  for (final ruleSet in ruleSets)
    if (ruleSet.isRemote)
      (
        key: ruleSet.updatingKey,
        label: ruleSet.label,
        resource: ResourceRuleSet(id: ruleSet.id),
      ),
  for (final module in modules)
    if (module.isRemote)
      (
        key: module.updatingKey,
        label: module.name,
        resource: ResourceModule(id: module.id),
      ),
  for (final iconSet in iconSets)
    if (iconSet.isRemote)
      (
        key: iconSet.updatingKey,
        label: iconSet.name,
        resource: ResourceIconSet(id: iconSet.id),
      ),
];

@Riverpod(keepAlive: true)
class ResourcesAction extends _$ResourcesAction {
  @override
  void build() {}

  Future<void> updateRuleProvider(ClashProvider provider) =>
      _landed(host.client.updateResource(ResourceRuleSet(id: provider.id)));

  Future<List<UpdatingMessage>> updateAll() async {
    final (ruleSets, modules, iconSets) = await (
      host.client.ruleSets(),
      host.client.mitmModules(),
      host.client.iconSets(),
    ).wait;
    final targets = buildResourceUpdateTargets(
      ruleSets: ruleSets,
      modules: modules,
      iconSets: iconSets,
    );
    final pool = TaskPool(maxConcurrentImports);
    final results = await Future.wait([
      for (final target in targets) pool.run(() => _updateTarget(target)),
    ]);
    return [for (final failure in results) ?failure];
  }

  Future<UpdatingMessage?> _updateTarget(ResourceUpdateTarget target) async {
    try {
      await host.client.updateResource(target.resource);
    } on CoreMethodException catch (error) {
      if (error.details case {'state': 'superseded' || 'updating'}) {
        return null;
      }
      return _failureOf(target.label, resourceError(error));
    } catch (error) {
      return _failureOf(target.label, error);
    }
    if (target.resource is ResourceGeo) {
      await _ended(target.key);
      final failure = ref.read(updateFailuresProvider)[target.key];
      if (failure != null) {
        return _failureOf(target.label, resourceError(failure.error));
      }
    }
    return null;
  }

  /// Throws only what no row shows.
  Future<List<UpdatingMessage>> failuresOf(
    String key,
    String label,
    Future<void> Function() ask,
  ) async {
    try {
      await ask();
    } catch (_) {
      if (!ref.read(updateFailuresProvider).containsKey(key)) {
        rethrow;
      }
    }
    await _ended(key);
    final failure = ref.read(updateFailuresProvider)[key];
    return _failuresOf([?failure], {key: label});
  }

  Future<void> _ended(String key) async {
    final ended = Completer<void>();
    final updating = ref.listen(updatingKeysProvider, (_, next) {
      if (!ended.isCompleted && !next.contains(key)) {
        ended.complete();
      }
    }, fireImmediately: true);
    try {
      await ended.future;
    } finally {
      updating.close();
    }
  }
}
