part of 'uncovered_views_test.dart';

class _PendingAdapter implements HttpClientAdapter {
  final response = Completer<ResponseBody>();

  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests++;
    return response.future;
  }

  @override
  void close({bool force = false}) {}
}

class _UnlockedScriptIds extends LockedScriptIdsNotifier {
  @override
  Set<int> build() => const <int>{};

  @override
  Future<Set<int>> ensureLoaded() async => const <int>{};
}
