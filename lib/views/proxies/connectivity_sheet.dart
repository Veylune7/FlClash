import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/features/ip_quality/ip_quality.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inspect_sheet.dart';

const _parallelChecks = 4;

String _statusLabel(AppLocalizations l10n, ServiceProbeStatus status) {
  return switch (status) {
    ServiceProbeStatus.available => l10n.serviceAvailable,
    ServiceProbeStatus.unavailable => l10n.serviceUnavailable,
    ServiceProbeStatus.restricted => l10n.serviceRestricted,
    ServiceProbeStatus.disallowedIsp => l10n.serviceDisallowedIsp,
    ServiceProbeStatus.blocked => l10n.serviceBlocked,
    ServiceProbeStatus.unsupportedRegion => l10n.serviceUnsupportedRegion,
    ServiceProbeStatus.originalsOnly => l10n.serviceOriginalsOnly,
    ServiceProbeStatus.comingSoon => l10n.serviceComingSoon,
    ServiceProbeStatus.timeout => l10n.timeout,
    ServiceProbeStatus.failed => l10n.serviceFailed,
  };
}

class ProxyConnectivitySheet extends ConsumerStatefulWidget {
  final String proxyName;

  const ProxyConnectivitySheet({super.key, required this.proxyName});

  @override
  ConsumerState<ProxyConnectivitySheet> createState() =>
      _ProxyConnectivitySheetState();
}

class _ProxyConnectivitySheetState
    extends ConsumerState<ProxyConnectivitySheet> {
  final _checks = <ServiceTarget, ServiceCheck>{};
  final _running = <ServiceTarget>{};
  int _generation = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_checkAll());
  }

  void _recheck() {
    setState(() {
      _checks.clear();
      _running.clear();
      _loading = true;
    });
    unawaited(_checkAll());
  }

  Future<void> _checkAll() async {
    final generation = ++_generation;
    final core = ref.read(coreHandlerProvider);
    final queue = ServiceTarget.values.iterator;
    Future<void> work() async {
      while (mounted && generation == _generation && queue.moveNext()) {
        await _check(core, queue.current, generation);
      }
    }

    await Future.wait([for (var i = 0; i < _parallelChecks; i++) work()]);
    if (mounted && generation == _generation) {
      setState(() => _loading = false);
    }
  }

  Future<void> _check(
    CoreController core,
    ServiceTarget target,
    int generation,
  ) async {
    _running.add(target);
    ServiceCheck? check;
    try {
      final checks = await checkServices(
        core,
        proxyName: widget.proxyName,
        targets: [target],
      );
      check = checks[target];
    } catch (_) {
      check = null;
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _running.remove(target);
      _checks[target] = check ?? const ServiceCheck(ServiceProbeStatus.failed);
    });
  }

  String _textOf(
    AppLocalizations l10n,
    ServiceTarget target, {
    required bool hideIp,
  }) {
    final check = _checks[target];
    if (check == null) {
      return _running.contains(target) ? l10n.loading : l10n.servicePending;
    }
    return [
      _statusLabel(l10n, check.status),
      ?check.region?.toUpperCase(),
      if (check.delay case final delay?) '$delay ms',
      if (check.ip case final ip?) hideIp ? IpQualityText.mask : ip,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    return ProxyInspectSheet(
      title: l10n.proxyConnectivityCheck,
      isLoading: _loading,
      onRefresh: _recheck,
      children: [
        generateSection(
          items: [
            ProxyInspectRow(title: l10n.proxyNode, value: widget.proxyName),
          ],
        ),
        generateSection(
          title: l10n.serviceStatus,
          items: [
            for (final target in ServiceTarget.values)
              ProxyInspectRow(
                title: target.label,
                value: _textOf(l10n, target, hideIp: hideIp),
              ),
          ],
        ),
      ],
    );
  }
}
