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

part 'single_node_intake_save.dart';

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

abstract class _SingleNodeIntakeHost
    extends ConsumerState<SingleNodeIntakeView> {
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
    if (!mounted || _target != _IntakeTarget.aggregate(aggregateProfileId)) {
      return;
    }
    final spec = specs[aggregateProfileId];
    final nextTag = spec == null
        ? 'N1'
        : defaultInlineNodeTag(
            spec.inlineNodes.length + 1,
            taken: spec.allTags,
          );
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
          final decoded = await ref.read(coreHandlerProvider).decodeShareLinks([
            links.first,
          ]);
          if (decoded.isNotEmpty && decoded.first.isNotEmpty) {
            parsed = Map<String, dynamic>.from(decoded.first.first)
              ..remove('dialer-proxy');
            extraCount = (links.length - 1) + (decoded.first.length - 1);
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
    return defaultInlineNodeTag(
      spec.inlineNodes.length + 1,
      taken: spec.allTags,
    );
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

  Future<CustomProxy?> _libraryCopyIfRequested(
    Map<String, dynamic> cleaned,
    String resolvedName,
  ) async {
    if (!_saveCopyToLibrary) return null;
    final (existingProxies, groupNames) = await (
      ref.read(customProxiesProvider.future),
      ref.read(customGroupNamesProvider.future),
    ).wait;
    if (!mounted) return null;
    final libraryTaken = {
      ...reservedCustomProxyNames,
      ...groupNames,
      for (final proxy in existingProxies) proxy.name,
    };
    final libraryName = freeProxyName(resolvedName, libraryTaken);
    return CustomProxy.fromDefinition(<String, dynamic>{
      ...cleaned,
      'name': libraryName,
    }, id: snowflake.id);
  }
}

class _SingleNodeIntakeViewState extends _SingleNodeIntakeHost
    with _SingleNodeIntakeSave {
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
    final versionBlockMessage = activeTarget.kind == _IntakeTargetKind.aggregate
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
}
