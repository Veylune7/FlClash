part of 'resources.dart';

class _RuntimeRuleProviderItem extends ConsumerWidget {
  final ExternalProvider provider;

  const _RuntimeRuleProviderItem(this.provider, {super.key});

  Future<FileInfo?> _loadFileInfo() async {
    final path = provider.path;
    if (path == null || path.isEmpty) return null;
    try {
      return await File(path).getFileInfo();
    } on FileSystemException {
      return null;
    }
  }

  void _preview(BuildContext context, WidgetRef ref) {
    final path = provider.path;
    if (path == null || path.isEmpty) return;
    final core = ref.read(coreHandlerProvider);
    final isMrs = path.toLowerCase().endsWith('.mrs');
    unawaited(
      BaseNavigator.push<void>(
        context,
        EditorPage(
          title: provider.name,
          load: isMrs
              ? () async =>
                    CodeForgeDocument.fromText(await core.api.dumpRules(path))
              : () => openEditorFile(path),
          schema: EditorSchema.provider,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(provider.updatingKey));
    final canSync = provider.vehicleType == 'HTTP';
    final hasPath = provider.path != null && provider.path!.isNotEmpty;
    final providerTime = provider.updateAt.microsecondsSinceEpoch > 0
        ? provider.updateAt
        : null;
    return _FileInfoBuilder(
      source: (provider.path, provider.updateAt),
      updatingKey: provider.updatingKey,
      preloaded: const {},
      load: _loadFileInfo,
      builder: (context, fileInfo, pending) {
        final effectiveTime = providerTime ?? fileInfo?.lastModified;
        final sizeText = fileInfo?.size.traffic.show;
        final countText = provider.count > 0 ? provider.count.compact : null;
        final chip = sizeText ?? countText;
        final menuItems = [
          if (canSync && !isUpdating)
            PopupMenuItem(
              glyph: AppGlyphs.sync,
              label: context.appLocalizations.sync,
              onPressed: () {
                globalState.safeRun<void>(
                  () => ref
                      .read(proxiesActionProvider.notifier)
                      .updateProvider(provider, showLoading: true),
                  title: provider.name,
                  silence: false,
                );
              },
            ),
          if (hasPath)
            PopupMenuItem(
              glyph: AppGlyphs.eye,
              label: context.appLocalizations.preview,
              onPressed: () => _preview(context, ref),
            ),
        ];
        final subtitleStyle = context.listCaptionStyle;
        return ContextMenuRegion(
          menuItems: menuItems.isEmpty ? null : menuItems,
          child: DecorationListItem(
            onPressed: hasPath ? () => _preview(context, ref) : null,
            title: Text(
              provider.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: effectiveTime != null || pending
                ? LastUpdateTimeText(
                    lastUpdateDate: effectiveTime,
                    style: subtitleStyle,
                  )
                : Text(
                    provider.count > 0
                        ? context.appLocalizations.rulesCount(
                            provider.count,
                            provider.count.compact,
                          )
                        : context.appLocalizations.unknown,
                    style: subtitleStyle,
                  ),
            trailing: AnimatedSwitcher(
              duration: context.motionDuration(commonDuration),
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: AlignmentDirectional.centerEnd,
                children: [...previousChildren, ?currentChild],
              ),
              child: isUpdating
                  ? const ActivityIndicator(key: ValueKey('updating'), size: 24)
                  : chip == null
                  ? const SizedBox.shrink()
                  : TonalChip(
                      key: const ValueKey('chip'),
                      label: chip,
                      color: context.raisedSurfaceLevel.colorOf(
                        context.colorScheme,
                      ),
                      foregroundColor: context.colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _RuleProviderItem extends ConsumerWidget {
  final ClashProvider provider;
  final Map<String, FileInfo?> preloaded;

  const _RuleProviderItem(this.provider, {required this.preloaded, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(provider.updatingKey));
    return _FileInfoBuilder(
      source: provider,
      updatingKey: provider.updatingKey,
      preloaded: preloaded,
      load: () => provider.fileInfo,
      builder: (context, fileInfo, pending) => _ResourceItem(
        title: provider.label,
        url: provider.url,
        chip: fileInfo?.size.traffic.show,
        lastUpdateTime: fileInfo?.lastModified,
        pending: pending,
        isUpdating: isUpdating,
        onSync: () => ref
            .read(resourcesActionProvider.notifier)
            .updateRuleProvider(provider),
      ),
    );
  }
}

class _ScriptItem extends ConsumerWidget {
  final Script script;
  final Map<String, FileInfo?> preloaded;

  const _ScriptItem(this.script, {required this.preloaded, super.key});

  Future<void> _toggleLock(WidgetRef ref) async {
    final locked = await ref
        .read(lockedScriptIdsProvider.notifier)
        .toggle(script.id);
    dialogs.showBanner(locked ? '已锁定脚本，将跳过全部更新与自动更新' : '已解锁脚本，将参与全部更新与自动更新');
  }

  Future<void> _syncScript(WidgetRef ref, {required bool isLocked}) async {
    if (isLocked) {
      final confirmed = await dialogs.showMessage(
        title: '脚本已锁定',
        message: TextSpan(
          text: '「${script.label}」当前已锁定，不会随全部更新或自动更新刷新。是否仍要手动从远程更新？',
        ),
        confirmText: '继续更新',
      );
      if (confirmed != true) {
        return;
      }
    }
    await ref
        .read(scriptsActionProvider.notifier)
        .updateScript(
          script,
          force: isLocked,
          onCustomProxyConfigsPreserved: () {
            dialogs.showBanner(
              '已更新，并保留本地 customProxyConfigs 配置',
              level: BannerLevel.success,
            );
          },
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(script.updatingKey));
    final isLocked = ref.watch(
      lockedScriptIdsProvider.select((ids) => ids.contains(script.id)),
    );
    return _FileInfoBuilder(
      source: script,
      updatingKey: script.updatingKey,
      preloaded: preloaded,
      load: () => script.fileInfo,
      builder: (context, fileInfo, _) => _ResourceItem(
        title: script.label,
        url: script.url,
        chip: isLocked ? '已锁定' : fileInfo?.size.traffic.show,
        chipEmphasized: isLocked,
        lastUpdateTime: script.lastUpdateTime,
        isUpdating: isUpdating,
        extraMenuItems: [
          PopupMenuItem(
            glyph: isLocked ? AppGlyphs.lockOpen : AppGlyphs.lock,
            label: isLocked ? '解锁脚本' : '锁定脚本',
            subtitle: isLocked ? '恢复参与全部更新与自动更新' : '跳过全部更新与自动更新',
            onPressed: () => unawaited(_toggleLock(ref)),
          ),
        ],
        onSync: () => _syncScript(ref, isLocked: isLocked),
      ),
    );
  }
}

class _ModuleItem extends ConsumerWidget {
  final MitmModule module;

  const _ModuleItem(this.module, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _ResourceItem(
      title: module.name,
      url: module.url,
      chip: null,
      lastUpdateTime: module.lastUpdateTime,
      isUpdating: ref.watch(isUpdatingProvider(module.updatingKey)),
      onSync: () async {
        final updated = await ref
            .read(mitmModulesActionProvider.notifier)
            .updateModule(module);
        if (context.mounted) {
          await offerMitmModule(ref, updated);
        }
      },
    );
  }
}

class UpdateGeoUrlFormDialog extends StatelessWidget {
  final String title;
  final String url;
  final String? defaultValue;

  const UpdateGeoUrlFormDialog({
    super.key,
    required this.title,
    required this.url,
    this.defaultValue,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return InputDialog(
      autovalidateMode: AutovalidateMode.onUserInteraction,
      title: title,
      value: url,
      resetValue: defaultValue,
      keyboardType: TextInputType.url,
      inputFormatters: TextInputLimits.limit(TextInputLimits.url),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return appLocalizations.emptyTip('').trim();
        }
        if (!value.isUrl) {
          return appLocalizations.urlTip('').trim();
        }
        return null;
      },
    );
  }
}
