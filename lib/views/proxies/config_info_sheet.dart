import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/ip_quality/ip_quality_text.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'inspect_sheet.dart';

class ProxyConfigInfoSheet extends ConsumerStatefulWidget {
  final String proxyName;

  const ProxyConfigInfoSheet({super.key, required this.proxyName});

  @override
  ConsumerState<ProxyConfigInfoSheet> createState() =>
      _ProxyConfigInfoSheetState();
}

class _ProxyConfigInfoSheetState extends ConsumerState<ProxyConfigInfoSheet> {
  var _generation = 0;
  var _loading = true;
  var _revealed = false;
  String? _yaml;
  var _link = '';
  String? _linkError;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (ref.read(coreHasConfigProvider)) {
      unawaited(_load());
    } else {
      _loading = false;
      _error = currentAppLocalizations.coreUnavailableTip;
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  void _reload() {
    setState(() {
      _loading = true;
      _revealed = false;
      _yaml = null;
      _link = '';
      _linkError = null;
      _error = null;
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (!ref.read(coreHasConfigProvider)) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _yaml = null;
        _link = '';
        _linkError = null;
        _error = currentAppLocalizations.coreUnavailableTip;
      });
      return;
    }
    final core = ref.read(coreHandlerProvider);
    String? encoded;
    var link = '';
    String? linkError;
    String? error;
    try {
      final definition = await core.api.proxyDefinition(widget.proxyName);
      if (!mounted || generation != _generation) return;
      if (definition != null) {
        encoded = writeYaml(definition);
        try {
          final links = await core.api.encodeLinks([definition]);
          link = links.firstOrNull?.trim() ?? '';
        } catch (e) {
          linkError = userFacingErrorMessage(e, currentAppLocalizations);
        }
      }
    } catch (e) {
      error = userFacingErrorMessage(e, currentAppLocalizations);
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      _yaml = encoded;
      _link = link;
      _linkError = linkError;
      _error = error;
    });
  }

  void _openYaml(String content) {
    unawaited(
      BaseNavigator.pushOverSheet<void>(
        context,
        EditorPage(
          title: widget.proxyName,
          content: content,
          readOnly: true,
          language: Language.yaml,
          schema: EditorSchema.proxy,
        ),
      ),
    );
  }

  Future<void> _confirmCopy(
    String value, {
    required String title,
    required String warning,
  }) async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      context: context,
      title: title,
      message: TextSpan(text: warning),
      confirmText: appLocalizations.copy,
    );
    if (confirmed == true && mounted) {
      await dialogs.copy(value);
    }
  }

  ({String data, String format})? _qrPayloadOf(String content) {
    if (_link.isNotEmpty) return (data: _link, format: 'URI');
    if (_linkError == null && content.isNotEmpty) {
      return (data: content, format: 'YAML');
    }
    return null;
  }

  List<Widget> _buildSensitiveRows(
    BuildContext context, {
    required String content,
    required bool hasCore,
    required bool hideIp,
    required bool showSensitive,
    required ({String data, String format})? qrPayload,
  }) {
    final appLocalizations = context.appLocalizations;
    if (hideIp) {
      return [
        ProxyInspectRow(
          title: appLocalizations.kirz_proxySensitiveConfig,
          value: IpQualityText.mask,
          glyph: AppGlyphs.eyeOff,
        ),
      ];
    }
    if (!showSensitive) {
      return [
        ProxyInspectRow(
          title: appLocalizations.kirz_proxySensitiveConfig,
          value: appLocalizations.kirz_proxyShareLinkTapToReveal,
          glyph: AppGlyphs.eye,
          onPressed: () => setState(() => _revealed = true),
        ),
      ];
    }
    final linkError = _linkError;
    final hasLink = _link.isNotEmpty;
    return [
      ProxyInspectRow(
        title: 'YAML',
        value: appLocalizations.preview,
        glyph: AppGlyphs.code,
        onPressed: () => _openYaml(content),
      ),
      ProxyInspectRow(
        title: appLocalizations.copy,
        value: 'YAML',
        glyph: AppGlyphs.copy,
        onPressed: () => unawaited(
          _confirmCopy(
            content,
            title: appLocalizations.kirz_proxyYamlCopyTitle,
            warning: appLocalizations.kirz_proxyYamlCopyWarning,
          ),
        ),
      ),
      if (linkError != null)
        ProxyInspectRow(
          title: appLocalizations.kirz_proxyShareLink,
          value: linkError,
          glyph: AppGlyphs.warning,
          onPressed: hasCore ? _reload : null,
        )
      else if (!hasLink)
        ProxyInspectRow(
          title: appLocalizations.kirz_proxyShareLink,
          value: appLocalizations.kirz_proxyShareLinkUnavailable,
          glyph: AppGlyphs.link,
        )
      else
        ProxyInspectRow(
          title: appLocalizations.kirz_proxyShareLink,
          value: _link,
          glyph: AppGlyphs.link,
          onPressed: () => unawaited(
            _confirmCopy(
              _link,
              title: appLocalizations.kirz_proxyShareLinkCopyTitle,
              warning: appLocalizations.kirz_proxyShareLinkCopyWarning,
            ),
          ),
        ),
      ProxyInspectRow(
        title: appLocalizations.hide,
        value: appLocalizations.kirz_proxySensitiveConfig,
        glyph: AppGlyphs.eyeOff,
        onPressed: () => setState(() => _revealed = false),
      ),
      if (qrPayload != null && !QrCodeView.fits(qrPayload.data))
        ProxyInspectRow(
          title: '${appLocalizations.qrcode} · ${qrPayload.format}',
          value: appLocalizations.qrcodeTooLongTip,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final hasCore = ref.watch(coreHasConfigProvider);
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final content = _yaml;
    final hasContent = !_loading && content != null;
    final showSensitive = hasContent && !hideIp && _revealed;
    final qrPayload = hasContent ? _qrPayloadOf(content) : null;
    final title = appLocalizations.kirz_proxyConfigInfo;
    final footer = showSensitive
        ? appLocalizations.kirz_proxyConfigTapToCopy
        : hasContent && hideIp
        ? appLocalizations.kirz_proxyShareLinkHidden
        : null;
    return ProxyInspectSheet(
      title: title,
      isLoading: _loading,
      onRefresh: hasCore ? _reload : null,
      children: [
        generateSection(
          footer: footer,
          items: [
            ProxyInspectRow(
              title: appLocalizations.proxyNode,
              value: widget.proxyName,
            ),
            if (_loading)
              ProxyInspectRow(title: title, value: appLocalizations.loading)
            else if (content == null)
              ProxyInspectRow(
                title: title,
                value:
                    _error ??
                    (hasCore
                        ? appLocalizations.kirz_proxyConfigUnavailable
                        : appLocalizations.coreUnavailableTip),
                onPressed: hasCore ? _reload : null,
              )
            else
              ..._buildSensitiveRows(
                context,
                content: content,
                hasCore: hasCore,
                hideIp: hideIp,
                showSensitive: showSensitive,
                qrPayload: qrPayload,
              ),
          ],
        ),
        if (showSensitive &&
            qrPayload != null &&
            QrCodeView.fits(qrPayload.data)) ...[
          ListHeader(title: '${appLocalizations.qrcode} · ${qrPayload.format}'),
          Center(child: QrCodeView(data: qrPayload.data, size: 220)),
        ],
      ],
    );
  }
}
