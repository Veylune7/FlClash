import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/models/speed_test.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/multiplier_badge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

const _hiddenProxyTypes = {'Reject', 'RejectDrop', 'Pass', 'Compatible'};

Future<String?> showSpeedTestOutboundPicker(
  BuildContext context, {
  required String selected,
  required List<Group> groups,
}) {
  return showNestedSheet<String>(
    context,
    builder: (_) => _OutboundPickerSheet(selected: selected, groups: groups),
  );
}

class _OutboundPickerSheet extends StatefulWidget {
  final String selected;
  final List<Group> groups;

  const _OutboundPickerSheet({required this.selected, required this.groups});

  @override
  State<_OutboundPickerSheet> createState() => _OutboundPickerSheetState();
}

class _OutboundPickerSheetState extends State<_OutboundPickerSheet> {
  late final Set<String> _expanded = {?_initialGroup()};

  String? _initialGroup() {
    final selected = widget.selected;
    if (selected.isEmpty || selected == 'DIRECT') return null;
    if (widget.groups.any((g) => g.name == selected)) return selected;
    for (final group in widget.groups) {
      if (group.all.any((p) => p.name == selected)) {
        return group.name;
      }
    }
    return null;
  }

  void _pick(String value) => Navigator.of(context).pop(value);

  void _toggle(String groupName) {
    setState(() {
      if (_expanded.contains(groupName)) {
        _expanded.remove(groupName);
      } else {
        _expanded.add(groupName);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Scaffold(
      title: '选择测速出站',
      body: SectionsView(
        children: [
          generateSection(
            title: '快捷模式',
            items: [
              ListItem(
                leading: const GlyphIcon(AppGlyphs.rules),
                title: const Text('按规则分流'),
                subtitle: const Text('跟随当前配置规则匹配出口'),
                trailing: widget.selected.isEmpty
                    ? GlyphIcon(AppGlyphs.check, color: colorScheme.primary)
                    : null,
                onTap: () => _pick(''),
              ),
              ListItem(
                leading: const GlyphIcon(AppGlyphs.openExternal),
                title: const Text('直连（DIRECT）'),
                subtitle: const Text('不经过代理，直接测试本地网络'),
                trailing: widget.selected == 'DIRECT'
                    ? GlyphIcon(AppGlyphs.check, color: colorScheme.primary)
                    : null,
                onTap: () => _pick('DIRECT'),
              ),
            ],
          ),
          if (widget.groups.isNotEmpty)
            generateSection(
              title: '策略组与节点',
              items: [
                for (final group in widget.groups) ...[
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.nodeGroup),
                    title: EmojiText(group.name),
                    subtitle: group.now != null && group.now!.isNotEmpty
                        ? EmojiText('当前：${group.now}')
                        : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        if (widget.selected == group.name)
                          GlyphIcon(AppGlyphs.check, color: colorScheme.primary),
                        IconButton(
                          tooltip: '选中策略组 ${group.name}',
                          icon: const GlyphIcon(AppGlyphs.target, size: 18),
                          onPressed: () => _pick(group.name),
                        ),
                        GlyphIcon(
                          _expanded.contains(group.name)
                              ? AppGlyphs.chevronUp
                              : AppGlyphs.chevronDown,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                    onTap: () => _toggle(group.name),
                  ),
                  if (_expanded.contains(group.name))
                    for (final proxy in group.all)
                      if (!_hiddenProxyTypes.contains(proxy.type))
                        _buildProxyRow(context, proxy),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildProxyRow(BuildContext context, Proxy proxy) {
    final colorScheme = context.colorScheme;
    final parsed = proxyTitleOf(proxy.name);
    final selected = widget.selected == proxy.name;
    return ListItem(
      leading: const SizedBox(width: 12),
      title: Row(
        spacing: 6,
        children: [
          Expanded(
            child: EmojiText(
              parsed.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (parsed.badge case final mult?)
            ProxyMultiplierBadge(multiplier: mult),
        ],
      ),
      subtitle: Text(proxy.type),
      trailing: selected
          ? GlyphIcon(AppGlyphs.check, color: colorScheme.primary)
          : null,
      onTap: () => _pick(proxy.name),
    );
  }
}

Future<SpeedTestSettings?> showSpeedTestSettingsSheet(
  BuildContext context, {
  required SpeedTestSettings settings,
  required String proxy,
  required CoreApi api,
}) {
  return showNestedSheet<SpeedTestSettings>(
    context,
    builder: (_) =>
        _SpeedTestSettingsSheet(settings: settings, proxy: proxy, api: api),
  );
}

class _SpeedTestSettingsSheet extends StatefulWidget {
  final SpeedTestSettings settings;
  final String proxy;
  final CoreApi api;

  const _SpeedTestSettingsSheet({
    required this.settings,
    required this.proxy,
    required this.api,
  });

  @override
  State<_SpeedTestSettingsSheet> createState() =>
      _SpeedTestSettingsSheetState();
}

class _SpeedTestSettingsSheetState extends State<_SpeedTestSettingsSheet> {
  late SpeedTestSettings _settings = widget.settings;

  Future<void> _pickServer() async {
    final picked = await showNestedSheet<SpeedTestServerNode>(
      context,
      builder: (_) => _SpeedTestServerPickerSheet(
        selected: _settings.pinnedServer,
        proxy: widget.proxy,
        api: widget.api,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _settings = picked.host.isEmpty
          ? _settings.copyWith(clearPinnedServer: true)
          : _settings.copyWith(pinnedServer: picked);
    });
  }

  Widget _segmentBlock<T>({
    required String title,
    required List<(T, String)> segments,
    required T value,
    required ValueChanged<T> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            title,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
          SegmentedControl<T>(
            segments: segments,
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildSpeedtestServerRow(BuildContext context) {
    final colorScheme = context.colorScheme;
    final serverText =
        _settings.pinnedServer?.displayLabel ?? '自动选择（经所选出口并发测延）';
    return PressSurface(
      fill: Colors.transparent,
      shape: AppShape.md,
      onPressed: () => unawaited(_pickServer()),
      child: ListRow(
        leading: const GlyphIcon(AppGlyphs.dns),
        useItemIcon: true,
        title: const Text('Speedtest 服务器'),
        subtitle: EmojiText(serverText),
        trailing: GlyphIcon(
          AppGlyphs.chevronForward,
          color: colorScheme.onSurfaceVariant,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        minHeight: context.listRowHeight,
      ),
    );
  }

  Widget _buildUploadToggleRow(BuildContext context) {
    return PressSurface(
      fill: Colors.transparent,
      shape: AppShape.md,
      onPressed: () => setState(
        () => _settings = _settings.copyWith(
          includeUpload: !_settings.includeUpload,
        ),
      ),
      child: ListRow(
        title: const Text('同时测试上传速度'),
        subtitle: const Text('下载完成后自动继续流式上传测速'),
        trailing: Switch(
          value: _settings.includeUpload,
          onChanged: (value) => setState(
            () => _settings = _settings.copyWith(includeUpload: value),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        minHeight: context.listRowHeight,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      title: '测速设置',
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.check,
          tooltip: '保存设置',
          onPressed: () => Navigator.of(context).pop(_settings),
        ),
      ],
      body: SectionsView(
        children: [
          generateSection(
            title: '测速源',
            items: [
              _segmentBlock<SpeedTestProvider>(
                title: '测速服务提供方',
                segments: [
                  for (final p in SpeedTestProvider.values) (p, p.label),
                ],
                value: _settings.provider,
                onChanged: (value) => setState(
                  () => _settings = _settings.copyWith(provider: value),
                ),
              ),
              if (_settings.provider == SpeedTestProvider.speedtest)
                _buildSpeedtestServerRow(context),
            ],
          ),
          generateSection(
            title: '测速参数',
            footer: '单方向时长覆盖下载与上传；字节保险丝为本次测速总流量硬上限（下载 + 上传合计）。',
            items: [
              _segmentBlock<int>(
                title: '单方向测速时长',
                segments: [
                  for (final sec in speedTestDurations) (sec, '${sec}s'),
                ],
                value: _settings.durationSec,
                onChanged: (value) => setState(
                  () => _settings = _settings.copyWith(durationSec: value),
                ),
              ),
              _segmentBlock<int>(
                title: '并发连接数',
                segments: [
                  for (final count in speedTestStreamOptions)
                    (count, '$count 连接'),
                ],
                value: _settings.streams,
                onChanged: (value) => setState(
                  () => _settings = _settings.copyWith(streams: value),
                ),
              ),
              _segmentBlock<SpeedTestFuse>(
                title: '流量保险丝（总上限）',
                segments: [
                  for (final fuse in SpeedTestFuse.values) (fuse, fuse.label),
                ],
                value: _settings.fuse,
                onChanged: (value) =>
                    setState(() => _settings = _settings.copyWith(fuse: value)),
              ),
              _buildUploadToggleRow(context),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpeedTestServerPickerSheet extends StatefulWidget {
  final SpeedTestServerNode? selected;
  final String proxy;
  final CoreApi api;

  const _SpeedTestServerPickerSheet({
    required this.selected,
    required this.proxy,
    required this.api,
  });

  @override
  State<_SpeedTestServerPickerSheet> createState() =>
      _SpeedTestServerPickerSheetState();
}

class _SpeedTestServerPickerSheetState
    extends State<_SpeedTestServerPickerSheet> {
  final _searchController = TextEditingController();
  List<SpeedTestServerNode> _servers = const [];
  bool _loading = true;
  String? _error;
  int _serial = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load(''));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load(String keyword) async {
    final serial = ++_serial;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.api.speedTestServers(
        widget.proxy,
        search: keyword.trim().isEmpty ? null : keyword.trim(),
        timeout: 15000,
        guard: const Duration(seconds: 20),
      );
      if (!mounted || serial != _serial) return;
      setState(() {
        _loading = false;
        _servers = [
          for (final item in list)
            SpeedTestServerNode(
              host: item.host,
              name: item.name,
              cc: item.cc,
              sponsor: item.sponsor,
              latencyMs: item.latencyMs,
            ),
        ];
      });
    } catch (error) {
      if (!mounted || serial != _serial) return;
      setState(() {
        _loading = false;
        _error = userFacingErrorMessage(error, currentAppLocalizations);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final selectedHost = widget.selected?.host ?? '';
    return Scaffold(
      title: '选择 Speedtest 服务器',
      isLoading: _loading,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: '重新搜索服务器',
          onPressed: _loading
              ? null
              : () => unawaited(_load(_searchController.text)),
        ),
      ],
      body: SectionsView(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: FilledInputTheme(
                    borderRadius: AppRadius.lg,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: TextField(
                      controller: _searchController,
                      onSubmitted: (value) => unawaited(_load(value)),
                      decoration: const InputDecoration(
                        hintText: '搜索城市、国家或运营商（如 Tokyo / HK）',
                      ),
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: _loading
                      ? null
                      : () => unawaited(_load(_searchController.text)),
                  child: const Text('搜索'),
                ),
              ],
            ),
          ),
          generateSection(
            items: [
              ListItem(
                leading: const GlyphIcon(AppGlyphs.sparkle),
                title: const Text('自动选择服务器'),
                subtitle: const Text('经所选出口并发测延，自动挑选最快服务器'),
                trailing: selectedHost.isEmpty
                    ? GlyphIcon(AppGlyphs.check, color: colorScheme.primary)
                    : null,
                onTap: () => Navigator.of(
                  context,
                ).pop(const SpeedTestServerNode(host: '')),
              ),
              if (_error case final error?)
                ListItem(
                  leading: GlyphIcon(
                    AppGlyphs.warning,
                    color: colorScheme.error,
                  ),
                  title: const Text('获取服务器失败'),
                  subtitle: Text(error),
                )
              else if (!_loading && _servers.isEmpty)
                const ListItem(
                  title: Text('未找到匹配服务器'),
                  subtitle: Text('请尝试更换关键词或使用自动选择'),
                )
              else
                for (final node in _servers)
                  ListItem(
                    leading: const GlyphIcon(AppGlyphs.dns),
                    title: EmojiText(node.displayLabel),
                    subtitle: Text(node.host),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Text(
                          node.latencyMs > 0
                              ? '${node.latencyMs.round()} ms'
                              : '超时',
                          style: AppTextStyle.footnote
                              .of(context, emphasized: true)
                              .copyWith(
                                color: node.latencyMs > 0
                                    ? colorScheme.primary
                                    : colorScheme.onSurfaceVariant,
                              )
                              .toTabular,
                        ),
                        if (selectedHost == node.host)
                          GlyphIcon(AppGlyphs.check, color: colorScheme.primary),
                      ],
                    ),
                    onTap: () => Navigator.of(context).pop(node),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> showSpeedTestHistorySheet(
  BuildContext context, {
  required List<SpeedTestRecord> records,
  required Future<bool> Function() onClear,
}) {
  return showNestedSheet<void>(
    context,
    builder: (_) =>
        _SpeedTestHistorySheet(records: records, onClear: onClear),
  );
}

class _SpeedTestHistorySheet extends StatefulWidget {
  final List<SpeedTestRecord> records;
  final Future<bool> Function() onClear;

  const _SpeedTestHistorySheet({required this.records, required this.onClear});

  @override
  State<_SpeedTestHistorySheet> createState() => _SpeedTestHistorySheetState();
}

class _SpeedTestHistorySheetState extends State<_SpeedTestHistorySheet> {
  late List<SpeedTestRecord> _records = widget.records;
  int? _expandedTime;

  Future<void> _clear() async {
    final cleared = await widget.onClear();
    if (!cleared || !mounted) return;
    setState(() => _records = const []);
  }

  String _formatTime(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(dt.month)}-${pad(dt.day)} ${pad(dt.hour)}:${pad(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Scaffold(
      title: '测速历史',
      iconActions: [
        if (_records.isNotEmpty)
          IconButtonData(
            glyph: AppGlyphs.clearAll,
            tooltip: '清空历史记录',
            onPressed: () => unawaited(_clear()),
          ),
      ],
      body: _records.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    GlyphIcon(
                      AppGlyphs.clock,
                      size: 36,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    Text(
                      '暂无测速记录',
                      style: AppTextStyle.body
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          : SectionsView(
              children: [
                generateSection(
                  footer: '本地最多保留最近 14 天、100 条测速记录。',
                  last: true,
                  items: [
                    for (final record in _records)
                      _buildRecordItem(context, record),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _buildRecordItem(BuildContext context, SpeedTestRecord record) {
    final colorScheme = context.colorScheme;
    final expanded = _expandedTime == record.time;
    final outbound = record.chains.isNotEmpty
        ? record.chains.first
        : record.proxy.isEmpty
        ? '按规则分流'
        : record.proxy == 'DIRECT'
        ? '直连（DIRECT）'
        : record.proxy;
    final latencyText = record.latencyMs > 0
        ? '${record.latencyMs.round()} ms'
        : '—';
    final billedNote = record.multiplierLabel.isNotEmpty
        ? '（${record.multiplierLabel} 折算约 ${formatTransferBytes(record.billedBytes)}）'
        : '';
    final details = [
      '延迟 $latencyText · 抖动 ${record.jitterMs.toStringAsFixed(1)} ms',
      if (record.server.isNotEmpty) '服务器：${record.server}',
      if (record.chains.length > 1)
        '链路：${record.chains.reversed.join(' → ')}',
      '配置：${record.durationSec}s · ${record.streams} 连接 · 实耗 ${formatTransferBytes(record.bytes)}$billedNote',
    ];

    return ListItem(
      title: EmojiText(outbound, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text('${_formatTime(record.time)} · ${record.provider.label}'),
          if (expanded)
            for (final line in details)
              EmojiText(
                line,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
        ],
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '↓ ${formatSpeedMbps(record.downloadMbps)}',
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: colorScheme.primary)
                .toTabular,
          ),
          Text(
            record.uploadMbps > 0
                ? '↑ ${formatSpeedMbps(record.uploadMbps)}'
                : '↑ —',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colorScheme.tertiary)
                .toTabular,
          ),
        ],
      ),
      onTap: () => setState(() {
        _expandedTime = expanded ? null : record.time;
      }),
    );
  }
}
