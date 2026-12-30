import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/aggregate_profile.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/custom/single_node_intake.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AggregateProfileView extends ConsumerStatefulWidget {
  final int? profileId;

  const AggregateProfileView({super.key, this.profileId});

  @override
  ConsumerState<AggregateProfileView> createState() =>
      _AggregateProfileViewState();
}

class _AggregateProfileViewState extends ConsumerState<AggregateProfileView> {
  String _label = '';
  int? _scriptId;
  bool _enablePrefix = true;
  bool _excludeAdNodes = false;
  final _sources = <AggregateSource>[];
  final _inlineNodes = <AggregateInlineNodeSource>[];
  Map<int, String> _initialTags = const {};
  Map<String, String> _initialInlineTags = const {};
  bool _busy = false;
  bool _syncing = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _initFromState();
  }

  void _initFromState() {
    if (_initialized) return;
    _initialized = true;
    final profileId = widget.profileId;
    if (profileId == null) {
      _label = '聚合配置';
      return;
    }
    final profile = ref.read(profilesProvider).getProfile(profileId);
    final spec = ref.read(aggregateProfilesProvider)[profileId];
    _label = profile?.realLabel ?? '聚合配置';
    _scriptId = profile?.scriptId;
    if (spec != null) {
      _enablePrefix = spec.enablePrefix;
      _excludeAdNodes = spec.excludeAdNodes;
      _sources.addAll(spec.sources);
      _inlineNodes.addAll(spec.inlineNodes);
      _initialTags = {for (final s in spec.sources) s.profileId: s.tag};
      _initialInlineTags = {for (final n in spec.inlineNodes) n.id: n.tag};
    }
  }

  bool get _isEditing => widget.profileId != null;

  int get _totalSourceCount => _sources.length + _inlineNodes.length;

  bool get _tagChangedFromInitial {
    if (!_isEditing) return false;
    for (final source in _sources) {
      final oldTag = _initialTags[source.profileId];
      if (oldTag != null && oldTag != source.tag) {
        return true;
      }
    }
    for (final node in _inlineNodes) {
      final oldTag = _initialInlineTags[node.id];
      if (oldTag != null && oldTag != node.tag) {
        return true;
      }
    }
    return false;
  }

  Set<String> _takenTags({int? excludeSourceIndex, int? excludeInlineIndex}) =>
      {
        for (var i = 0; i < _sources.length; i++)
          if (i != excludeSourceIndex) _sources[i].tag,
        for (var i = 0; i < _inlineNodes.length; i++)
          if (i != excludeInlineIndex) _inlineNodes[i].tag,
      };

  void _remapInlineDialersForTagChange(String oldTag, String newTag) {
    if (!_enablePrefix || oldTag == newTag) return;
    final oldPrefix = '$oldTag ';
    final newPrefix = '$newTag ';
    for (var i = 0; i < _inlineNodes.length; i++) {
      final dialer = _inlineNodes[i].dialerProxy;
      if (dialer != null && dialer.startsWith(oldPrefix)) {
        _inlineNodes[i] = _inlineNodes[i].copyWith(
          dialerProxy: '$newPrefix${dialer.substring(oldPrefix.length)}',
        );
      }
    }
  }

  List<Profile> _candidateProfiles(
    List<Profile> allProfiles,
    Map<int, AggregateProfileSpec> specs,
  ) {
    return [
      for (final profile in allProfiles)
        if (profile.type != ProfileType.custom &&
            profile.id != widget.profileId &&
            !specs.containsKey(profile.id))
          profile,
    ];
  }

  void _addSource(Profile profile) {
    if (_sources.any((s) => s.profileId == profile.id)) return;
    final tag = defaultAggregateTag(_sources.length + 1, taken: _takenTags());
    setState(() {
      _sources.add(AggregateSource(profileId: profile.id, tag: tag));
    });
  }

  void _removeSourceAt(int index) {
    if (_totalSourceCount <= 1) {
      dialogs.showBanner(
        '聚合配置至少保留 1 个源订阅或单节点，无法移除最后一项',
        level: BannerLevel.warning,
      );
      return;
    }
    setState(() {
      _sources.removeAt(index);
    });
  }

  void _moveSource(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _sources.length) return;
    setState(() {
      final item = _sources.removeAt(index);
      _sources.insert(target, item);
    });
  }

  void _updateTag(int index, String? nextRaw) {
    final next = nextRaw?.trim();
    if (next == null || next.isEmpty) return;
    final old = _sources[index];
    if (old.tag == next) return;
    setState(() {
      _sources[index] = old.copyWith(tag: next);
      _remapInlineDialersForTagChange(old.tag, next);
    });
    if (_isEditing && _initialTags[old.profileId] != null) {
      dialogs.showBanner(
        '修改短标签会改变节点名称，该源在策略组中的已选节点（selectedMap）将重置为默认项',
        level: BannerLevel.warning,
      );
    }
  }

  void _removeInlineNodeAt(int index) {
    if (_totalSourceCount <= 1) {
      dialogs.showBanner(
        '聚合配置至少保留 1 个源订阅或单节点，无法移除最后一项',
        level: BannerLevel.warning,
      );
      return;
    }
    setState(() {
      _inlineNodes.removeAt(index);
    });
  }

  void _moveInlineNode(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _inlineNodes.length) return;
    setState(() {
      final item = _inlineNodes.removeAt(index);
      _inlineNodes.insert(target, item);
    });
  }

  void _updateInlineTag(int index, String? nextRaw) {
    final next = nextRaw?.trim();
    if (next == null || next.isEmpty) return;
    final old = _inlineNodes[index];
    if (old.tag == next) return;
    setState(() {
      _inlineNodes[index] = old.copyWith(tag: next);
      _remapInlineDialersForTagChange(old.tag, next);
    });
    if (_isEditing && _initialInlineTags[old.id] != null) {
      dialogs.showBanner(
        '修改短标签会改变节点名称，该单节点在策略组中的已选节点（selectedMap）将重置为默认项',
        level: BannerLevel.warning,
      );
    }
  }

  Future<void> _handleAddInlineNode() async {
    final profileId = widget.profileId;
    if (profileId == null || _busy || _syncing) return;
    await BaseNavigator.push<void>(
      context,
      SingleNodeIntakeView(initialAggregateProfileId: profileId),
    );
    if (!mounted) return;
    final latest = ref.read(aggregateProfilesProvider)[profileId];
    if (latest == null) return;
    final existingIds = {for (final n in _inlineNodes) n.id};
    final newlyAdded = [
      for (final n in latest.inlineNodes)
        if (!existingIds.contains(n.id)) n,
    ];
    if (newlyAdded.isNotEmpty) {
      setState(() {
        _inlineNodes.addAll(newlyAdded);
        _initialInlineTags = {
          ..._initialInlineTags,
          for (final n in newlyAdded) n.id: n.tag,
        };
      });
    }
  }

  Future<void> _handleSave() async {
    if (_busy || _syncing) return;
    final trimmedLabel = _label.trim();
    if (trimmedLabel.isEmpty) {
      dialogs.showBanner('请输入聚合配置名称', level: BannerLevel.warning);
      return;
    }
    if (_totalSourceCount == 0) {
      dialogs.showBanner('请至少选择 1 个源订阅或单节点', level: BannerLevel.warning);
      return;
    }
    setState(() => _busy = true);
    try {
      final report = await ref
          .read(aggregateProfilesProvider.notifier)
          .saveAggregate(
            profileId: widget.profileId,
            label: trimmedLabel,
            sources: List<AggregateSource>.of(_sources),
            inlineNodes: List<AggregateInlineNodeSource>.of(_inlineNodes),
            enablePrefix: _enablePrefix,
            excludeAdNodes: _excludeAdNodes,
            scriptId: _scriptId,
          );
      if (!mounted) return;
      final tip = report.hasWarnings
          ? '已保存并合并 ${report.totalProxies} 个节点（存在提示项，请留意合并报告）'
          : '已保存并合并 ${report.totalProxies} 个节点';
      dialogs.showBanner(
        tip,
        level: report.hasWarnings ? BannerLevel.warning : BannerLevel.success,
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(
          sanitizeAggregateLogError(error),
          level: BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleSyncAllSources() async {
    final profileId = widget.profileId;
    if (profileId == null || _busy || _syncing) return;
    setState(() => _syncing = true);
    try {
      final result = await ref
          .read(aggregateProfilesProvider.notifier)
          .syncSourcesAndRebuild(profileId);
      if (!mounted) return;
      if (result.syncFailures.isNotEmpty) {
        dialogs.showFailures(result.syncFailures);
      }
      if (result.report.lastError.isNotEmpty) {
        dialogs.showBanner(result.report.lastError, level: BannerLevel.warning);
      } else {
        dialogs.showBanner(
          '源订阅同步完成，已合并 ${result.report.totalProxies} 个节点',
          level: BannerLevel.success,
        );
      }
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(
          sanitizeAggregateLogError(error),
          level: BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Widget _buildBasicsSection(List<Script> scripts, Set<int> lockedScripts) {
    final scriptMap = {for (final s in scripts) s.id: s};
    final options = <int?>[null, for (final s in scripts) s.id];
    final currentScriptId = scriptMap.containsKey(_scriptId) ? _scriptId : null;
    return generateSection(
      title: '基本信息与覆写脚本',
      footer:
          '合并节点写入标准配置文件后直接走现有脚本管线（支持 MyClash 与 customProxyConfigs 链式落地），未挂脚本时自动附带兜底 Proxy 选择组。',
      items: [
        ListItem.input(
          title: const Text('配置名称'),
          subtitle: Text(_label.isEmpty ? '聚合配置' : _label),
          dialogTitle: '配置名称',
          value: _label,
          hintText: '例如：主力聚合',
          maxLength: TextInputLimits.name,
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return '配置名称不能为空';
            }
            return null;
          },
          onChanged: (value) {
            if (value != null && value.trim().isNotEmpty) {
              setState(() => _label = value.trim());
            }
          },
        ),
        ListItem<int?>.options(
          title: const Text('覆写脚本'),
          options: options,
          value: currentScriptId,
          textBuilder: (id) {
            if (id == null) return '不使用脚本';
            final script = scriptMap[id];
            if (script == null) return '不使用脚本';
            final locked = lockedScripts.contains(id) ? '（已锁定）' : '';
            return '${script.label}$locked';
          },
          onChanged: (id) => setState(() => _scriptId = id),
        ),
      ],
    );
  }

  Widget _buildSelectedSourcesSection(Map<int, Profile> profileMap) {
    final canRemove = _totalSourceCount > 1;
    return generateSection(
      title: '已选源订阅（${_sources.length} 个）',
      footer: _tagChangedFromInitial
          ? '提示：短标签已修改，保存后对应源的节点名会变化，策略组中已选节点将重置为默认项。'
          : '点击条目可编辑短标签（默认 S1/S2，自动拦截域名/地区词/广告词/倍率格式以防脚本误判）；增删源后不会删除原订阅。',
      items: [
        if (_sources.isEmpty)
          const ListItem(
            title: Text('暂未选择源订阅'),
            subtitle: Text('可从下方候选列表添加订阅，或仅使用单节点源'),
          )
        else
          for (var i = 0; i < _sources.length; i++)
            _buildSelectedSourceRow(
              index: i,
              source: _sources[i],
              profile: profileMap[_sources[i].profileId],
              canRemove: canRemove,
            ),
      ],
    );
  }

  Widget _buildSelectedSourceRow({
    required int index,
    required AggregateSource source,
    required Profile? profile,
    required bool canRemove,
  }) {
    final otherTags = _takenTags(excludeSourceIndex: index);
    final titleText = profile?.realLabel ?? '已删除的订阅 #${source.profileId}';
    final typeText = profile == null
        ? '订阅缺失'
        : (profile.type == ProfileType.url ? '远程订阅' : '本地文件');
    return ListItem.input(
      title: Text(titleText, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('标签：${source.tag} · $typeText'),
      dialogTitle: '编辑短标签（$titleText）',
      value: source.tag,
      hintText: '例如 S1、A1（避开域名、地区词与倍率）',
      maxLength: 16,
      validator: (value) =>
          validateAggregateTag(value ?? '', existingTags: otherTags),
      onChanged: (value) => _updateTag(index, value),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '上移',
            onPressed: index > 0 ? () => _moveSource(index, -1) : null,
            icon: const GlyphIcon(AppGlyphs.arrowUp),
          ),
          IconButton(
            tooltip: '下移',
            onPressed: index < _sources.length - 1
                ? () => _moveSource(index, 1)
                : null,
            icon: const GlyphIcon(AppGlyphs.arrowDown),
          ),
          IconButton(
            tooltip: canRemove ? '移除该源' : '至少保留 1 个源订阅或单节点',
            onPressed: () => _removeSourceAt(index),
            icon: const GlyphIcon(AppGlyphs.delete),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineNodesSection() {
    final canRemove = _totalSourceCount > 1;
    final writeBlocked = ref
        .read(aggregateProfilesProvider.notifier)
        .isWriteBlockedByVersion;
    return generateSection(
      title: '已选单节点源（${_inlineNodes.length} 个）',
      footer:
          '单节点作为内联源与订阅合并后共同走同一套覆写脚本（含落地链式 dialer-proxy）；删除聚合时配方内单节点凭据会一并清除（勾选保存到本地节点库的副本除外）。',
      items: [
        if (_inlineNodes.isEmpty)
          if (_isEditing)
            ListItem(
              leading: const GlyphIcon(AppGlyphs.addCircle),
              title: const Text('添加单节点源'),
              subtitle: const Text('从剪贴板、扫码、文件或 YAML 录入并支持链式落地'),
              onTap: writeBlocked
                  ? null
                  : () => unawaited(_handleAddInlineNode()),
            )
          else
            const ListItem(
              title: Text('暂未添加单节点源'),
              subtitle: Text('保存聚合配置后可直接添加单节点，或在配置页「+ → 添加单节点」选择此聚合'),
            )
        else ...[
          for (var i = 0; i < _inlineNodes.length; i++)
            _buildInlineNodeRow(
              index: i,
              node: _inlineNodes[i],
              canRemove: canRemove,
            ),
          if (_isEditing)
            ListItem(
              leading: const GlyphIcon(AppGlyphs.addCircle),
              title: const Text('继续添加单节点'),
              subtitle: const Text('通过剪贴板、扫码、文件或 YAML 录入并入此聚合'),
              onTap: writeBlocked
                  ? null
                  : () => unawaited(_handleAddInlineNode()),
            ),
        ],
      ],
    );
  }

  Widget _buildInlineNodeRow({
    required int index,
    required AggregateInlineNodeSource node,
    required bool canRemove,
  }) {
    final otherTags = _takenTags(excludeInlineIndex: index);
    return ListItem.input(
      title: Text(node.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('标签：${node.tag}'),
          Text(node.invalid ? '类型：定义无效' : '类型：${node.type}'),
          if (node.address != null) Text('地址：${node.address}'),
          if (node.dialerProxy != null && node.dialerProxy!.trim().isNotEmpty)
            Text('前置：${node.dialerProxy}'),
        ],
      ),
      dialogTitle: '编辑单节点短标签（${node.name}）',
      value: node.tag,
      hintText: '例如 N1、L1（避开域名、地区词与倍率）',
      maxLength: 16,
      validator: (value) =>
          validateAggregateTag(value ?? '', existingTags: otherTags),
      onChanged: (value) => _updateInlineTag(index, value),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '上移',
            onPressed: index > 0 ? () => _moveInlineNode(index, -1) : null,
            icon: const GlyphIcon(AppGlyphs.arrowUp),
          ),
          IconButton(
            tooltip: '下移',
            onPressed: index < _inlineNodes.length - 1
                ? () => _moveInlineNode(index, 1)
                : null,
            icon: const GlyphIcon(AppGlyphs.arrowDown),
          ),
          IconButton(
            tooltip: canRemove ? '移除该单节点' : '至少保留 1 个源订阅或单节点',
            onPressed: () => _removeInlineNodeAt(index),
            icon: const GlyphIcon(AppGlyphs.delete),
          ),
        ],
      ),
    );
  }

  Widget _buildCandidateSourcesSection(List<Profile> candidates) {
    final selectedIds = {for (final s in _sources) s.profileId};
    final unselected = [
      for (final p in candidates)
        if (!selectedIds.contains(p.id)) p,
    ];
    return generateSection(
      title: '添加源订阅',
      footer: '仅列出普通远程订阅与非聚合本地配置，自动排除自定义配置与聚合配置自身。',
      items: [
        if (candidates.isEmpty)
          const ListItem(
            title: Text('暂无可用源订阅'),
            subtitle: Text('请先在配置页导入远程订阅或本地配置文件'),
          )
        else if (unselected.isEmpty)
          const ListItem(
            title: Text('已全部加入'),
            subtitle: Text('当前所有可选订阅均已在聚合列表中'),
          )
        else
          for (final profile in unselected)
            ListItem(
              leading: const GlyphIcon(AppGlyphs.addCircle),
              title: Text(
                profile.realLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(profile.type == ProfileType.url ? '远程订阅' : '本地文件'),
              onTap: () => _addSource(profile),
            ),
      ],
    );
  }

  Widget _buildOptionsSection({required bool last}) {
    return generateSection(
      title: '合并选项',
      last: last,
      items: [
        ListItem.toggle(
          title: const Text('为节点添加短标签前缀'),
          subtitle: const Text('格式如「S1 香港 01」，防止跨订阅节点重名并保留末尾倍率'),
          value: _enablePrefix,
          onChanged: (value) => setState(() => _enablePrefix = value),
        ),
        ListItem.toggle(
          title: const Text('过滤流量与公告等非节点项'),
          subtitle: const Text('合并时剔除剩余流量、到期时间、重置与官网提示节点'),
          value: _excludeAdNodes,
          onChanged: (value) => setState(() => _excludeAdNodes = value),
        ),
      ],
    );
  }

  Widget _buildReportSection(
    AggregateMergeReport? report,
    Map<int, Profile> profileMap,
  ) {
    if (report == null) return const SizedBox.shrink();
    final distribution = [
      for (final entry in report.perSourceCounts.entries)
        '${profileMap[entry.key]?.realLabel ?? '#${entry.key}'} ${entry.value}',
      if (report.inlineNodeCount > 0) '单节点 ${report.inlineNodeCount}',
    ].join(' / ');
    return generateSection(
      title: '最近一次合并报告',
      last: true,
      items: [
        ListItem(
          title: const Text('合并节点总数'),
          subtitle: Text(
            distribution.isEmpty ? '无分源明细' : distribution,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text('${report.totalProxies}'),
        ),
        if (report.droppedDialerCount > 0)
          ListItem(
            leading: GlyphIcon(
              AppGlyphs.warning,
              color: context.colorScheme.error,
            ),
            title: const Text('已移除失效链式字段'),
            subtitle: Text(
              report.brokenChainNodes.isEmpty
                  ? '原 dialer-proxy 指向源策略组或不存在的节点，已保留节点并移除链式字段'
                  : '原 dialer-proxy 指向源策略组或不存在的节点，已保留节点并移除链式字段：${report.brokenChainNodes.join('、')}',
            ),
            trailing: Text('${report.droppedDialerCount}'),
          ),
        if (report.skippedProxyProviders > 0)
          ListItem(
            leading: GlyphIcon(
              AppGlyphs.info,
              color: context.colorScheme.onSurfaceVariant,
            ),
            title: const Text('已跳过嵌套 proxy-providers'),
            subtitle: const Text('当前版本仅合并源订阅内的直连 proxies，未展开外部代理集合'),
            trailing: Text('${report.skippedProxyProviders}'),
          ),
        if (report.privateDnsSources.isNotEmpty ||
            report.hostsSources.isNotEmpty)
          ListItem(
            leading: GlyphIcon(
              AppGlyphs.warning,
              color: context.colorScheme.error,
            ),
            title: const Text('检测到源订阅含私有 DNS / Hosts'),
            subtitle: Text(
              [
                if (report.privateDnsSources.isNotEmpty)
                  '私有 DNS：${report.privateDnsSources.join('、')}',
                if (report.hostsSources.isNotEmpty)
                  'Hosts：${report.hostsSources.join('、')}',
                '当前 MVP 未自动展开私有 DNS/Hosts，若该机场节点域名无法解析，请在覆写脚本或全局 DNS 中补充对应解析。',
              ].join('\n'),
            ),
          ),
        if (report.failedSources.isNotEmpty)
          ListItem(
            leading: GlyphIcon(
              AppGlyphs.warning,
              color: context.colorScheme.error,
            ),
            title: const Text('部分源读取失败'),
            subtitle: Text(report.failedSources.join('、')),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final allProfiles = ref.watch(profilesProvider);
    final specs = ref.watch(aggregateProfilesProvider);
    final scripts = ref.watch(scriptsProvider).value ?? const <Script>[];
    final lockedScripts = ref.watch(lockedScriptIdsProvider);
    final profileMap = {for (final p in allProfiles) p.id: p};
    final candidates = _candidateProfiles(allProfiles, specs);
    final currentReport = widget.profileId == null
        ? null
        : specs[widget.profileId]?.lastReport;
    final versionBlockMessage = ref
        .read(aggregateProfilesProvider.notifier)
        .unsupportedVersionMessage;
    final bannerError = versionBlockMessage ?? currentReport?.lastError;

    return Scaffold(
      title: _isEditing ? '编辑聚合配置' : '新建聚合配置',
      isLoading: _busy || _syncing,
      iconActions: [
        if (_isEditing)
          IconButtonData(
            glyph: AppGlyphs.sync,
            tooltip: '同步源订阅并重新合并',
            isLoading: _syncing,
            onPressed: _busy || _syncing || versionBlockMessage != null
                ? null
                : () => unawaited(_handleSyncAllSources()),
          ),
      ],
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: '保存并合并',
        isLoading: _busy,
        onPressed: _busy || _syncing || versionBlockMessage != null
            ? null
            : () => unawaited(_handleSave()),
      ),
      body: SectionsView(
        bottom: 24,
        children: [
          ErrorBanner(
            message: bannerError != null && bannerError.isNotEmpty
                ? bannerError
                : null,
          ),
          _buildBasicsSection(scripts, lockedScripts),
          _buildSelectedSourcesSection(profileMap),
          _buildInlineNodesSection(),
          _buildCandidateSourcesSection(candidates),
          _buildOptionsSection(last: currentReport == null),
          _buildReportSection(currentReport, profileMap),
        ],
      ),
    );
  }
}
