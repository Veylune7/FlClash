import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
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

Future<String> _shareLinkOf(CoreController core, JsonMap definition) async {
  try {
    final links = await core.api.encodeLinks([definition]);
    return links.firstOrNull ?? '';
  } catch (_) {
    return '';
  }
}

class _ProxyConfigInfoSheetState extends ConsumerState<ProxyConfigInfoSheet> {
  bool _loading = true;
  String? _yaml;
  String _link = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  void _reload() {
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    final core = ref.read(coreHandlerProvider);
    String? encoded;
    var link = '';
    String? error;
    try {
      final definition = await core.api.proxyDefinition(widget.proxyName);
      if (definition != null) {
        encoded = yaml.encode(definition);
        link = await _shareLinkOf(core, definition);
      }
    } catch (e) {
      error = userFacingErrorMessage(e, currentAppLocalizations);
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _yaml = encoded;
      _link = link;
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

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final content = _yaml;
    final hasLink = !_loading && _link.isNotEmpty;
    final title = appLocalizations.proxyConfigInfo;
    return ProxyInspectSheet(
      title: title,
      isLoading: _loading,
      onRefresh: _reload,
      children: [
        generateSection(
          footer: hasLink ? appLocalizations.proxyConfigTapToCopy : null,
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
                value: _error ?? appLocalizations.proxyConfigUnavailable,
                onPressed: _reload,
              )
            else ...[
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
                onPressed: () => dialogs.copy(content),
              ),
              ProxyInspectRow(
                title: appLocalizations.proxyShareLink,
                value: hasLink
                    ? _link
                    : appLocalizations.proxyShareLinkUnavailable,
                glyph: AppGlyphs.link,
                onPressed: hasLink ? () => dialogs.copy(_link) : null,
              ),
              if (hasLink && !QrCodeView.fits(_link))
                ProxyInspectRow(
                  title: appLocalizations.qrcode,
                  value: appLocalizations.qrcodeTooLongTip,
                ),
            ],
          ],
        ),
        if (hasLink && QrCodeView.fits(_link)) ...[
          ListHeader(title: appLocalizations.qrcode),
          Center(child: QrCodeView(data: _link, size: 220)),
        ],
      ],
    );
  }
}
