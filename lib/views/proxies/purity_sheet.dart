import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/connection/ip_info_lookup.dart';
import 'package:fl_clash/features/ip_quality/ip_quality_text.dart';
import 'package:fl_clash/features/ip_quality/ip_score.dart';
import 'package:fl_clash/features/ip_quality/labels.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inspect_sheet.dart';

enum PurityChainRejection {
  emptyTarget,
  directTarget,
  emptyChains,
  directFallback,
}

bool _isBlockedPurityHop(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return true;
  final upper = trimmed.toUpperCase();
  return upper == dnsDirect ||
      reservedCustomProxyNames.contains(upper) ||
      reservedCustomProxyNames.contains(trimmed);
}

PurityChainRejection? validatePurityChains({
  required String proxyName,
  required List<String> chains,
}) {
  final target = proxyName.trim();
  if (target.isEmpty) {
    return PurityChainRejection.emptyTarget;
  }
  if (_isBlockedPurityHop(target)) {
    return PurityChainRejection.directTarget;
  }
  if (chains.isEmpty) {
    return PurityChainRejection.emptyChains;
  }
  for (final hop in chains) {
    final normalized = hop.trim();
    if (normalized.isEmpty) {
      return PurityChainRejection.emptyChains;
    }
    if (_isBlockedPurityHop(normalized)) {
      return PurityChainRejection.directFallback;
    }
  }
  return null;
}

List<String> resolvePurityChains(String proxyName, List<Group> groups) {
  final target = proxyName.trim();
  if (target.isEmpty) return const [];
  final byProxyName = <String, Proxy>{
    for (final group in groups)
      for (final proxy in group.all) proxy.name: proxy,
  };
  final visited = <String>{};
  final hops = <String>[];
  String? current = target;
  while (current != null && current.isNotEmpty && visited.add(current)) {
    final group = groups.getGroup(current);
    if (group != null) {
      hops.add(group.name);
      final next = group.realNow.trim();
      if (next.isEmpty) {
        return const [];
      }
      current = next;
      continue;
    }
    hops.add(current);
    final dialer = byProxyName[current]?.dialerProxy?.trim();
    if (dialer == null || dialer.isEmpty) {
      break;
    }
    current = dialer;
  }
  return hops.reversed.toList();
}

class ProxyPuritySheet extends ConsumerStatefulWidget {
  final String proxyName;
  final List<String>? chains;

  const ProxyPuritySheet({super.key, required this.proxyName, this.chains});

  @override
  ConsumerState<ProxyPuritySheet> createState() => _ProxyPuritySheetState();
}

class _ProxyPuritySheetState extends ConsumerState<ProxyPuritySheet> {
  late final OutboundIpProbe _probe;
  String? _watchedNode;

  @override
  void initState() {
    super.initState();
    _probe = ref.read(outboundIpProbeProvider.notifier);
  }

  @override
  void dispose() {
    _syncWatch(null);
    super.dispose();
  }

  void _syncWatch(String? node) {
    final previous = _watchedNode;
    if (previous == node) return;
    _watchedNode = node;
    if (previous != null) {
      _probe.unwatch(previous);
    }
    if (node != null) {
      _probe.watch(node);
    }
  }

  void _reload(String? ip) {
    final node = _watchedNode;
    if (node == null) return;
    _probe.refresh([node]);
    if (ip != null && isPublicIp(ip)) {
      ref.read(ipQualityProvider(ip).notifier).refresh();
    }
  }

  String _rejectionText(
    BuildContext context,
    PurityChainRejection rejection,
  ) {
    final l10n = context.appLocalizations;
    return switch (rejection) {
      PurityChainRejection.emptyTarget ||
      PurityChainRejection.emptyChains => l10n.kirz_proxyPurityEmptyChains,
      PurityChainRejection.directTarget ||
      PurityChainRejection.directFallback =>
        l10n.kirz_proxyPurityDirectBlocked,
    };
  }

