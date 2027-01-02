import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/ip_quality/ip_quality.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ip_info_lookup.dart';

final _sharedLookup = IpInfoLookup.withHttpClient(HttpClient.new);

const _valueGap = 24.0;

class IpInfoEntry extends StatelessWidget {
  final String title;
  final String ip;
  final String value;
  final IpDetails known;

  const IpInfoEntry({
    super.key,
    required this.title,
    required this.ip,
    required this.value,
    this.known = const IpDetails(),
  });

  @override
  Widget build(BuildContext context) {
    final address = ipOfEndpoint(ip);
    if (address == null) {
      return DetailRow.text(title: title, value: value, copyable: true);
    }
    return DecorationListItem(
      onPressed: () => unawaited(
        showNestedSheet<void>(
          context,
          builder: (_) => IpInfoSheet(
            ip: address,
            endpoint: value,
            known: known,
            lookup: _sharedLookup,
          ),
        ),
      ),
      horizontalTitleGap: _valueGap,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: DefaultTextStyle.merge(
        textAlign: TextAlign.end,
        style: context.listValueStyle.toTabular,
        child: Text(value),
      ),
    );
  }
}

class IpInfoSheet extends ConsumerStatefulWidget {
  final String ip;
  final String endpoint;
  final IpDetails known;
  final IpInfoLookup lookup;

  const IpInfoSheet({
    super.key,
    required this.ip,
    required this.endpoint,
    required this.known,
    required this.lookup,
  });

  @override
  ConsumerState<IpInfoSheet> createState() => _IpInfoSheetState();
}

class _IpInfoSheetState extends ConsumerState<IpInfoSheet> {
  late final IpCategory? _category = classifyIp(widget.ip);
  IpDetails? _found;
  var _loading = false;
  var _attempted = false;
  var _generation = 0;
  IpInfoCancelToken? _cancelToken;

  bool get _public => _category == IpCategory.public;

  @override
  void initState() {
    super.initState();
    _found = widget.lookup.cached(widget.ip);
  }

  @override
  void dispose() {
    _generation++;
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _queryOnline() async {
    if (!_public || _loading) return;
    _cancelToken?.cancel();
    final token = IpInfoCancelToken();
    _cancelToken = token;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _attempted = true;
    });
    final found = await widget.lookup.lookup(widget.ip, cancelToken: token);
    if (!mounted || generation != _generation || token.isCancelled) return;
    setState(() {
      _found = found;
      _loading = false;
    });
  }

  Widget _field(
    String title,
    String? value, {
    String? copyValue,
    bool allowCopy = true,
  }) {
    final l10n = context.appLocalizations;
    final target = copyValue ?? value;
    return DecorationListItem(
      title: Text(title),
      subtitle: EmojiText(
        value ?? (_loading ? l10n.loading : l10n.kirz_ipInfoUnavailable),
      ),
      onPressed: target == null || !allowCopy
          ? null
          : () => unawaited(dialogs.copy(target)),
    );
  }

  String? _regionDisplay(IpDetails details) {
    final region = details.region;
    final code = details.countryCode;
    if (region == null || code == null || code.length != 2) return region;
    return '${code.countryFlagEmoji} $region';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final details = _found?.orElse(widget.known) ?? widget.known;
    final failed = _public && _attempted && !_loading && _found == null;
    final note = switch (_category) {
      IpCategory.tun => l10n.kirz_ipInfoTun,
      IpCategory.local || null => l10n.kirz_ipInfoLocal,
      IpCategory.public when failed => l10n.kirz_ipInfoFailed,
      IpCategory.public when _found != null => l10n.detectionTip,
      IpCategory.public => l10n.kirz_ipInfoLocalOnlyHint,
    };
    final showOrg = details.org != null && details.org != details.isp;
    return Scaffold(
      title: l10n.kirz_ipInfoTitle,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.copy,
          tooltip: l10n.kirz_ipInfoCopyEndpoint,
          onPressed: hideIp
              ? null
              : () => unawaited(dialogs.copy(widget.endpoint)),
        ),
        if (failed)
          IconButtonData(
            glyph: AppGlyphs.refresh,
            tooltip: l10n.retry,
            onPressed: () => unawaited(_queryOnline()),
          ),
      ],
      body: ListTextScope(
        scale: ListTextScale.compact,
        child: SectionsView(
          shrinkWrap: true,
          children: [
            generateSection(
              footer: note,
              last: true,
              items: [
                if (_public) ...[
                  DecorationListItem(
                    leading: GlyphIcon(
                      AppGlyphs.lookup,
                      color: context.colorScheme.primary,
                    ),
                    title: Text(l10n.kirz_ipInfoOnlineLookup),
                    subtitle: Text(l10n.kirz_ipInfoOnlineLookupNotice),
                    trailing: _loading
                        ? const ActivityIndicator(size: 20)
                        : null,
                    onPressed: _loading
                        ? null
                        : () => unawaited(_queryOnline()),
                  ),
                  DecorationListItem(
                    leading: GlyphIcon(
                      AppGlyphs.radar,
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                    title: Text(l10n.kirz_proxyPurityCheck),
                    subtitle: Text(l10n.kirz_ipInfoPurityNotice),
                    onPressed: () =>
                        unawaited(showIpQualitySheet(context, ip: widget.ip)),
                  ),
                ],
                _field(
                  l10n.ipAddress,
                  hideIp ? IpQualityText.mask : widget.ip,
                  allowCopy: !hideIp,
                ),
                _field(
                  l10n.kirz_ipInfoRegion,
                  _regionDisplay(details),
                  copyValue: details.region,
                ),
                _field(l10n.kirz_ipInfoCity, details.locationLabel),
                _field(l10n.ipAsn, details.asn),
                _field(l10n.kirz_ipInfoIsp, details.isp),
                if (showOrg) _field(l10n.ipOrganization, details.org),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
