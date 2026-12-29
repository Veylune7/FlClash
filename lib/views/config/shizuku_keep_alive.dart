import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/shizuku.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

class ShizukuKeepAliveEntryItem extends StatefulWidget {
  const ShizukuKeepAliveEntryItem({super.key});

  @override
  State<ShizukuKeepAliveEntryItem> createState() =>
      _ShizukuKeepAliveEntryItemState();
}

class _ShizukuKeepAliveEntryItemState extends State<ShizukuKeepAliveEntryItem>
    with WidgetsBindingObserver {
  ShizukuEnvironment? _env;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    shizuku?.addStatusListener(_handleStatusChanged);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    shizuku?.removeStatusListener(_handleStatusChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
    }
  }

  void _handleStatusChanged(ShizukuEnvironment env) {
    if (!mounted) return;
    setState(() => _env = env);
  }

  Future<void> _refresh() async {
    final bridge = shizuku;
    if (bridge == null) return;
    try {
      final env = await bridge.getEnvironment();
      if (!mounted) return;
      setState(() => _env = env);
    } catch (e) {
      commonPrint.log('读取 Shizuku 状态失败: $e', logLevel: LogLevel.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = _env?.entrySubtitle ?? 'Shizuku 标准四项保活与系统防杀引导';
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.verified),
      title: const Text('Shizuku 后台保活'),
      subtitle: Text(subtitle),
      widget: const ShizukuKeepAliveView(),
    );
  }
}

class ShizukuKeepAliveView extends StatefulWidget {
  const ShizukuKeepAliveView({super.key});

  @override
  State<ShizukuKeepAliveView> createState() => _ShizukuKeepAliveViewState();
}

