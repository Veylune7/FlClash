import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart' show HostApi;
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/remembered.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/widgets/icon.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AppStateManager extends ConsumerStatefulWidget {
  final Widget child;

  const AppStateManager({super.key, required this.child});

  @override
  ConsumerState<AppStateManager> createState() => _AppStateManagerState();
}

class _AppStateManagerState extends ConsumerState<AppStateManager>
    with WidgetsBindingObserver {
  String? _shownMigrationNotice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A desktop build started to the tray mounts while hidden, and a paused
    // render never runs a post-frame callback.
    scheduleMicrotask(() {
      if (mounted) {
        _updateVisible(WidgetsBinding.instance.lifecycleState);
        unawaited(ref.read(systemActionProvider.notifier).readLocalIp());
      }
    });
    ref.listenManual(groupsProvider, (prev, next) {
      if (prev != next) {
        unawaited(precacheTargetIcons(next.map((group) => group.icon)));
      }
    }, fireImmediately: true);
    ref.listenManual(iconSetsProvider, (_, next) {
      if (next.value case final iconSets?) {
        unawaited(
          precacheTargetIcons(iconSets.map((iconSet) => iconSet.cover)),
        );
      }
    }, fireImmediately: true);
    ref.listenManual(needUpdateGroupsProvider, (prev, next) {
      if (prev != next) {
        ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
      }
    });
    if (system.hasTunnelExtension) {
      // For what MCP can do only while the app is open.
      ref.listenManual(appVisibleProvider, (_, shown) {
        final told = host.client.send(HostApi.uiShown(shown: shown));
        unawaited(
          told.onError<Object>(
            (error, _) => commonPrint.log(
              'The host does not know whether it is seen: '
              '${compactError(error)}',
              logLevel: LogLevel.warning,
            ),
          ),
        );
      }, fireImmediately: true);
    }
    ref.listenManual(ignoredInboundsProvider, (_, next) {
      if (next != null) {
        _showIgnoredInbounds(next);
      }
    });
    ref.listenManual(profilesProvider, (prev, next) {
      if (hasHost) {
        ref
            .read(aggregateProfilesProvider.notifier)
            .onProfilesChanged(prev, next);
      }
    });
    ref.listenManual(aggregateProfilesProvider, (prev, next) {
      _notifyInvalidAggregateSources(prev, next);
    });
    ref.listenManual(
      rememberedProvider.select(
        (found) => found[aggregateMigrationRememberedKey],
      ),
      (_, raw) => _notifyAggregateMigration(raw),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _showIgnoredInbounds(IgnoredInboundsNotice notice) {
    dialogs.showBanner(
      currentAppLocalizations.ignoredInbounds(notice.count),
      level: BannerLevel.warning,
      onTap: () => _editProfile(notice.profileId),
    );
  }

  void _notifyInvalidAggregateSources(
    Map<int, AggregateProfileSpec>? prev,
    Map<int, AggregateProfileSpec> next,
  ) {
    if (prev == null) return;
    final profiles = ref.read(profilesProvider);
    for (final entry in next.entries) {
      final beforeIds = {
        for (final s
            in prev[entry.key]?.invalidSources ??
                const <AggregateInvalidSource>[])
          s.profileId,
      };
      final newlyInvalid = [
        for (final s in entry.value.invalidSources)
          if (!beforeIds.contains(s.profileId)) s.displayName,
      ];
      if (newlyInvalid.isEmpty) continue;
      final label =
          profiles.getProfile(entry.key)?.realLabel ?? '${entry.key}';
      dialogs.showBanner(
        currentAppLocalizations.kirz_aggregateInvalidSourceBanner(
          label,
          newlyInvalid.join(', '),
        ),
        level: BannerLevel.warning,
        onTap: () => _editProfile(entry.key),
      );
    }
  }

  void _notifyAggregateMigration(String? raw) {
    if (raw == null || raw == _shownMigrationNotice) return;
    final notice = AggregateMigrationNotice.tryParse(raw);
    if (notice == null || !notice.hasActionableNotice) return;
    _shownMigrationNotice = raw;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      dialogs.showBanner(
        currentAppLocalizations.kirz_aggregateMigrationBanner,
        level: BannerLevel.warning,
        onTap: () => unawaited(_showAggregateMigrationAlert(notice)),
      );
    });
  }

  Future<void> _showAggregateMigrationAlert(
    AggregateMigrationNotice notice,
  ) async {
    final l = currentAppLocalizations;
    final lines = <String>[];
    if (notice.status == 'parse_error') {
      lines.add(
        l.kirz_aggregateMigrationFailedBody(
          sanitizeAggregateLogError(notice.error),
        ),
      );
    } else if (notice.status == 'unsupported_version') {
      lines.add(
        l.kirz_aggregateMigrationUnsupportedBody(
          notice.unsupportedVersion ?? 0,
        ),
      );
    } else {
      final dropped = notice.allDroppedInlineNodes;
      if (dropped.isNotEmpty) {
        lines.add(l.kirz_aggregateMigrationInlineBody(dropped.join(', ')));
      }
      final inlineOnly = [
        for (final item in notice.unmigrated)
          if (item.reason == 'inline_only')
            item.label.isNotEmpty ? item.label : '${item.profileId ?? ''}',
      ];
      if (inlineOnly.isNotEmpty) {
        lines.add(
          l.kirz_aggregateMigrationInlineOnlyBody(inlineOnly.join(', ')),
        );
      }
    }
    if (lines.isEmpty) return;
    await dialogs.showAlert(
      title: l.kirz_aggregateMigrationTitle,
      message: TextSpan(text: lines.join('\n\n')),
    );
    ref.read(aggregateProfilesProvider.notifier).dismissMigrationNotice();
  }

  void _editProfile(int profileId) {
    final context = rootNavigatorKey.currentContext;
    final profile = ref.read(profilesProvider).getProfile(profileId);
    if (context == null || profile == null) {
      return;
    }
    unawaited(navigationPort?.editProfile(context, profile));
  }

  void _updateVisible(AppLifecycleState? state) {
    ref.read(appVisibleProvider.notifier).shown = switch (state) {
      null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached => false,
    };
  }

  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    _updateVisible(state);
    if (state == AppLifecycleState.paused) {
      unawaited(ref.read(systemActionProvider.notifier).saveSettings());
    }
    if (state == AppLifecycleState.resumed) {
      // Where the Core runs in an extension, nothing tells the app of a network.
      if (system.hasTunnelExtension) {
        unawaited(ref.read(systemActionProvider.notifier).updateLocalIp());
      }
      unawaited(ref.read(locationPermissionsProvider.notifier).refresh());
      // A certificate removed meanwhile stops decryption before the next start.
      if (ref.read(patchClashConfigProvider).mitm.enable) {
        unawaited(ref.read(mitmTrustStateProvider.notifier).refresh());
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        ref.read(watchedProbesProvider).resumed();
      });
    }
  }

  @override
  void didChangePlatformBrightness() {
    ref.read(themeActionProvider.notifier).updateBrightness();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

class AppEnvManager extends ConsumerWidget {
  final Widget child;

  const AppEnvManager({super.key, required this.child});

  String? _bannerMessage({required bool developerBuild}) {
    if (developerBuild) {
      return 'DEVELOPER';
    }
    if (!globalState.isPre) {
      return null;
    }
    return kDebugMode ? 'DEBUG' : globalState.appEnv.toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = _bannerMessage(
      developerBuild: ref.watch(isDeveloperBuildProvider),
    );
    if (message == null) {
      return child;
    }
    return Banner(
      message: message,
      location: BannerLocation.topEnd,
      child: child,
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.items,
    required this.currentIndex,
    required this.viewMode,
    required this.onSelected,
  });

  final List<NavigationItem> items;
  final int currentIndex;
  final ViewMode viewMode;
  final void Function(int index) onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canExpand = canExpandSidebar(viewMode);
    final sidebarExpanded = ref.watch(
      appSettingProvider.select((state) => state.sidebarExpanded),
    );
    final version = ref.watch(versionProvider);
    return NavigationSidebar(
      destinations: [
        for (final item in items)
          NavigationDestination(glyph: item.glyph, label: item.label.label),
      ],
      selectedIndex: currentIndex,
      expanded: canExpand && sidebarExpanded,
      onSelected: onSelected,
      onToggle: canExpand
          ? () {
              ref
                  .read(appSettingProvider.notifier)
                  .update(
                    (state) =>
                        state.copyWith(sidebarExpanded: !state.sidebarExpanded),
                  );
            }
          : null,
      windowControls: windowControlsOverSidebar(
        isMacOS: system.isMacOS,
        version: version,
      ),
    );
  }
}