  List<Widget> _buildQualitySections(
    BuildContext context, {
    required IpQuality? quality,
    required bool failed,
    required List<IpQualityFailure>? failures,
  }) {
    final appLocalizations = context.appLocalizations;
    return [
      const SizedBox(height: infoSectionContentGap),
      IpScoreDial(quality: quality, failed: failed),
      if (!failed) IpScoreBreakdown(quality: quality),
      if (failed && failures != null && failures.isNotEmpty)
        generateSection(
          title: appLocalizations.ipQualitySources,
          items: [
            for (final failure in failures)
              DetailRow(
                title: failure.source.label,
                value: Text(failure.status.label(context)),
              ),
          ],
        ),
      ListFooter(text: appLocalizations.detectionTip, last: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final hasCore = ref.watch(coreHasConfigProvider);
    final groups = ref.watch(groupsProvider);
    final chains =
        widget.chains ?? resolvePurityChains(widget.proxyName, groups);
    final rejection = validatePurityChains(
      proxyName: widget.proxyName,
      chains: chains,
    );
    final canProbe = hasCore && rejection == null;
    _syncWatch(canProbe ? widget.proxyName.trim() : null);

    final entry = canProbe
        ? ref.watch(
            outboundIpProbeProvider.select(
              (exits) => exits[widget.proxyName.trim()],
            ),
          )
        : null;
    final ipInfo = entry?.found;
    final probing =
        canProbe && (entry == null || entry.state == ProbeState.asking);
    final rawIp = ipInfo?.ip.trim() ?? '';
    final ip = !probing && isPublicIp(rawIp) ? rawIp : null;

    final check = ip == null ? null : ref.watch(ipQualityProvider(ip));
    final rawQuality = check?.quality;
    final quality = rawQuality != null && rawQuality.ip == ip
        ? rawQuality
        : null;
    final scoring = check != null && check.isLoading && quality == null;
    final failed = check != null && quality == null && !check.isLoading;

    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final country = ipInfo?.countryCode.trim().toUpperCase() ?? '';
    final countryDisplay = country.length == 2
        ? '${country.countryFlagEmoji} $country'
        : country;
    final showChains =
        canProbe &&
        chains.isNotEmpty &&
        (chains.length > 1 || chains.first != widget.proxyName.trim());

    final shown = !hasCore
        ? appLocalizations.coreUnavailableTip
        : rejection != null
        ? _rejectionText(context, rejection)
        : probing
        ? appLocalizations.loading
        : ip == null
        ? appLocalizations.kirz_proxyOutboundIpFailed
        : hideIp
        ? IpQualityText.mask
        : ip;

    return ProxyInspectSheet(
      title: appLocalizations.kirz_proxyPurityCheck,
      isLoading: probing || scoring,
      onRefresh: canProbe ? () => _reload(ip) : null,
      children: [
        generateSection(
          items: [
            ProxyInspectRow(
              title: appLocalizations.proxyNode,
              value: widget.proxyName,
            ),
            ProxyInspectRow(
              title: appLocalizations.outboundIp,
              value: shown,
              onPressed: ip == null || hideIp
                  ? null
                  : () => unawaited(dialogs.copy(ip)),
            ),
            if (canProbe && !probing && countryDisplay.isNotEmpty)
              ProxyInspectRow(
                title: appLocalizations.kirz_ipInfoRegion,
                value: countryDisplay,
              ),
            if (!probing && showChains)
              ProxyInspectRow(
                title: appLocalizations.connectionPath,
                value: chains.reversed.join(' → '),
              ),
            if (quality?.organization case final organization?)
              ProxyInspectRow(
                title: appLocalizations.ipOrganization,
                value: organization,
              ),
            if (quality?.asn case final asn?)
              ProxyInspectRow(title: appLocalizations.ipAsn, value: 'AS$asn'),
          ],
        ),
        if (check != null)
          ..._buildQualitySections(
            context,
            quality: quality,
            failed: failed,
            failures: check.failures,
          ),
      ],
    );
  }
}