class _ShizukuKeepAliveViewState extends State<ShizukuKeepAliveView>
    with WidgetsBindingObserver {
  ShizukuEnvironment _env = ShizukuEnvironment.empty;
  KeepAliveReport? _report;
  bool _enabled = false;
  bool _loadingEnv = true;
  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    shizuku?.addStatusListener(_onNativeStatusChanged);
    unawaited(_initLoad());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    shizuku?.removeStatusListener(_onNativeStatusChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshAll(queryItemsIfReady: true));
    }
  }

  Future<void> _initLoad() async {
    final enabled = await preferences.getShizukuKeepAliveEnabled();
    if (!mounted) return;
    setState(() => _enabled = enabled);
    await _refreshAll(queryItemsIfReady: true);
  }

  void _onNativeStatusChanged(ShizukuEnvironment env) {
    if (!mounted) return;
    final wasReady = _env.isReady;
    setState(() {
      _env = env;
      if (!env.isReady && wasReady) {
        _statusMessage = 'Shizuku 连接已断开或授权被撤销，已自动降级（不影响 VPN 代理）';
        _statusIsError = true;
      }
    });
    if (!wasReady && env.isReady && !_busy) {
      unawaited(_enabled ? _applyKeepAlive() : _queryKeepAliveItems());
    }
  }

  Future<void> _handleToggleEnabled(bool value) async {
    if (_busy) return;
    setState(() {
      _enabled = value;
      _statusMessage = null;
      _statusIsError = false;
    });
    await preferences.setShizukuKeepAliveEnabled(value);
    if (!mounted) return;
    if (!value) {
      dialogs.showBanner('已关闭 Shizuku 后台保活开关');
      return;
    }
    if (shizuku == null) {
      dialogs.showBanner('当前平台不支持 Shizuku 保活', level: BannerLevel.warning);
      return;
    }
    if (_env.state == ShizukuConnectionState.unauthorized) {
      await _requestPermission(applyAfterGranted: true);
      return;
    }
    if (_env.isReady) {
      await _applyKeepAlive();
      return;
    }
    await _refreshAll(queryItemsIfReady: true, manual: true);
    if (!mounted) return;
    if (_env.isReady) {
      await _applyKeepAlive();
    } else if (_env.state == ShizukuConnectionState.unauthorized) {
      await _requestPermission(applyAfterGranted: true);
    }
  }

  Future<void> _refreshAll({
    required bool queryItemsIfReady,
    bool manual = false,
  }) async {
    final bridge = shizuku;
    if (bridge == null) {
      if (mounted) {
        setState(() => _loadingEnv = false);
        if (manual) {
          dialogs.showBanner('当前平台不支持 Shizuku 检测', level: BannerLevel.warning);
        }
      }
      return;
    }
    if (manual && _busy) return;
    if (manual) {
      setState(() {
        _busy = true;
        _statusMessage = null;
        _statusIsError = false;
      });
    }
    try {
      final env = await bridge.getEnvironment();
      if (!mounted) return;
      setState(() {
        _env = env;
        _loadingEnv = false;
      });
      if (queryItemsIfReady && env.isReady) {
        await _queryKeepAliveItems(manageBusy: !manual);
      }
      if (manual && mounted) {
        dialogs.showBanner('已重新检测：Shizuku 当前为「${_env.stateLabel}」');
      }
    } catch (e) {
      commonPrint.log('刷新 Shizuku 环境失败: $e', logLevel: LogLevel.warning);
      if (mounted) {
        setState(() {
          _loadingEnv = false;
          _statusMessage = '检测 Shizuku 状态异常：$e';
          _statusIsError = true;
        });
      }
    } finally {
      if (manual && mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _requestPermission({bool applyAfterGranted = false}) async {
    final bridge = shizuku;
    if (bridge == null || _busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      final res = await bridge.requestPermission();
      if (!mounted) return;
      final env = res.environment;
      setState(() {
        if (env != null) _env = env;
        _statusMessage = res.granted
            ? (applyAfterGranted
                  ? 'Shizuku 授权成功，正在应用四项标准保活…'
                  : 'Shizuku 授权成功，正在回读四项保活状态…')
            : (res.error.isNotEmpty ? res.error : '未获得 Shizuku 授权');
        _statusIsError = !res.granted;
      });
      if (res.granted) {
        if (applyAfterGranted) {
          await _applyKeepAlive(manageBusy: false);
        } else {
          await _queryKeepAliveItems(manageBusy: false);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = '请求授权失败：$e';
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _queryKeepAliveItems({bool manageBusy = true}) async {
    final bridge = shizuku;
    if (bridge == null || (manageBusy && _busy)) return;
    if (manageBusy) {
      setState(() {
        _busy = true;
        _statusMessage = null;
        _statusIsError = false;
      });
    }
    try {
      final report = await bridge.queryKeepAliveStatus();
      if (!mounted) return;
      final env = report.environment;
      setState(() {
        _report = report;
        if (env != null) _env = env;
        _statusMessage = report.ok ? null : report.error;
        _statusIsError = !report.ok;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = '回读保活状态失败：$e';
          _statusIsError = true;
        });
      }
    } finally {
      if (manageBusy && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyKeepAlive({bool manageBusy = true}) async {
    final bridge = shizuku;
    if (bridge == null || (manageBusy && _busy)) return;
    if (manageBusy) {
      setState(() {
        _busy = true;
        _statusMessage = null;
        _statusIsError = false;
      });
    }
    try {
      final report = await bridge.applyKeepAlive();
      if (!mounted) return;
      final env = report.environment;
      setState(() {
        _report = report;
        if (env != null) _env = env;
        if (!report.ok) {
          _statusMessage = report.error;
          _statusIsError = true;
        } else if (report.allVerified) {
          _statusMessage =
              '四项保活已全部生效（${report.verifiedCount}/${report.totalCount}）';
          _statusIsError = false;
        } else {
          _statusMessage =
              '已执行保活，当前 ${report.verifiedCount}/${report.totalCount} 项生效，请检查下方详情';
          _statusIsError = true;
        }
      });
      if (report.ok && report.allVerified) {
        dialogs.showBanner(
          '四项保活已全部生效（${report.verifiedCount}/${report.totalCount}）',
          level: BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = '执行一键保活失败：$e';
          _statusIsError = true;
        });
      }
    } finally {
      if (manageBusy && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleSettingsJump(
    Future<SettingsJumpResult> Function() action,
  ) async {
    try {
      final result = await action();
      if (!mounted) return;
      if (result.message.isNotEmpty && (result.fallback || !result.opened)) {
        dialogs.showBanner(result.message);
      }
    } catch (e) {
      if (!mounted) return;
      dialogs.showBanner('打开系统设置失败：$e', level: BannerLevel.error);
    }
  }

  Widget _statusValueText(
    BuildContext context,
    String text, {
    required bool positive,
    bool neutral = false,
  }) {
    final colors = context.colorScheme;
    final color = neutral
        ? colors.onSurfaceVariant
        : positive
        ? colors.tertiary
        : colors.error;
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyle.footnote.of(context).copyWith(color: color),
    );
  }

  Widget _buildControlSection(BuildContext context) {
    final pkgText = _env.packageName.isNotEmpty
        ? _env.packageName
        : 'com.follow.clash.fork';
    return generateSection(
      title: 'Shizuku 后台保活',
      footer: '仅作用于本应用包名 $pkgText，通过最小权限 AIDL 按需执行标准四项保活，用完即退出服务进程，绝不侵入 VPN 链路。',
      items: [
        ListItem.toggle(
          title: const Text('启用 Shizuku 后台保活'),
          subtitle: Text(_env.stateDescription),
          value: _enabled,
          onChanged: _busy ? null : (value) => unawaited(_handleToggleEnabled(value)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_env.state == ShizukuConnectionState.unauthorized)
                FilledButton.icon(
                  onPressed: _busy ? null : () => unawaited(_requestPermission()),
                  icon: const GlyphIcon(AppGlyphs.key, fill: 1),
                  label: const Text('一键授权 Shizuku'),
                ),
              if (_env.isReady) ...[
                FilledButton.icon(
                  onPressed: _busy ? null : () => unawaited(_applyKeepAlive()),
                  icon: const GlyphIcon(AppGlyphs.verified, fill: 1),
                  label: const Text('一键应用四项保活'),
                ),
                OutlinedButton.icon(
                  onPressed:
                      _busy ? null : () => unawaited(_queryKeepAliveItems()),
                  icon: const GlyphIcon(AppGlyphs.refresh),
                  label: const Text('重新回读'),
                ),
              ] else
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => unawaited(
                          _refreshAll(queryItemsIfReady: true, manual: true),
                        ),
                  icon: const GlyphIcon(AppGlyphs.refresh),
                  label: Text(_busy ? '检测中…' : '重新检测'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAuthReadbackSection(BuildContext context) {
    final serviceStatus = keepAliveServiceStatusLabel(_env, _report);
    final servicePositive =
        _env.isReady && (_report == null || _report!.allVerified);
    return generateSection(
      title: '授权与服务状态回读',
      items: [
        ListItem(
          title: const Text('Shizuku 运行'),
          trailing: _statusValueText(
            context,
            _env.runningStatusLabel,
            positive: _env.binderAlive,
          ),
        ),
        ListItem(
          title: const Text('授权状态'),
          trailing: _statusValueText(
            context,
            _env.permissionStatusLabel,
            positive: _env.permissionGranted,
          ),
        ),
        ListItem(
          title: const Text('保后台服务'),
          subtitle: Text(serviceStatus),
          trailing: _statusValueText(
            context,
            _report?.ok == true
                ? '${_report!.verifiedCount}/${_report!.totalCount}'
                : (_env.isReady ? '按需' : '未就绪'),
            positive: servicePositive,
            neutral: _env.isReady && _report == null,
          ),
        ),
        ListItem(
          title: const Text('Shizuku 版本'),
          trailing: _statusValueText(
            context,
            _env.versionStatusLabel,
            positive: _env.shizukuVersion > 0,
            neutral: _env.shizukuVersion <= 0,
          ),
        ),
      ],
    );
  }

  Widget _buildKeepAliveItemRow(BuildContext context, KeepAliveItemId id) {
    final colors = context.colorScheme;
    final meta = keepAliveItemMetas[id]!;
    final result = _report?.itemOf(id);

    final String detailText;
    final Widget trailing;
    if (result == null) {
      detailText = _env.isReady
          ? '${meta.commandHint} · 目标 ${meta.expected}'
          : '${meta.commandHint} · 需 Shizuku 就绪后回读';
      trailing = _statusValueText(context, '待检测', positive: false, neutral: true);
    } else {
      final raw = result.rawValue.isNotEmpty ? '当前：${result.rawValue}' : '';
      final err = result.error.isNotEmpty ? '失败：${result.error}' : '';
      detailText = [
        meta.commandHint,
        if (raw.isNotEmpty) raw,
        if (err.isNotEmpty) err,
      ].join(' · ');
      final accent = result.verified ? colors.tertiary : colors.error;
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          GlyphIcon(
            result.verified ? AppGlyphs.checkCircle : AppGlyphs.error,
            color: accent,
          ),
          Text(
            result.verified ? '已生效' : '未生效',
            style: AppTextStyle.footnote.of(context).copyWith(color: accent),
          ),
        ],
      );
    }

    return ListItem(
      title: Text(meta.title),
      subtitle: Text(detailText),
      trailing: trailing,
    );
  }

  Widget _buildFourItemsSection(BuildContext context) {
    final report = _report;
    final title = report != null && report.ok
        ? '标准档四项保活回读（${report.verifiedCount}/${report.totalCount}）'
        : '标准档四项保活回读';
    return generateSection(
      title: title,
      footer: '待机桶（standby-bucket）可能随系统调度或重启重置，可随时返回重新一键应用。',
      items: [
        for (final id in KeepAliveItemId.values)
          _buildKeepAliveItemRow(context, id),
      ],
    );
  }

  Widget _buildSystemGuidanceSection(BuildContext context) {
    final bridge = shizuku;
    final title = _env.isVivoOrIqoo
        ? 'OriginOS / 系统保活补齐（无需 Shizuku）'
        : '系统保活补齐（无需 Shizuku）';
    return generateSection(
      title: title,
      footer: '请同时在系统最近任务中锁定 FlClash Fork 卡片；未加锁被手动划掉时系统会直接强停进程，四项保活无法拦截。',
      last: true,
      items: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.power),
          title: const Text('忽略电池优化（系统白名单）'),
          subtitle: Text(
            _env.isIgnoringBatteryOptimizations
                ? '系统 PowerManager 检测已加入白名单'
                : '当前未忽略电池优化，点击弹出系统白名单确认窗',
          ),
          trailing: _statusValueText(
            context,
            _env.isIgnoringBatteryOptimizations ? '已忽略' : '去开启',
            positive: _env.isIgnoringBatteryOptimizations,
          ),
          onTap: bridge == null
              ? null
              : () => unawaited(
                  _handleSettingsJump(
                    () => bridge.openBatteryOptimizationDialog(),
                  ),
                ),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.vpn),
          title: const Text('始终开启 VPN（强烈推荐）'),
          subtitle: const Text(
            '在系统 VPN 设置中为 FlClash Fork 开启「始终开启的 VPN」（请勿勾选屏蔽未使用 VPN 的连接）',
          ),
          trailing: const GlyphIcon(AppGlyphs.chevronForward),
          onTap: bridge == null
              ? null
              : () => unawaited(
                  _handleSettingsJump(() => bridge.openVpnSettings()),
                ),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.bolt),
          title: const Text('允许后台高耗电（OriginOS 必配）'),
          subtitle: const Text(
            'AOSP 四项不包含 OriginOS 私有耗电白名单；若回退至应用详情，请进入「耗电管理 → 允许后台高耗电」',
          ),
          trailing: const GlyphIcon(AppGlyphs.chevronForward),
          onTap: bridge == null
              ? null
              : () => unawaited(
                  _handleSettingsJump(
                    () => bridge.openOriginOsPowerSettings(),
                  ),
                ),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.lockOpen),
          title: const Text('自启动与关联启动（OriginOS）'),
          subtitle: const Text(
            '允许后台与开机自启动；若回退至应用详情，请进入「权限 → 自启动」开启',
          ),
          trailing: const GlyphIcon(AppGlyphs.chevronForward),
          onTap: bridge == null
              ? null
              : () => unawaited(
                  _handleSettingsJump(
                    () => bridge.openOriginOsAutoStartSettings(),
                  ),
                ),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.settings),
          title: const Text('打开系统应用详情'),
          subtitle: const Text('手动核对耗电管理、自启动与通知权限'),
          trailing: const GlyphIcon(AppGlyphs.chevronForward),
          onTap: bridge == null
              ? null
              : () => unawaited(
                  _handleSettingsJump(() => bridge.openAppDetails()),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final statusMsg = _statusMessage;
    return Scaffold(
      title: 'Shizuku 后台保活',
      isLoading: _busy,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: '重新检测',
          isLoading: _busy,
          onPressed: _busy
              ? null
              : () => unawaited(
                  _refreshAll(queryItemsIfReady: true, manual: true),
                ),
        ),
      ],
      body: _loadingEnv
          ? const Center(child: ActivityIndicator(size: 28))
          : SectionsView(
              bottom: 24,
              children: [
                if (statusMsg != null && statusMsg.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      statusMsg,
                      style: AppTextStyle.footnote.of(context).copyWith(
                        color: _statusIsError
                            ? context.colorScheme.error
                            : context.colorScheme.tertiary,
                      ),
                    ),
                  ),
                _buildControlSection(context),
                _buildAuthReadbackSection(context),
                _buildFourItemsSection(context),
                _buildSystemGuidanceSection(context),
              ],
            ),
    );
  }
}
