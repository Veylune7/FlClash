import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

List<int> encodeLockedScriptIds(Iterable<int> ids) {
  final sorted = ids.toSet().toList()..sort();
  return sorted;
}

Set<int> parseLockedScriptIds(Object? raw) {
  if (raw is! List) return const <int>{};
  final result = <int>{};
  for (final item in raw) {
    if (item is int) {
      result.add(item);
    } else if (item is num) {
      result.add(item.toInt());
    } else if (item is String) {
      final parsed = int.tryParse(item);
      if (parsed != null) result.add(parsed);
    }
  }
  return result;
}

class LockedScriptIdsNotifier extends Notifier<Set<int>> {
  final _writes = SerialTaskScheduler();
  Future<Set<int>>? _loadFuture;
  bool _loaded = false;

  @override
  Set<int> build() {
    _loaded = false;
    _loadFuture = null;
    unawaited(ensureLoaded());
    return const <int>{};
  }

  Future<Set<int>> ensureLoaded() async {
    if (_loaded) {
      return state;
    }
    return _loadFuture ??= _load().catchError((Object e) {
      _loadFuture = null;
      throw e;
    });
  }

  Future<Set<int>> currentLockedIds() => _writes.run(ensureLoaded);

  Future<Set<int>> _load() async {
    final stored = await preferences.getLockedScriptIds();
    if (!ref.mounted) {
      return stored;
    }
    final next = Set<int>.unmodifiable(stored);
    _loaded = true;
    state = next;
    return next;
  }

  Future<bool> isLocked(int scriptId) async {
    final ids = await currentLockedIds();
    return ids.contains(scriptId);
  }

  Future<void> setLocked(int scriptId, {required bool locked}) {
    return _writes.run(() async {
      final current = await ensureLoaded();
      if (!ref.mounted) {
        return;
      }
      if (current.contains(scriptId) == locked) {
        return;
      }
      final next = Set<int>.from(current);
      if (locked) {
        next.add(scriptId);
      } else {
        next.remove(scriptId);
      }
      final unmodifiable = Set<int>.unmodifiable(next);
      await preferences.saveLockedScriptIds(unmodifiable);
      state = unmodifiable;
    });
  }

  Future<bool> toggle(int scriptId) async {
    var nextLocked = false;
    await _writes.run(() async {
      final current = await ensureLoaded();
      nextLocked = !current.contains(scriptId);
      if (!ref.mounted) {
        return;
      }
      final next = Set<int>.from(current);
      if (nextLocked) {
        next.add(scriptId);
      } else {
        next.remove(scriptId);
      }
      final unmodifiable = Set<int>.unmodifiable(next);
      await preferences.saveLockedScriptIds(unmodifiable);
      state = unmodifiable;
    });
    return nextLocked;
  }

  Future<void> remove(int scriptId) => setLocked(scriptId, locked: false);

  Future<void> replaceAll(Set<int> ids) {
    return _writes.run(() async {
      await ensureLoaded();
      if (!ref.mounted) {
        return;
      }
      final unmodifiable = Set<int>.unmodifiable(ids);
      await preferences.saveLockedScriptIds(unmodifiable);
      state = unmodifiable;
    });
  }
}

final lockedScriptIdsProvider =
    NotifierProvider<LockedScriptIdsNotifier, Set<int>>(
      LockedScriptIdsNotifier.new,
    );
