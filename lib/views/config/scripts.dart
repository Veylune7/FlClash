import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/script_lock.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ScriptsView extends ConsumerStatefulWidget {
  const ScriptsView({super.key});

  @override
  ConsumerState<ScriptsView> createState() => _ScriptsViewState();
}

class _ScriptsViewState extends ConsumerState<ScriptsView> {
  late final _scriptsAction = ref.read(scriptsActionProvider.notifier);

  Future<void> _handleDelete(Script script) async {
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(
        text: appLocalizations.deleteTip(appLocalizations.script),
      ),
      destructive: true,
      confirmText: appLocalizations.delete,
    );
    if (res != true || !mounted) {
      return;
    }
    await globalState.safeRun(() => _scriptsAction.deleteScript(script.id));
  }

  Widget _buildContent(List<Script> scripts, {required bool isLoading}) {
    final appLocalizations = context.appLocalizations;
    return NullStatusSwitcher(
      isLoading: isLoading,
      isEmpty: scripts.isEmpty,
      nullStatus: NullStatus(
        illustration: NullStatusIllustration.scripts,
        label: appLocalizations.nullTip(appLocalizations.script),
      ),
      child: PrismReorderableListView(
        padding: context.listInsets
            .page(top: 16, bottom: 16)
            .copyWith(
              top: context.contentTopPadding,
              bottom: 16 + context.bottomInset,
            ),
        itemCount: scripts.length,
        itemBuilder: (_, index) => _buildItem(scripts, index),
        proxyDecorator: (_, index, animation) {
          return commonProxyDecorator(
            _buildItem(scripts, index),
            index,
            animation,
          );
        },
        onReorderItem: ref.read(scriptsProvider.notifier).order,
      ),
    );
  }

  List<PopupMenuItem> _buildMenuItems(Script script, {required bool isLocked}) {
    final appLocalizations = context.appLocalizations;
    return [
      PopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.edit,
        onPressed: () => _handleToEditor(script),
      ),
      PopupMenuItem(
        glyph: isLocked ? AppGlyphs.lockOpen : AppGlyphs.lock,
        label: isLocked ? '解锁脚本' : '锁定脚本',
        subtitle: isLocked ? '恢复参与全部更新与自动更新' : '跳过全部更新与自动更新',
        onPressed: () => unawaited(_handleToggleLock(script)),
      ),
      if (script.url != null) ...[
        PopupMenuItem(
          glyph: AppGlyphs.link,
          label: appLocalizations.url,
          onPressed: () => _handleEditUrl(script),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.sync,
          label: appLocalizations.sync,
          onPressed: () => _handleUpdate(script),
        ),
      ],
      PopupMenuItem(
        danger: true,
        glyph: AppGlyphs.delete,
        label: appLocalizations.delete,
        onPressed: () => _handleDelete(script),
      ),
    ];
  }

  Widget _buildItem(List<Script> scripts, int index) {
    final script = scripts[index];
    return SortableItem(
      key: ValueKey(script.id),
      index: index,
      child: Consumer(
        builder: (_, ref, child) {
          final isUpdating = ref.watch(isUpdatingProvider(script.updatingKey));
          final isLocked = ref.watch(
            lockedScriptIdsProvider.select((ids) => ids.contains(script.id)),
          );
          return ContextMenuRegion(
            menuItems: isUpdating
                ? null
                : _buildMenuItems(script, isLocked: isLocked),
            child: child!,
          );
        },
        child: ItemPositionProvider(
          position: ItemPosition.get(index, scripts.length),
          child: DecorationListItem(
            contentPadding: EdgeInsetsDirectional.only(
              start: context.listInsets.leading,
            ),
            title: Text(
              script.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              script.url != null
                  ? context.appLocalizations.remote
                  : context.appLocalizations.local,
              style: context.listCaptionStyle,
            ),
            trailing: _ScriptTrailing(script: script),
            onPressed: () {
              _handleToEditor(script);
            },
          ),
        ),
      ),
    );
  }

  Future<void> _handleToggleLock(Script script) async {
    final locked = await ref
        .read(lockedScriptIdsProvider.notifier)
        .toggle(script.id);
    if (!mounted) {
      return;
    }
    dialogs.showBanner(
      locked ? '已锁定脚本，将跳过全部更新与自动更新' : '已解锁脚本，将参与全部更新与自动更新',
    );
  }

  Future<void> _toggleScriptLockInEditor(WidgetRef ref, int scriptId) async {
    final locked = await ref
        .read(lockedScriptIdsProvider.notifier)
        .toggle(scriptId);
    dialogs.showBanner(
      locked ? '已锁定脚本，将跳过全部更新与自动更新' : '已解锁脚本，将参与全部更新与自动更新',
    );
  }

  void _notifyCustomProxyConfigsPreserved() {
    dialogs.showBanner(
      '已更新，并保留本地 customProxyConfigs 配置',
      level: BannerLevel.success,
    );
  }

  Future<void> _handleEditUrl(Script script) async {
    final url = await dialogs.showUrlInput(
      title: context.appLocalizations.url,
      value: script.url ?? '',
    );
    if (url == null || url == script.url || !mounted) return;
    final isLocked = await ref
        .read(lockedScriptIdsProvider.notifier)
        .isLocked(script.id);
    if (!mounted) return;
    if (isLocked) {
      final confirmed = await dialogs.showMessage(
        title: '脚本已锁定',
        message: TextSpan(
          text: '「${script.label}」当前已锁定。更改远程地址会立即从新地址拉取内容覆盖本地，是否继续？',
        ),
        confirmText: '继续更新',
      );
      if (confirmed != true || !mounted) {
        return;
      }
    }
    final saved = await globalState.safeRun(
      () => _scriptsAction.changeUrl(
        script,
        url,
        force: isLocked,
        onCustomProxyConfigsPreserved: _notifyCustomProxyConfigsPreserved,
      ),
      title: script.label,
    );
    if (saved == false && mounted) {
      dialogs.showBanner(context.appLocalizations.updateFailed);
    }
  }

  Future<void> _handleUpdate(Script script) async {
    final isLocked = await ref
        .read(lockedScriptIdsProvider.notifier)
        .isLocked(script.id);
    if (!mounted) {
      return;
    }
    if (isLocked) {
      final confirmed = await dialogs.showMessage(
        title: '脚本已锁定',
        message: TextSpan(
          text: '「${script.label}」当前已锁定，不会随全部更新或自动更新刷新。是否仍要手动从远程更新？',
        ),
        confirmText: '继续更新',
      );
      if (confirmed != true || !mounted) {
        return;
      }
    }
    await globalState.safeRun(
      () => _scriptsAction.updateScript(
        script,
        force: isLocked,
        onCustomProxyConfigsPreserved: _notifyCustomProxyConfigsPreserved,
      ),
      title: script.label,
    );
  }

  List<Script> get _scripts => ref.read(scriptsProvider).value ?? [];

  String? _validateName(String? value, {Script? script}) {
    final appLocalizations = context.appLocalizations;
    final label = value?.trim() ?? '';
    if (label.isEmpty) {
      return appLocalizations.emptyTip(appLocalizations.name);
    }
    if (_scripts.hasLabel(label, except: script)) {
      return appLocalizations.existsTip(appLocalizations.name);
    }
    return null;
  }

  Future<String?> _showNameDialog({Script? script}) async {
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: appLocalizations.save,
        value: '',
        hintText: appLocalizations.pleaseEnterScriptName,
        inputFormatters: TextInputLimits.limit(TextInputLimits.name),
        validator: (value) => _validateName(value, script: script),
      ),
    );
    return res?.trim().value;
  }

  Future<EditorSaved?> _handleEditorSave(
    String title,
    EditorContent content, {
    Script? script,
  }) async {
    var label = title.trim();
    if (label.isEmpty) {
      final res = await _showNameDialog(script: script);
      if (res == null) {
        return null;
      }
      label = res;
    }
    if (!mounted) return null;
    if (_validateName(label, script: script) case final error?) {
      unawaited(dialogs.showAlert(message: TextSpan(text: error)));
      return null;
    }
    final saved = await globalState.safeRun(
      () async =>
          _scriptsAction.save(label, await content.readText(), id: script?.id),
    );
    return saved == true ? const EditorSaved() : null;
  }

  void _handleToEditor([Script? script]) {
    unawaited(
      BaseNavigator.push(
        context,
        EditorPage(
          titleEditable: true,
          title: script?.label ?? '',
          onSave: (title, content) =>
              _handleEditorSave(title, content, script: script),
          language: Language.javaScript,
          extraIconActionsBuilder: script == null
              ? null
              : (_, editorRef) {
                  final isLocked = editorRef.watch(
                    lockedScriptIdsProvider.select(
                      (ids) => ids.contains(script.id),
                    ),
                  );
                  return [
                    IconButtonData(
                      glyph: isLocked ? AppGlyphs.lock : AppGlyphs.lockOpen,
                      tooltip: isLocked ? '解锁脚本' : '锁定脚本',
                      onPressed: () {
                        unawaited(
                          _toggleScriptLockInEditor(editorRef, script.id),
                        );
                      },
                    ),
                  ];
                },
          load: () async => script == null
              ? CodeForgeDocument.fromText(scriptTemplate)
              : openEditorFile(await script.path, ifMissing: scriptTemplate),
        ),
      ),
    );
  }

  Future<void> _handleImport(
    String content, {
    String? url,
    required String fileName,
  }) async {
    final label = _scripts.uniqueLabel(
      fileName.fileStem,
      fallback: context.appLocalizations.script,
    );
    await globalState.safeRun(
      () => _scriptsAction.save(label, content, url: url),
    );
  }

  Future<void> _handleImportFromUrl() async {
    final appLocalizations = context.appLocalizations;
    final url = await dialogs.showUrlInput(title: appLocalizations.importUrl);
    if (url == null) {
      return;
    }
    final res = await globalState.loadingRun(
      () => request.getTextResponseForUrl(url),
      title: appLocalizations.importUrl,
      tag: LoadingTag.scripts,
    );
    if (res == null || !mounted) {
      return;
    }
    await _handleImport(res.data ?? '', url: url, fileName: url.urlFileName);
  }

  Future<void> _handleImportFromFile() async {
    final file = await globalState.safeRun(picker.pickerFile);
    if (file == null) {
      return;
    }
    final content = await globalState.safeRun(
      () async => utf8.decode(await file.readBytes()),
    );
    if (content != null && mounted) {
      await _handleImport(content, fileName: file.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final scriptsState = ref.watch(scriptsProvider);
    final scripts = scriptsState.value ?? [];
    final isLoading = ref.watch(loadingProvider(LoadingTag.scripts));
    return Scaffold(
      canSort: scripts.length > 1,
      isLoading: isLoading,
      actions: [
        PopupAnchor(
          targetBuilder: (open) {
            return IconButton(
              tooltip: appLocalizations.add,
              onPressed: open,
              icon: const GlyphIcon(AppGlyphs.addCircle),
            );
          },
          popupBuilder: (_) => PopupMenu(
            items: [
              PopupMenuItem(
                glyph: AppGlyphs.compose,
                label: appLocalizations.startFromScratch,
                onPressed: _handleToEditor,
              ),
              PopupMenuItem(
                glyph: AppGlyphs.cloudDownload,
                label: appLocalizations.importUrl,
                onPressed: _handleImportFromUrl,
              ),
              PopupMenuItem(
                glyph: AppGlyphs.importFile,
                label: appLocalizations.importFile,
                onPressed: _handleImportFromFile,
              ),
            ],
          ),
        ),
      ],
      body: _buildContent(scripts, isLoading: scriptsState.isLoading),
      title: appLocalizations.script,
    );
  }
}

class _ScriptTrailing extends ConsumerWidget {
  const _ScriptTrailing({required this.script});

  final Script script;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(script.updatingKey));
    final isLocked = ref.watch(
      lockedScriptIdsProvider.select((ids) => ids.contains(script.id)),
    );
    final colorScheme = context.colorScheme;
    // Inset here, not in the row, so the sort handle that replaces it sits flush.
    return Padding(
      padding: EdgeInsetsDirectional.only(end: context.listInsets.trailing),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (isLocked)
            TonalChip(
              label: '已锁定',
              color: colorScheme.primaryContainer,
              foregroundColor: colorScheme.onPrimaryContainer,
            ),
          AnimatedSwitcher(
            duration: context.motionDuration(commonDuration),
            layoutBuilder: (current, previous) => Stack(
              alignment: AlignmentDirectional.centerEnd,
              children: [...previous, ?current],
            ),
            child: isUpdating
                ? const ActivityIndicator(key: ValueKey('loading'), size: 24)
                : LastUpdateTimeText(
                    key: const ValueKey('time'),
                    lastUpdateDate: script.lastUpdateTime,
                    compact: true,
                    style: context.listCaptionStyle,
                  ),
          ),
        ],
      ),
    );
  }
}
