import 'package:fl_clash/models/models.dart';

import 'app_host.dart';
import 'generated/host_api.dart';
import 'host_client.dart';
import 'state_rows.dart';

export 'generated/host_api.dart' show aggregateProfilesTopic;

extension AggregateHostCommands on HostClient {
  Future<void> checkAggregateConfig(String file, {int? scriptId}) =>
      send(HostApi.runCheckAggregate(file: file, script: scriptId));
}

extension AggregateHostState on AppHost {
  Future<bool> saveAggregate({
    required int profileId,
    required Profile profile,
    Profile? previousProfile,
    required String spec,
    String? file,
  }) async {
    if (previousProfile == null) {
      final result = await cache.settle(
        HostApi.aggregatesSave(
          profileId: profileId,
          create: true,
          row: profileRow(profile),
          spec: spec,
          file: file,
        ),
      );
      return result == true;
    }
    final (:set, :unset) = rowChanges(
      profileRow(previousProfile),
      profileRow(profile.copyWith(order: previousProfile.order)),
    );
    final result = await cache.settle(
      HostApi.aggregatesSave(
        profileId: profileId,
        create: false,
        set: set,
        unset: unset,
        spec: spec,
        file: file,
      ),
    );
    return result == true;
  }

  Future<void> putAggregateSpec({
    required int profileId,
    required String spec,
    String? file,
  }) async {
    await cache.settle(
      HostApi.aggregatesPut(profileId: profileId, spec: spec, file: file),
    );
  }

  Future<void> deleteAggregateSpec(int profileId) async {
    await cache.settle(HostApi.aggregatesDelete(id: profileId));
  }

  Future<int> cleanupOrphanAggregates() async {
    final result = await cache.settle(HostApi.aggregatesCleanupOrphans());
    return result is int ? result : 0;
  }
}
