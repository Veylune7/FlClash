import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/aggregate_profile.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/models/models.dart' hide FileInfo;
import 'package:fl_clash/models/single_node_intake.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _IntakeTargetKind { libraryOnly, aggregate, custom }

@immutable
class _IntakeTarget {
  final _IntakeTargetKind kind;
  final int? profileId;

  const _IntakeTarget.libraryOnly()
    : kind = _IntakeTargetKind.libraryOnly,
      profileId = null;

  const _IntakeTarget.aggregate(int id)
    : kind = _IntakeTargetKind.aggregate,
      profileId = id;

  const _IntakeTarget.custom(int id)
    : kind = _IntakeTargetKind.custom,
      profileId = id;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _IntakeTarget &&
          other.kind == kind &&
          other.profileId == profileId;

  @override
  int get hashCode => Object.hash(kind, profileId);
}

class SingleNodeIntakeView extends ConsumerStatefulWidget {
  final int? initialProfileId;
  final int? initialAggregateProfileId;

  const SingleNodeIntakeView({
    super.key,
    this.initialProfileId,
    this.initialAggregateProfileId,
  });

  @override
  ConsumerState<SingleNodeIntakeView> createState() =>
      _SingleNodeIntakeViewState();
}

class _SingleNodeIntakeViewState extends ConsumerState<SingleNodeIntakeView> {
  final _sourceController = TextEditingController();
  final _nameController = TextEditingController();