class _SidePaddingRemoved extends StatelessWidget {
  const _SidePaddingRemoved({
    required this.left,
    required this.right,
    required this.child,
  });

  final bool left;
  final bool right;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.removePadding(
      context: context,
      removeLeft: left,
      removeRight: right,
      child: child,
    );
  }
}

class AppSidebarContainer extends ConsumerWidget {
  final Widget child;

  const AppSidebarContainer({super.key, required this.child});

  void _updateSideBarWidth(WidgetRef ref, double contentWidth) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(sideWidthProvider.notifier).value =
          ref.read(viewSizeProvider.select((state) => state.width)) -
          contentWidth;
    });
  }

  void _handleToPage(WidgetRef ref, PageLabel pageLabel) {
    final focusNode = FocusManager.instance.primaryFocus;
    final focusContext = focusNode?.context;
    final preserveNavigationFocus =
        focusContext?.findAncestorWidgetOfExactType<NavigationSidebar>() !=
        null;
    ref.read(currentPageLabelProvider.notifier).toPage(pageLabel);
    if (!preserveNavigationFocus || focusNode == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focusNode.context != null && focusNode.canRequestFocus) {
        focusNode.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navigationState = ref.watch(navigationStateProvider);
    final navigationItems = navigationState.navigationItems;
    final viewMode = navigationState.viewMode;
    final currentIndex = navigationState.currentIndex;
    final backdropOpacity = ref.watch(windowBlurProvider);
    final page = SurfaceLevel.page.colorOf(context.colorScheme);
    final chrome = context.colorScheme.chromeSurface;
    void onSelected(int index) {
      _handleToPage(ref, navigationItems[index].label);
    }

    final hasSidebar = viewMode != ViewMode.mobile;
    final isLtr = Directionality.of(context) == TextDirection.ltr;
    return Container(
      color: backdropOpacity != null ? Colors.transparent : page,
      child: Row(
        children: [
          AnimatedVisibility.sidebar(
            visible: hasSidebar,
            child: Surface(
              color: backdropOpacity != null
                  ? chrome.withValues(alpha: backdropOpacity)
                  : chrome,
              shape: BorderDirectional(end: Divider.createBorderSide(context)),
              child: _SidePaddingRemoved(
                left: !isLtr,
                right: isLtr,
                child: _Sidebar(
                  items: navigationItems,
                  currentIndex: currentIndex,
                  viewMode: viewMode,
                  onSelected: onSelected,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: ClipRect(
              child: LayoutBuilder(
                builder: (_, constraints) {
                  _updateSideBarWidth(ref, constraints.maxWidth);
                  return _SidePaddingRemoved(
                    left: hasSidebar && isLtr,
                    right: hasSidebar && !isLtr,
                    child: child,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
