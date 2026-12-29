import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/features/ip_quality/ip_quality.dart';
import 'package:fl_clash/features/ip_quality/ip_score.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inspect_sheet.dart';

class ProxyPuritySheet extends ConsumerStatefulWidget {
  final String proxyName;

  const ProxyPuritySheet({super.key, required this.proxyName});

  @override
  ConsumerState<ProxyPuritySheet> createState() => _ProxyPuritySheetState();
}

class _ProxyPuritySheetState extends ConsumerState<ProxyPuritySheet> {
  bool _loading = true;
  String? _ip;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(refresh: false));
  }

  void _reload() {
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_load(refresh: true));
  }

  Future<void> _load({required bool refresh}) async {
    final core = ref.read(coreHandlerProvider);
    String? ip;
    String? error;
    try {
      final result = await lookupOutboundIp(core, widget.proxyName);
      final found = parseOutboundIp(result)?.ip;
      ip = found == null || found.isEmpty ? null : found;
    } catch (e) {
      error = userFacingErrorMessage(e, currentAppLocalizations);
    }
    if (!mounted) return;
    if (refresh && ip != null) {
      ref.invalidate(ipQualityProvider(ip));
    }
    setState(() {
      _loading = false;
      _ip = ip;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final ip = _loading ? null : _ip;
    final result = ip == null ? null : ref.watch(ipQualityProvider(ip));
    final quality = result?.value;
    final scoring = result?.isLoading ?? false;
    final failed = result != null && quality == null && !scoring;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final asn = quality?.asn;
    final String shown;
    if (_loading) {
      shown = appLocalizations.loading;
    } else if (ip == null) {
      shown = _error ?? appLocalizations.proxyOutboundIpFailed;
    } else {
      shown = hideIp ? IpQualityText.mask : ip;
    }
    return ProxyInspectSheet(
      title: appLocalizations.proxyPurityCheck,
      isLoading: _loading || scoring,
      onRefresh: _reload,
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
              onPressed: ip == null ? null : () => dialogs.copy(ip),
            ),
            if (quality?.organization case final organization?)
              ProxyInspectRow(
                title: appLocalizations.ipOrganization,
                value: organization,
              ),
            if (asn != null)
              ProxyInspectRow(title: appLocalizations.ipAsn, value: 'AS$asn'),
          ],
        ),
        if (result != null) ...[
          const SizedBox(height: infoSectionContentGap),
          IpScoreDial(quality: quality, failed: failed),
          if (!failed) IpScoreBreakdown(quality: quality),
          ListFooter(text: appLocalizations.detectionTip, last: true),
        ],
      ],
    );
  }
}