  Map<String, dynamic>? _definition;
  SingleNodeRole _role = SingleNodeRole.landing;
  _IntakeTarget _target = const _IntakeTarget.libraryOnly();
  String _aggregateTag = '';
  bool _saveCopyToLibrary = false;
  List<AggregateDialerCandidate> _aggregateCandidates = const [];
  bool _loadingAggregateCandidates = false;
  String? _dialerTarget;
  final _selectedGroupIds = <int>{};
  String? _error;
  bool _parsing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _target = _defaultTarget();
    if (_target.kind == _IntakeTargetKind.aggregate &&
        _target.profileId != null) {
      unawaited(_activateAggregateTarget(_target.profileId!));
    }
  }

  @override
  void dispose() {
    _sourceController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  _IntakeTarget _defaultTarget() {
    if (widget.initialAggregateProfileId != null) {
      return _IntakeTarget.aggregate(widget.initialAggregateProfileId!);
    }
    if (widget.initialProfileId != null) {
      return _IntakeTarget.custom(widget.initialProfileId!);
    }
    final profiles = ref.read(profilesProvider);
    final aggregateSpecs = ref.read(aggregateProfilesProvider);
    final currentId = ref.read(currentProfileIdProvider);
    if (currentId != null && aggregateSpecs.containsKey(currentId)) {
      return _IntakeTarget.aggregate(currentId);
    }
    for (final profile in profiles) {
      if (profile.id == currentId && profile.type == ProfileType.custom) {
        return _IntakeTarget.custom(profile.id);
      }
    }
    for (final profile in profiles) {
      if (aggregateSpecs.containsKey(profile.id)) {
        return _IntakeTarget.aggregate(profile.id);
      }
    }
    for (final profile in profiles) {
      if (profile.type == ProfileType.custom) {
        return _IntakeTarget.custom(profile.id);
      }
    }
    return const _IntakeTarget.libraryOnly();
  }

  Future<void> _activateAggregateTarget(int aggregateProfileId) async {
    setState(() {
      _loadingAggregateCandidates = true;
      _aggregateCandidates = const [];
    });
    final notifier = ref.read(aggregateProfilesProvider.notifier);
    final specs = await notifier.ensureLoaded();
    final candidates = await notifier.readAggregateDialerCandidates(
      aggregateProfileId,
    );
    if (!mounted ||
        _target != _IntakeTarget.aggregate(aggregateProfileId)) {
      return;
    }
    final spec = specs[aggregateProfileId];
    final nextTag = spec == null
        ? 'N1'
        : defaultInlineNodeTag(spec.inlineNodes.length + 1, taken: spec.allTags);
    setState(() {
      _aggregateTag = nextTag;
      _aggregateCandidates = candidates;
      _loadingAggregateCandidates = false;
    });
  }

  List<Profile> _customProfiles(WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    return [
      for (final profile in profiles)
        if (profile.type == ProfileType.custom) profile,
    ];
  }

  List<Profile> _aggregateProfiles(
    WidgetRef ref,
    Map<int, AggregateProfileSpec> specs,
  ) {
    final profiles = ref.watch(profilesProvider);
    return [
      for (final profile in profiles)
        if (specs.containsKey(profile.id)) profile,
    ];
  }

  Future<void> _handlePaste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      dialogs.showBanner('剪贴板为空，请先复制节点链接或 YAML', level: BannerLevel.warning);
      return;
    }
    _sourceController.text = text;
    await _parseSource(text);
  }

  Future<void> _handleScan() async {
    String? scanned;
    if (system.isDesktop) {
      scanned = await globalState.safeRun<String?>(picker.pickerConfigQRCode);
    } else {
      scanned = await BaseNavigator.push<String>(context, const ScanPage());
    }
    if (scanned == null || scanned.trim().isEmpty || !mounted) {
      return;
    }
    _sourceController.text = scanned.trim();
    await _parseSource(scanned.trim());
  }

  Future<void> _handleImportFile() async {
    final file = await globalState.safeRun(picker.pickerFile);
    if (file == null || !mounted) {
      return;
    }
    final bytes = await globalState.safeRun(file.readBytes);
    if (bytes == null || !mounted) {
      return;
    }
    final text = utf8.decode(bytes, allowMalformed: true).trim();
    if (text.isEmpty) {
      dialogs.showBanner('所选文件内容为空', level: BannerLevel.warning);
      return;
    }
    _sourceController.text = text;
    await _parseSource(text);
  }

  void _handleClear() {
    _sourceController.clear();
    _nameController.clear();
    setState(() {
      _definition = null;
      _error = null;
    });
  }

  Future<void> _parseSource(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _definition = null;
        _error = '请输入节点分享链接或单节点 YAML 配置。';
      });
      return;
    }
    setState(() {
      _parsing = true;
      _error = null;
    });
    try {
      Map<String, dynamic>? parsed;
      var extraCount = 0;
      if (looksLikeYamlProxy(trimmed)) {
        final yamlNodes = extractYamlProxyDefinitions(trimmed);
        if (yamlNodes.isNotEmpty) {
          parsed = yamlNodes.first;
          extraCount = yamlNodes.length - 1;
        }
      }
      if (parsed == null) {
        final links = extractShareLinkLines(trimmed);
        if (links.isNotEmpty) {
          final decoded = await ref
              .read(coreHandlerProvider)
              .decodeShareLinks([links.first]);
          if (decoded.isNotEmpty && decoded.first.isNotEmpty) {
            parsed = Map<String, dynamic>.from(decoded.first.first)
              ..remove('dialer-proxy');
            extraCount =
                (links.length - 1) + (decoded.first.length - 1);
          }
        }
      }
      if (parsed == null) {
        final yamlNodes = extractYamlProxyDefinitions(trimmed);
        if (yamlNodes.isNotEmpty) {
          parsed = yamlNodes.first;
          extraCount = yamlNodes.length - 1;
        }
      }
      if (!mounted) {
        return;
      }
      if (parsed == null) {
        setState(() {
          _definition = null;
          _error = '无法识别节点内容，请粘贴有效的分享链接（如 vless:// / ss://）或 Clash 节点 YAML。';
        });
        return;
      }
      final resolved = parsed;
      final rejected = await ref.read(coreHandlerProvider).validateProxies([
        resolved,
      ]);
      if (!mounted) {
        return;
      }
      if (rejected[0] case final issue?) {
        setState(() {
          _definition = resolved;
          _nameController.text = linkProxyName(resolved);
          _error = '内核校验未通过：${sanitizeAggregateLogError(issue)}';
        });
        return;
      }
      setState(() {
        _definition = resolved;
        _nameController.text = linkProxyName(resolved);
        _error = null;
      });
      if (extraCount > 0) {
        dialogs.showBanner('检测到多条节点，已自动载入第 1 条用于单节点入库');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '解析失败：${sanitizeAggregateLogError(error)}';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _parsing = false;
        });
      }
    }
  }

  Future<void> _selectDialer(
    BuildContext context,
    int profileId,
    List<ProxyGroup> groups,
    Map<String, String> existingDialers,
  ) async {
    final previewName = _previewNodeName();
    final loopOf = landingDialerLoopsOf(
      groups,
      selectedGroupIds: _selectedGroupIds,
      nodeName: previewName,
      existingDialers: existingDialers,
    );
    bool loops(String target) => loopOf(target).isNotEmpty;
    final proxies =
        ref.read(customProxiesProvider).value ?? const <CustomProxy>[];
    final profileData = ref.read(customProfileDataProvider(profileId));
    final named = profileData?.namedProxies ?? const <String>{};
    final groupTypes = {
      for (final group in groups)
        if (!loops(group.name)) group.name: group.type.value,
    };
    final nodeTypes = {
      for (final proxy in proxies)
        if (named.contains(proxy.name) && !loops(proxy.name))
          proxy.name: proxy.type,
    };
    final picked = await showNestedSheet<String>(
      context,
      builder: (_) => SelectionSheet<String>(
        title: '选择前置代理',
        sections: [
          const SelectionSection(items: ['']),
          SelectionSection(
            label: '策略组',
            items: groupTypes.keys.toList(),
            subtitleBuilder: (_, name) => groupTypes[name],
          ),
          SelectionSection(
            label: '已引用的本地节点',
            items: nodeTypes.keys.toList(),
            subtitleBuilder: (_, name) => nodeTypes[name],
          ),
        ],
        labelBuilder: (item) => item.isEmpty ? '不设置前置代理' : item,
        selectedOf: (_) => _dialerTarget ?? '',
        onSelected: (item) => Navigator.of(context).pop(item),
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _dialerTarget = picked.isEmpty ? null : picked;
      _error = null;
    });
  }

  Future<void> _selectAggregateDialer(
    BuildContext context,
    AggregateProfileSpec spec,
  ) async {
    final effectiveTag = _effectiveAggregateTag(spec);
    final previewName = previewAggregateFinalNodeName(
      rawName: _previewNodeName(),
      tag: effectiveTag,
      enablePrefix: spec.enablePrefix,
      existingNames: [for (final c in _aggregateCandidates) c.name],
    );
    final existingDialers = {
      for (final c in _aggregateCandidates) c.name: ?c.dialerProxy,
    };
    final loopOf = aggregateDialerLoopsOf(
      nodeName: previewName,
      existingDialers: existingDialers,
    );
    final available = [
      for (final c in _aggregateCandidates)
        if (loopOf(c.name).isEmpty) c,
    ];
    final subtitles = {
      for (final c in available)
        c.name: c.dialerProxy == null
            ? c.type
            : '${c.type} · 前置：${c.dialerProxy}',
    };
    final picked = await showNestedSheet<String>(
      context,
      builder: (_) => SelectionSheet<String>(
        title: '选择聚合内前置节点',
        sections: [
          const SelectionSection(items: ['']),
          SelectionSection(
            label: '聚合内已有节点（${available.length}）',
            items: [for (final c in available) c.name],
            subtitleBuilder: (_, name) => subtitles[name],
          ),
        ],
        labelBuilder: (item) => item.isEmpty ? '不设置前置代理' : item,
        selectedOf: (_) => _dialerTarget ?? '',
        onSelected: (item) => Navigator.of(context).pop(item),
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _dialerTarget = picked.isEmpty ? null : picked;
      _error = null;
    });
  }

  String _effectiveAggregateTag(AggregateProfileSpec spec) {
    final typed = _aggregateTag.trim();
    if (typed.isNotEmpty) return typed;
    return defaultInlineNodeTag(spec.inlineNodes.length + 1, taken: spec.allTags);
  }

  String? _previewDisplayName() {
    final typed = _nameController.text.trim();
    if (typed.isNotEmpty) {
      return typed;
    }
    final def = _definition;
    if (def == null) {
      return null;
    }
    final parsed = linkProxyName(def).trim();
    if (parsed.isNotEmpty) {
      return parsed;
    }
    final type = def['type']?.toString().trim() ?? '';
    return type.isEmpty ? null : type;
  }

  String _previewNodeName() => _previewDisplayName() ?? '__pending_node__';

  Future<void> _handleSaveToAggregate({
    required int aggregateProfileId,
    required Map<String, dynamic> definition,
  }) async {
    final notifier = ref.read(aggregateProfilesProvider.notifier);
    final specs = await notifier.ensureLoaded();
    if (!mounted) return;
    if (notifier.isWriteBlockedByVersion) {
      setState(() {
        _error = notifier.unsupportedVersionMessage;
      });
      return;
    }
    final spec = specs[aggregateProfileId];
    final aggProfile = ref
        .read(profilesProvider)
        .getProfile(aggregateProfileId);
    if (spec == null || aggProfile == null) {
      setState(() {
        _error = '目标聚合配置不存在或已被删除。';
      });
      return;
    }
    final tag = _effectiveAggregateTag(spec);
    final tagErr = validateAggregateTag(tag, existingTags: spec.allTags);
    if (tagErr != null) {
      setState(() {
        _error = '短标签「$tag」无效：$tagErr';
      });
      return;
    }
    final type = definition['type']?.toString().trim() ?? '';
    if (type.isEmpty) {
      setState(() {
        _error = '请先解析或填写包含有效协议类型（type）的节点配置。';
      });
      return;
    }
    final rawName = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : linkProxyName(definition);
    final resolvedName = rawName.isEmpty ? type : rawName;
    final cleaned = canonicalizeProxyDefinition(
      <String, dynamic>{...definition, 'name': resolvedName},
    )..remove('dialer-proxy');
    final effectiveDialer = _role == SingleNodeRole.landing
        ? _dialerTarget?.trim()
        : null;
    if (effectiveDialer != null && effectiveDialer.isNotEmpty) {
      final previewName = previewAggregateFinalNodeName(
        rawName: resolvedName,
        tag: tag,
        enablePrefix: spec.enablePrefix,
        existingNames: [for (final c in _aggregateCandidates) c.name],
      );
      final existingDialers = {
        for (final c in _aggregateCandidates) c.name: ?c.dialerProxy,
      };
      final loop = aggregateDialerLoopsOf(
        nodeName: previewName,
        existingDialers: existingDialers,
      )(effectiveDialer);
      if (loop.isNotEmpty) {
        setState(() {
          _error = '前置节点「$effectiveDialer」会与当前节点构成环路，请更换前置或修改节点名称。';
        });
        return;
      }
    }
    final rejected = await ref.read(coreHandlerProvider).validateProxies([
      cleaned,
    ]);
    if (!mounted) return;
    if (rejected[0] case final issue?) {
      setState(() {
        _error = '内核校验未通过：${sanitizeAggregateLogError(issue)}';
      });
      return;
    }

    CustomProxy? libraryProxy;
    if (_saveCopyToLibrary) {
      final (existingProxies, groupNames) = await (
        ref.read(customProxiesProvider.future),
        ref.read(customGroupNamesProvider.future),
      ).wait;
      if (!mounted) return;
      final libraryTaken = {
        ...reservedCustomProxyNames,
        ...groupNames,
        for (final proxy in existingProxies) proxy.name,
      };
      final libraryName = freeProxyName(resolvedName, libraryTaken);
      libraryProxy = CustomProxy.fromDefinition(
        <String, dynamic>{...cleaned, 'name': libraryName},
        id: snowflake.id,
      );
    }

    final inlineSource = AggregateInlineNodeSource(
      id: '${snowflake.id}',
      tag: tag,
      definition: cleaned,
      dialerProxy: effectiveDialer != null && effectiveDialer.isNotEmpty
          ? effectiveDialer
          : null,
    );
    final report = await notifier.addInlineNodeToAggregate(
      aggregateProfileId: aggregateProfileId,
      node: inlineSource,
    );
    if (!mounted) return;
    if (libraryProxy != null) {
      ref.read(customProxiesProvider.notifier).put(libraryProxy);
    }
    final bannerText = report.hasWarnings
        ? '已加入聚合「${aggProfile.realLabel}」并合并 ${report.totalProxies} 个节点（存在提示项）'
        : (inlineSource.dialerProxy != null
              ? '已加入聚合「${aggProfile.realLabel}」并绑定前置「${inlineSource.dialerProxy}」'
              : '已加入聚合「${aggProfile.realLabel}」并合并 ${report.totalProxies} 个节点');
    dialogs.showBanner(
      bannerText,
      level: report.hasWarnings ? BannerLevel.warning : BannerLevel.success,
    );
    Navigator.of(context).pop();
  }

  Future<void> _handleSave() async {
    if (_saving) {
      return;
    }
    if (_definition == null && _sourceController.text.trim().isNotEmpty) {
      await _parseSource(_sourceController.text);
    }
    final definition = _definition;
    if (definition == null || !mounted) {
      setState(() {
        _error ??= '请先粘贴、扫码、导入文件或手动输入并解析节点。';
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_target.kind == _IntakeTargetKind.aggregate &&
          _target.profileId != null) {
        await _handleSaveToAggregate(
          aggregateProfileId: _target.profileId!,
          definition: definition,
        );
        return;
      }
      final (existingProxies, groupNames) = await (
        ref.read(customProxiesProvider.future),
        ref.read(customGroupNamesProvider.future),
      ).wait;
      if (!mounted) {
        return;
      }
      final targetProfileId = _target.kind == _IntakeTargetKind.custom
          ? _target.profileId
          : null;
      final groups = targetProfileId == null
          ? const <ProxyGroup>[]
          : await ref.read(proxyGroupsProvider(targetProfileId).future);
      final dialersMap = targetProfileId == null
          ? const <int, String>{}
          : await ref.read(proxyDialersProvider(targetProfileId).future);
      if (!mounted) {
        return;
      }
      final dialersByName = {
        for (final proxy in existingProxies)
          proxy.name: ?dialersMap[proxy.id],
      };
      final plan = buildSingleNodeSavePlan(
        definition: definition,
        preferredName: _nameController.text,
        role: _role,
        existingProxies: existingProxies,
        existingGroupNames: groupNames,
        profileGroups: groups,
        existingDialers: dialersByName,
        selectedGroupIds: targetProfileId == null
            ? const <int>{}
            : _selectedGroupIds,
        dialerTarget: targetProfileId == null ? null : _dialerTarget,
        proxyId: snowflake.id,
      );
      if (!plan.isValid) {
        setState(() {
          _error = plan.error;
        });
        return;
      }
      final savedProxy = plan.proxy!;
      final rejected = await ref.read(coreHandlerProvider).validateProxies([
        savedProxy.definition,
      ]);
      if (!mounted) {
        return;
      }
      if (rejected[0] case final issue?) {
        setState(() {
          _error = '内核校验未通过：$issue';
        });
        return;
      }
      ref.read(customProxiesProvider.notifier).put(savedProxy);
      if (targetProfileId != null) {
        if (_selectedGroupIds.isNotEmpty) {
          ref
              .read(proxyGroupsProvider(targetProfileId).notifier)
              .setAll(plan.updatedGroups);
        }
        if (plan.dialerTarget != null) {
          ref
              .read(proxyDialersProvider(targetProfileId).notifier)
              .set(savedProxy.id, plan.dialerTarget);
        }
        ref.read(profilesActionProvider.notifier).touchProfile(targetProfileId);
        if (ref.read(currentProfileIdProvider) == targetProfileId) {
          ref.read(setupActionProvider.notifier).autoApplyProfile();
        }
      }
      if (mounted) {
        dialogs.showBanner(
          plan.dialerTarget != null
              ? '已入库并绑定前置「${plan.dialerTarget}」'
              : '已存入本地节点库',
          level: BannerLevel.success,
        );
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = sanitizeAggregateLogError(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Widget _buildQuickImportRow() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          TonalButton(
            glyph: AppGlyphs.paste,
            label: '剪贴板',
            onPressed: _parsing ? null : _handlePaste,
          ),
          TonalButton(
            glyph: AppGlyphs.qrCode,
            label: '扫码',
            onPressed: _parsing ? null : _handleScan,
          ),
          TonalButton(
            glyph: AppGlyphs.importFile,
            label: '文件',
            onPressed: _parsing ? null : _handleImportFile,
          ),
          TonalButton(
            glyph: AppGlyphs.clearAll,
            label: '清空',
            onPressed: _parsing ? null : _handleClear,
          ),
        ],
      ),
    );
  }

  Widget _buildSourceSection(BuildContext context) {
    final definition = _definition;
    final parsedProxy = definition == null
        ? null
        : CustomProxy(id: -1, definition: definition);
    return generateSection(
      title: '节点来源',
      footer: '支持粘贴单条分享链接或 Clash 节点 YAML；解析复用内核编解码与字段校验。',
      items: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildQuickImportRow(),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _sourceController,
                minLines: 3,
                maxLines: 6,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                decoration: const InputDecoration(
                  hintText: '粘贴 vless://、ss://、trojan://、hy2:// 或节点 YAML',
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(bottom: parsedProxy != null ? 12 : 4),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  onPressed: _parsing
                      ? null
                      : () => unawaited(_parseSource(_sourceController.text)),
                  child: Text(_parsing ? '解析中…' : '解析并校验'),
                ),
              ),
            ),
          ],
        ),
        if (parsedProxy != null) ...[
          FormRow(
            title: '节点名称',
            trailing: FormRowTextField(
              controller: _nameController,
              hintText: '留空自动命名',
              onChanged: (_) => setState(() {}),
            ),
          ),
          ListItem(
            title: const Text('协议与地址'),
            subtitle: Text(
              '${parsedProxy.type}  ·  ${parsedProxy.address ?? '-'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRoleSection(BuildContext context) {
    return generateSection(
      title: '节点用途',
      footer: '支持直接落入聚合配置（与订阅源合并后共同走同一套覆写脚本）或自定义配置；普通单条订阅不会自动注入本地节点。',
      items: [
        Padding(
          padding: const EdgeInsets.symmetric(
            vertical: segmentedControlOverhangY + 2,
          ),
          child: SegmentedControl<SingleNodeRole>(
            segments: const [
              (SingleNodeRole.landing, '落地节点（链式）'),
              (SingleNodeRole.regular, '常规节点'),
            ],
            value: _role,
            onChanged: (next) {
              setState(() {
                _role = next;
                if (next == SingleNodeRole.regular) {
                  _dialerTarget = null;
                }
                _error = null;
              });
            },
          ),
        ),
      ],
    );
  }

  _IntakeTarget _resolveActiveTarget(
    List<Profile> aggregateProfiles,
    List<Profile> customProfiles,
  ) {
    if (_target.kind == _IntakeTargetKind.aggregate &&
        aggregateProfiles.any((p) => p.id == _target.profileId)) {
      return _target;
    }
    if (_target.kind == _IntakeTargetKind.custom &&
        customProfiles.any((p) => p.id == _target.profileId)) {
      return _target;
    }
    return const _IntakeTarget.libraryOnly();
  }

  Widget _buildBindingSections(
    BuildContext context,
    List<Profile> aggregateProfiles,
    Map<int, AggregateProfileSpec> aggregateSpecs,
    List<Profile> customProfiles,
    _IntakeTarget activeTarget,
  ) {
    if (aggregateProfiles.isEmpty && customProfiles.isEmpty) {
      return generateSection(
        title: '生效配置',
        footer: '当前尚无聚合配置或自定义配置，保存后节点将存入本地节点库，创建配置后可随时加入。',
        last: true,
        items: const [
          ListItem(title: Text('目标配置'), subtitle: Text('仅存入本地节点库')),
        ],
      );
    }

    final aggregateById = {for (final p in aggregateProfiles) p.id: p};
    final customById = {for (final p in customProfiles) p.id: p};
    final options = <_IntakeTarget>[
      const _IntakeTarget.libraryOnly(),
      for (final p in aggregateProfiles) _IntakeTarget.aggregate(p.id),
      for (final p in customProfiles) _IntakeTarget.custom(p.id),
    ];

    final targetSelectorSection = generateSection(
      title: '生效配置',
      last: activeTarget.kind == _IntakeTargetKind.libraryOnly,
      items: [
        ListItem<_IntakeTarget>.options(
          title: const Text('目标配置'),
          options: options,
          value: activeTarget,
          textBuilder: (target) => switch (target.kind) {
            _IntakeTargetKind.libraryOnly => '仅存入本地节点库',
            _IntakeTargetKind.aggregate =>
              '聚合 · ${aggregateById[target.profileId]?.realLabel ?? '#${target.profileId}'}',
            _IntakeTargetKind.custom =>
              '自定义 · ${customById[target.profileId]?.realLabel ?? '#${target.profileId}'}',
          },
          onChanged: (next) {
            setState(() {
              _target = next;
              _dialerTarget = null;
              _selectedGroupIds.clear();
              _error = null;
            });
            if (next.kind == _IntakeTargetKind.aggregate &&
                next.profileId != null) {
              unawaited(_activateAggregateTarget(next.profileId!));
            }
          },
        ),
      ],
    );

    if (activeTarget.kind == _IntakeTargetKind.aggregate) {
      final aggId = activeTarget.profileId!;
      final spec = aggregateSpecs[aggId];
      if (spec == null) {
        return targetSelectorSection;
      }
      final effectiveTag = _effectiveAggregateTag(spec);
      final displayName = _previewDisplayName();
      final finalPreviewName = displayName == null
          ? null
          : previewAggregateFinalNodeName(
              rawName: displayName,
              tag: effectiveTag,
              enablePrefix: spec.enablePrefix,
              existingNames: [for (final c in _aggregateCandidates) c.name],
            );
      final definition = _definition;
      final dialerTarget = _dialerTarget;
      final udpWarning =
          _role == SingleNodeRole.landing &&
              dialerTarget != null &&
              definition != null
          ? aggregateDialerUdpWarningOf(
              dialerTarget: dialerTarget,
              landingDefinition: definition,
              candidates: _aggregateCandidates,
            )
          : null;
      return SectionColumn(
        children: [
          targetSelectorSection,
          generateSection(
            title: '聚合来源设置',
            footer: spec.excludeAdNodes
                ? '作为单节点源并入该聚合配置，重建时与订阅源共同执行覆写脚本；当前聚合已开启非节点过滤，若单节点原名命中过滤词也会被跳过。'
                : '作为单节点源并入该聚合配置，重建时自动与订阅源共同执行覆写脚本（支持 MyClash 与 customProxyConfigs），并持久化进聚合配方与备份。',
            last: _role != SingleNodeRole.landing,
            items: [
              ListItem.input(
                title: const Text('短标签（前缀）'),
                subtitle: Text(
                  spec.enablePrefix
                      ? '$effectiveTag · 已启用前缀'
                      : '$effectiveTag · 当前聚合未启用前缀',
                ),
                dialogTitle: '编辑单节点短标签',
                value: effectiveTag,
                hintText: '例如 N1、L1（避开域名、地区词与倍率）',
                maxLength: 16,
                validator: (value) => validateAggregateTag(
                  value ?? '',
                  existingTags: spec.allTags,
                ),
                onChanged: (value) {
                  final next = value?.trim();
                  if (next != null && next.isNotEmpty) {
                    setState(() {
                      _aggregateTag = next;
                      _error = null;
                    });
                  }
                },
              ),
              ListItem(
                title: const Text('合并后最终名'),
                subtitle: Text(
                  finalPreviewName ?? '解析节点后显示合并后最终名',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ListItem.toggle(
                title: const Text('同时保存到本地节点库'),
                subtitle: const Text(
                  '关闭时节点凭据仅存于此聚合配方，删除聚合会一并清除；开启后会在本地节点库保留独立副本，删除聚合不影响节点库副本',
                ),
                value: _saveCopyToLibrary,
                onChanged: (value) =>
                    setState(() => _saveCopyToLibrary = value),
              ),
            ],
          ),
          if (_role == SingleNodeRole.landing)
            generateSection(
              title: '链式前置代理（dialer-proxy）',
              footer:
                  udpWarning ??
                  '已自动过滤会形成环路的聚合内节点；若前置节点后续被移除，聚合重建时会自动剥离失效链式字段并保留本节点。',
              last: true,
              items: [
                ListItem(
                  leading: const GlyphIcon(AppGlyphs.link),
                  title: const Text('前置节点'),
                  subtitle: Text(
                    _dialerTarget ??
                        (_loadingAggregateCandidates
                            ? '正在读取聚合内节点…'
                            : (_aggregateCandidates.isEmpty
                                  ? '当前聚合暂无可选前置节点（将直接出站）'
                                  : '未选择（点击选择聚合内前置节点）')),
                    style: udpWarning != null
                        ? context.listCaptionStyle.copyWith(
                            color: context.colorScheme.warning,
                          )
                        : null,
                  ),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward),
                  onTap: _loadingAggregateCandidates ||
                          _aggregateCandidates.isEmpty
                      ? null
                      : () => unawaited(_selectAggregateDialer(context, spec)),
                ),
              ],
            ),
        ],
      );
    }

    if (activeTarget.kind == _IntakeTargetKind.libraryOnly) {
      return targetSelectorSection;
    }

    final profileId = activeTarget.profileId!;
    final groups =
        ref.watch(proxyGroupsProvider(profileId)).value ??
        const <ProxyGroup>[];
    final profileData = ref.watch(customProfileDataProvider(profileId));
    final proxies =
        ref.watch(customProxiesProvider).value ?? const <CustomProxy>[];
    final existingDialers = profileData?.dialers ?? const <String, String>{};
    final dialerTarget = _dialerTarget;
    final definition = _definition;
    final udpWarning =
        _role == SingleNodeRole.landing &&
            dialerTarget != null &&
            definition != null
        ? dialerUdpWarningOf(
            dialerTarget: dialerTarget,
            landingDefinition: definition,
            groups: groups,
            proxies: proxies,
          )
        : null;
    return SectionColumn(
      children: [
        targetSelectorSection,
        if (_role == SingleNodeRole.landing)
          generateSection(
            title: '链式前置代理（dialer-proxy）',
            footer: udpWarning ?? '已自动过滤会形成环路的前置策略组与节点。',
            items: [
              ListItem(
                leading: const GlyphIcon(AppGlyphs.link),
                title: const Text('前置策略组或节点'),
                subtitle: Text(
                  _dialerTarget ?? '未选择（点击选择前置）',
                  style: udpWarning != null
                      ? context.listCaptionStyle.copyWith(
                          color: context.colorScheme.warning,
                        )
                      : null,
                ),
                trailing: const GlyphIcon(AppGlyphs.chevronForward),
                onTap: () => unawaited(
                  _selectDialer(context, profileId, groups, existingDialers),
                ),
              ),
            ],
          ),
        generateSection(
          title: _role == SingleNodeRole.landing
              ? '将落地节点加入以下策略组'
              : '将节点加入以下策略组',
          footer: groups.isEmpty
              ? '该自定义配置尚未创建策略组，可先保存入库，稍后再到策略组中添加。'
              : '勾选后保存会自动将节点追加到所选策略组，并绑定前置代理。',
          last: true,
          items: [
            for (final group in groups)
              ListItem.checkbox(
                title: Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(group.type.value),
                value: _selectedGroupIds.contains(group.id),
                onChanged: (checked) {
                  setState(() {
                    if (checked == true) {
                      _selectedGroupIds.add(group.id);
                    } else {
                      _selectedGroupIds.remove(group.id);
                    }
                    _error = null;
                  });
                },
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final aggregateSpecs = ref.watch(aggregateProfilesProvider);
    final aggregateProfiles = _aggregateProfiles(ref, aggregateSpecs);
    final customProfiles = _customProfiles(ref);
    final activeTarget = _resolveActiveTarget(
      aggregateProfiles,
      customProfiles,
    );
    final aggregateNotifier = ref.read(aggregateProfilesProvider.notifier);
    final versionBlockMessage =
        activeTarget.kind == _IntakeTargetKind.aggregate
        ? aggregateNotifier.unsupportedVersionMessage
        : null;
    final loopError = _currentLoopError(activeTarget, aggregateSpecs);
    final bannerMessage = versionBlockMessage ?? _error ?? loopError;
    return Scaffold(
      title: '添加单节点',
      isLoading: _parsing || _saving,
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: '保存节点',
        isLoading: _saving,
        onPressed: _saving || loopError != null || versionBlockMessage != null
            ? null
            : () => unawaited(_handleSave()),
      ),
      body: SectionsView(
        bottom: 24,
        banner: ErrorBanner(message: bannerMessage),
        children: [
          _buildSourceSection(context),
          _buildRoleSection(context),
          _buildBindingSections(
            context,
            aggregateProfiles,
            aggregateSpecs,
            customProfiles,
            activeTarget,
          ),
        ],
      ),
    );
  }

  String? _currentLoopError(
    _IntakeTarget activeTarget,
    Map<int, AggregateProfileSpec> aggregateSpecs,
  ) {
    final dialerTarget = _dialerTarget;
    if (_role != SingleNodeRole.landing || dialerTarget == null) {
      return null;
    }
    if (activeTarget.kind == _IntakeTargetKind.aggregate) {
      final spec = aggregateSpecs[activeTarget.profileId];
      if (spec == null) return null;
      final previewName = previewAggregateFinalNodeName(
        rawName: _previewNodeName(),
        tag: _effectiveAggregateTag(spec),
        enablePrefix: spec.enablePrefix,
        existingNames: [for (final c in _aggregateCandidates) c.name],
      );
      final existingDialers = {
        for (final c in _aggregateCandidates) c.name: ?c.dialerProxy,
      };
      final loop = aggregateDialerLoopsOf(
        nodeName: previewName,
        existingDialers: existingDialers,
      )(dialerTarget);
      if (loop.isEmpty) {
        return null;
      }
      return '前置节点「$dialerTarget」会与当前节点构成环路，请更换前置或修改节点名称。';
    }
    if (activeTarget.kind != _IntakeTargetKind.custom ||
        activeTarget.profileId == null ||
        _selectedGroupIds.isEmpty) {
      return null;
    }
    final profileId = activeTarget.profileId!;
    final groups =
        ref.watch(proxyGroupsProvider(profileId)).value ?? const <ProxyGroup>[];
    final profileData = ref.watch(customProfileDataProvider(profileId));
    final loop = landingDialerLoopsOf(
      groups,
      selectedGroupIds: _selectedGroupIds,
      nodeName: _previewNodeName(),
      existingDialers: profileData?.dialers ?? const {},
    )(dialerTarget);
    if (loop.isEmpty) {
      return null;
    }
    return '前置代理「$dialerTarget」会与当前已选策略组构成环路，请取消对应策略组或更换前置。';
  }
}
