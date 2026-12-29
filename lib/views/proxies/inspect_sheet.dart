import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

/// A sheet that asks about one proxy as it opens and again on request.
class ProxyInspectSheet extends StatelessWidget {
  final String title;
  final bool isLoading;
  final VoidCallback onRefresh;
  final List<Widget> children;

  const ProxyInspectSheet({
    super.key,
    required this.title,
    required this.isLoading,
    required this.onRefresh,
    required this.children,
  });

  static void show(BuildContext context, Widget sheet) {
    unawaited(showNestedSheet<void>(context, builder: (_) => sheet));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      title: title,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: context.appLocalizations.retry,
          isLoading: isLoading,
          onPressed: isLoading ? null : onRefresh,
        ),
      ],
      body: ListTextScope(
        scale: ListTextScale.compact,
        child: SectionsView(shrinkWrap: true, children: children),
      ),
    );
  }
}

class ProxyInspectRow extends StatelessWidget {
  final String title;
  final String value;
  final Glyph? glyph;
  final VoidCallback? onPressed;

  const ProxyInspectRow({
    super.key,
    required this.title,
    required this.value,
    this.glyph,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final glyph = this.glyph;
    return DecorationListItem(
      title: Text(title),
      subtitle: EmojiText(value),
      leading: glyph == null
          ? null
          : GlyphIcon(glyph, color: context.colorScheme.onSurfaceVariant),
      onPressed: onPressed,
    );
  }
}
