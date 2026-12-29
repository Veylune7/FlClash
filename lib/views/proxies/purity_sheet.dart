import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/features/ip_quality/ip_quality.dart';
import 'package:fl_clash/features/ip_quality/ip_score.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inspect_sheet.dart';

const _purityProbeTimeout = Duration(seconds: 8);
const _ipApiComUrl = 'http://ip-api.com/json?fields=status,query,countryCode';
const _preferredNonCloudflareUrls = [
  'https://ipinfo.io/json',
  'https://api.ipquery.io/?format=json',
  'https://get.geojs.io/v1/ip/geo.json',
  'https://ipwho.is',
  'https://api.country.is',
  'https://api.ip.sb/geoip',
  'https://ident.me/json',
];

IpInfo _fromIpApiComJson(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('invalid json');
  }
  if (decoded['status'] != 'success') {
    throw const FormatException('ip-api request failed');
  }
  final ip = decoded['query'];
  if (ip is! String || ip.isEmpty) {
    throw const FormatException('missing ip');
  }
  final countryCode = decoded['countryCode'];
  return IpInfo(
    ip: ip,
    countryCode: countryCode is String ? countryCode : '',
  );
}

final Map<String, IpInfo Function(String)> purityOutboundIpSources = {
  _ipApiComUrl: _fromIpApiComJson,
  for (final url in _preferredNonCloudflareUrls)
    if (ipInfoSources[url] case final parser?) url: parser,
  for (final entry in ipInfoSources.entries)
    if (!_preferredNonCloudflareUrls.contains(entry.key))
      entry.key: entry.value,
};

IpInfo? parsePurityOutboundIp(
  OutboundIpResult result, {
  required String proxyName,
}) {
  if (result.error != null || result.body.isEmpty) {
    return null;
  }
  if (proxyName != directOutbound &&
      result.chains.isNotEmpty &&
      result.chains.first == directOutbound) {
    return null;
  }
  final parse = purityOutboundIpSources[result.url];
  if (parse == null) {
    return null;
  }
  try {
    final info = parse(result.body);
    return info.ip.isEmpty ? null : info;
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}

class ProxyPuritySheet extends ConsumerStatefulWidget {
  final String proxyName;

  const ProxyPuritySheet({super.key, required this.proxyName});

  @override
  ConsumerState<ProxyPuritySheet> createState() => _ProxyPuritySheetState();
}

class _ProxyPuritySheetState extends ConsumerState<ProxyPuritySheet> {
  int _generation = 0;
  bool _loading = true;
  IpInfo? _info;
  String? _sourceHost;
  List<String> _chains = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(refresh: false));
  }

  void _reload() {
    setState(() {
      _loading = true;
      _info = null;
      _sourceHost = null;
      _chains = const [];
      _error = null;
    });
    unawaited(_load(refresh: true));
  }

  Future<void> _load({required bool refresh}) async {
    final generation = ++_generation;
    final core = ref.read(coreHandlerProvider);
    IpInfo? info;
    String? sourceHost;
    var chains = const <String>[];
    String? error;
    try {
      final result = await core.api.probeOutboundIp(
        OutboundIpParams(
          proxyName: widget.proxyName,
          urls: purityOutboundIpSources.keys.toList(),
          timeout: _purityProbeTimeout.inMilliseconds,
        ),
      );
      if (result.error == probeErrorTimeout) {
        error = currentAppLocalizations.timeout;
      } else {
        info = parsePurityOutboundIp(result, proxyName: widget.proxyName);
        if (info != null) {
          final host = Uri.tryParse(result.url)?.host ?? '';
          sourceHost = host.isEmpty ? null : host;
          chains = result.chains;
        }
      }
    } catch (e) {
      error = userFacingErrorMessage(e, currentAppLocalizations);
    }
    if (!mounted || generation != _generation) return;
    final ip = info?.ip;
    if (refresh && ip != null) {
      ref.invalidate(ipQualityProvider(ip));
    }
    setState(() {
      _loading = false;
      _info = info;
      _sourceHost = sourceHost;
      _chains = chains;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final ip = _loading ? null : _info?.ip;
    final result = ip == null ? null : ref.watch(ipQualityProvider(ip));
    final quality = result?.value;
    final scoring = result?.isLoading ?? false;
    final failed = result != null && quality == null && !scoring;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final asn = quality?.asn;
    final country = _info?.countryCode.trim().toUpperCase();
    final sourceSummary = [
      if (_sourceHost case final host?) host,
      if (country != null && country.isNotEmpty) country,
    ].join(' · ');
    final showChains =
        _chains.isNotEmpty &&
        (_chains.length > 1 || _chains.first != widget.proxyName);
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
            if (!_loading && sourceSummary.isNotEmpty)
              ProxyInspectRow(
                title: appLocalizations.source,
                value: sourceSummary,
              ),
            if (!_loading && showChains)
              ProxyInspectRow(
                title: appLocalizations.connectionPath,
                value: _chains.reversed.join(' → '),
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
