part of '../action.dart';

@Riverpod(keepAlive: true)
class ScriptsAction extends _$ScriptsAction {
  final _writes = SerialTaskScheduler();

  @override
  void build() {}

  Future<bool> save(String label, String text, {int? id, String? url}) =>
      _writes.run(() async {
        final script = id == null
            ? Script.create(label: label, url: url)
            : await database.scriptsDao.get(id).getSingleOrNull();
        if (script == null || !ref.mounted) return false;
        final key = script.updatingKey;
        final edited =
            ref.read(updatingKeysProvider).contains(key) &&
            await script.content != text;
        final saved = await _publish(
          script,
          text,
          label: label,
          create: id == null,
        );
        if (edited && ref.mounted) {
          ref.read(updatingKeysProvider.notifier).stopKeys([key]);
        }
        return saved;
      });

  Future<void> deleteScript(int id) => _writes.run(() async {
    final file = File(await appPath.getScriptPath('$id'));
    if (!ref.mounted) return;
    await database.transaction(() async {
      await database.scripts.remove((t) => t.id.equals(id));
      await file.safeDelete();
    });
    if (!ref.mounted) return;
    await ref.read(lockedScriptIdsProvider.notifier).remove(id);
    if (!ref.mounted) return;
    final inUse = ref.read(currentProfileProvider)?.scriptId == id;
    ref
        .read(profilesProvider.notifier)
        .updateWhere(
          (profile) => profile.scriptId == id,
          (profile) => profile.copyWith(scriptId: null),
        );
    if (inUse) _apply();
  });

  void _apply() => ref
      .read(setupActionProvider.notifier)
      .applyProfileDebounce(silence: true);

  Future<bool> updateScript(
    Script script, {
    bool force = false,
    void Function()? onCustomProxyConfigsPreserved,
  }) async {
    if (!force &&
        await ref.read(lockedScriptIdsProvider.notifier).isLocked(script.id)) {
      return false;
    }
    return changeUrl(
      script,
      script.url!,
      force: true,
      onCustomProxyConfigsPreserved: onCustomProxyConfigsPreserved,
    );
  }

  /// False when [script] was deleted, moved or edited during the download.
  Future<bool> changeUrl(
    Script script,
    String url, {
    bool force = false,
    void Function()? onCustomProxyConfigsPreserved,
  }) async {
    if (!force &&
        await ref.read(lockedScriptIdsProvider.notifier).isLocked(script.id)) {
      return false;
    }
    final keys = ref.read(updatingKeysProvider.notifier);
    final operation = keys.start(script.updatingKey);
    try {
      final response = await request.getTextResponseForUrl(url);
      return await _writes.run(() async {
        if (!ref.mounted || !keys.isActive(script.updatingKey, operation)) {
          return false;
        }
        final remoteText = response.data ?? '';
        final merged = await _mergeLocalCustomProxyConfigs(script, remoteText);
        final saved = await _publish(script, merged.content, url: url);
        if (saved && merged.preserved) {
          commonPrint.log(
            'Preserved local customProxyConfigs while updating script '
            '${script.label}',
          );
          onCustomProxyConfigsPreserved?.call();
        }
        return saved;
      });
    } finally {
      keys.stop(script.updatingKey, operation);
    }
  }

  Future<CustomProxyConfigsMergeResult> _mergeLocalCustomProxyConfigs(
    Script script,
    String remoteText,
  ) async {
    try {
      final file = File(await script.path);
      if (!await file.exists()) {
        return CustomProxyConfigsMergeResult(
          content: remoteText,
          preserved: false,
        );
      }
      final localText = await file.readAsString();
      return preserveCustomProxyConfigs(
        local: localText,
        remote: remoteText,
      );
    } catch (_) {
      return CustomProxyConfigsMergeResult(
        content: remoteText,
        preserved: false,
      );
    }
  }

  Future<bool> _publish(
    Script script,
    String text, {
    String? label,
    String? url,
    bool create = false,
  }) async {
    final file = File(await script.path);
    final saved = await database.transaction(() async {
      if (create) {
        await database.into(database.scripts).insert(script.toCompanion());
      } else if (!await database.scriptsDao.change(script, label, url)) {
        return false;
      }
      await file.writeAsStringAtomically(text);
      return true;
    });
    if (saved &&
        ref.mounted &&
        ref.read(currentProfileProvider)?.scriptId == script.id) {
      _apply();
    }
    return saved;
  }
}
