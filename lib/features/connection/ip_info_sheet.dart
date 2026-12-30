import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/ip_quality/ip_quality_text.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ip_info_lookup.dart';

final _sharedLookup = IpInfoLookup((uri) => fetchIpInfo(request.dio, uri));

// The gap DetailRow keeps, so these rows line up with their neighbours.
const _valueGap = 24.0;

/// An address that opens what is known of its IP; [value] holding no IP stays
/// a row to copy.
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
        showSheet<void>(
          context: context,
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

class IpInfoSheet extends StatefulWidget {
  final String ip;
  final String endpoint;
  final IpDetails known;
  final IpInfoLookup lookup;
  final bool? onlineLookupEnabled;

  const IpInfoSheet({
    super.key,
    required this.ip,
    required this.endpoint,
    required this.known,
    required this.lookup,
    this.onlineLookupEnabled,
  });

  @override
  State<IpInfoSheet> createState() => _IpInfoSheetState();
}

class _IpInfoSheetState extends State<IpInfoSheet> {
  late final bool _public = isPublicIp(widget.ip);
  late bool _onlineEnabled = widget.onlineLookupEnabled ?? false;
  IpDetails? _found;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _found = widget.lookup.cached(widget.ip);
    if (widget.onlineLookupEnabled != null) {
      if (_public && _onlineEnabled && _found == null) {
        _loading = true;
        unawaited(_load());
      }
    } else if (_public) {
      unawaited(_loadPreference());
    }
  }

  Future<void> _loadPreference() async {
    final enabled = await preferences.getIpInfoOnlineLookupEnabled();
    if (!mounted) return;
    setState(() {
      _onlineEnabled = enabled;
      if (enabled && _found == null) {
        _loading = true;
      }
    });
    if (enabled && _found == null) {
      unawaited(_load());
    }
  }

  Future<void> _toggleOnlineLookup(bool enabled) async {
    setState(() {
      _onlineEnabled = enabled;
      if (enabled && _public && _found == null) {
        _loading = true;
      } else if (!enabled) {
        _loading = false;
      }
    });
    await preferences.setIpInfoOnlineLookupEnabled(enabled);
    if (!mounted) return;
    if (enabled && _public && _found == null) {
      unawaited(_load());
    }
  }

  void _retry() {
    if (!_onlineEnabled || !_public) return;
    setState(() => _loading = true);
    unawaited(_load());
  }

  Future<void> _load() async {
    final found = await widget.lookup.lookup(widget.ip);
    if (!mounted) return;
    setState(() {
      _found = found;
      _loading = false;
    });
  }

  Widget _field(String title, String? value, {bool allowCopy = true}) {
    final l10n = context.appLocalizations;
    return DecorationListItem(
      title: Text(title),
      subtitle: Text(
        value ?? (_loading ? l10n.loading : l10n.ipInfoUnavailable),
      ),
      onPressed: value == null || !allowCopy ? null : () => dialogs.copy(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final details = _onlineEnabled
        ? (_found?.orElse(widget.known) ?? widget.known)
        : widget.known;
    final failed = _public && _onlineEnabled && !_loading && _found == null;
    final note = !_public
        ? l10n.ipInfoLocal
        : !_onlineEnabled
        ? '仅显示内核本地 GeoIP 信息；开启在线查询后可向 api.ipquery.io / ipwho.is 补全城市与运营商。'
        : failed
        ? l10n.ipInfoFailed
        : l10n.detectionTip;
    return Consumer(
      builder: (context, ref, _) {
        final hideIp =
            _public &&
            ref.watch(appSettingProvider.select((state) => state.hideIp));
        return Scaffold(
          title: l10n.ipInfoTitle,
          iconActions: [
            IconButtonData(
              glyph: AppGlyphs.copy,
              tooltip: l10n.ipInfoCopyEndpoint,
              onPressed: hideIp ? null : () => dialogs.copy(widget.endpoint),
            ),
            if (failed)
              IconButtonData(
                glyph: AppGlyphs.refresh,
                tooltip: l10n.retry,
                onPressed: _retry,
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
                    if (_public)
                      ListItem.toggle(
                        title: const Text('在线查询 IP 详情'),
                        subtitle: const Text('默认关闭，开启后向第三方查询城市与运营商'),
                        value: _onlineEnabled,
                        onChanged: (value) =>
                            unawaited(_toggleOnlineLookup(value)),
                      ),
                    _field(
                      l10n.ipAddress,
                      hideIp ? IpQualityText.mask : widget.ip,
                      allowCopy: !hideIp,
                    ),
                    _field(l10n.ipInfoRegion, details.region),
                    _field(l10n.ipInfoCity, details.city),
                    _field(l10n.ipAsn, details.asn),
                    _field(l10n.ipInfoIsp, details.isp),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
