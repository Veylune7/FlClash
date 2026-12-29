import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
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

Future<void> pushSingleNodeIntake(
  BuildContext context, {
  int? initialProfileId,
}) {
  return BaseNavigator.push<void>(
    context,
    SingleNodeIntakeView(initialProfileId: initialProfileId),
  );
}

class SingleNodeIntakeView extends ConsumerStatefulWidget {
  final int? initialProfileId;

  const SingleNodeIntakeView({super.key, this.initialProfileId});

  @override
  ConsumerState<SingleNodeIntakeView> createState() =>
      _SingleNodeIntakeViewState();
}

class _SingleNodeIntakeViewState extends ConsumerState<SingleNodeIntakeView> {
  final _sourceController = TextEditingController();
  final _nameController = TextEditingController();

  Map<String, dynamic>? _definition;
  SingleNodeRole _role = SingleNodeRole.landing;
  int? _targetProfileId;
  String? _dialerTarget;
  final _selectedGroupIds = <int>{};
  String? _error;
  bool _parsing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _targetProfileId = widget.initialProfileId ?? _defaultCustomProfileId();
  }

  @override
  void dispose() {
    _sourceController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  int? _defaultCustomProfileId() {
    final profiles = ref.read(profilesProvider);
    final currentId = ref.read(currentProfileIdProvider);
    for (final profile in profiles) {
      if (profile.id == currentId && profile.type == ProfileType.custom) {
        return profile.id;
      }
    }
    for (final profile in profiles) {
      if (profile.type == ProfileType.custom) {
        return profile.id;
      }
    }
    return null;
  }

  List<Profile> _customProfiles(WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    return [
      for (final profile in profiles)
        if (profile.type == ProfileType.custom) profile,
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
          _error = '内核校验未通过：$issue';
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
          _error = '解析失败：${compactError(error)}';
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

  String _previewNodeName() {
    final typed = _nameController.text.trim();
    if (typed.isNotEmpty) {
      return typed;
    }
    final def = _definition;
    return def == null ? '__pending_node__' : linkProxyName(def);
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
      final (existingProxies, groupNames) = await (
        ref.read(customProxiesProvider.future),
        ref.read(customGroupNamesProvider.future),
      ).wait;
      if (!mounted) {
        return;
      }
      final targetProfileId = _targetProfileId;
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
          if (dialersMap[proxy.id] case final target?) proxy.name: target,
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
          _error = compactError(error);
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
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
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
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
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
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
      footer: '仅在自定义配置内生效；普通 URL/本地订阅与脚本模式不会自动注入本地节点。',
      items: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: segmentedControlOverhangY + 4,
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

  Widget _buildBindingSections(
    BuildContext context,
    List<Profile> customProfiles,
  ) {
    if (customProfiles.isEmpty) {
      return generateSection(
        title: '生效配置',
        footer: '当前尚无自定义配置，保存后节点将存入本地节点库，创建自定义配置后可随时加入策略组。',
        items: const [
          ListItem(title: Text('目标自定义配置'), subtitle: Text('仅存入节点库')),
        ],
      );
    }
    final selectedProfile = customProfiles.where(
      (profile) => profile.id == _targetProfileId,
    ).firstOrNull;
    final profileId = selectedProfile?.id;
    final groups = profileId == null
        ? const <ProxyGroup>[]
        : ref.watch(proxyGroupsProvider(profileId)).value ??
              const <ProxyGroup>[];
    final profileData = profileId == null
        ? null
        : ref.watch(customProfileDataProvider(profileId));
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
        generateSection(
          title: '生效自定义配置',
          items: [
            ListItem<int?>.options(
              title: const Text('目标配置'),
              options: [null, for (final p in customProfiles) p.id],
              value: profileId,
              textBuilder: (id) {
                if (id == null) {
                  return '仅存入节点库';
                }
                for (final p in customProfiles) {
                  if (p.id == id) {
                    return p.realLabel;
                  }
                }
                return '仅存入节点库';
              },
              onChanged: (nextId) {
                setState(() {
                  _targetProfileId = nextId;
                  _dialerTarget = null;
                  _selectedGroupIds.clear();
                  _error = null;
                });
              },
            ),
          ],
        ),
        if (profileId != null && _role == SingleNodeRole.landing)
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
        if (profileId != null)
          generateSection(
            title: _role == SingleNodeRole.landing
                ? '将落地节点加入以下策略组'
                : '将节点加入以下策略组',
            footer: groups.isEmpty
                ? '该自定义配置尚未创建策略组，可先保存入库，稍后再到策略组中添加。'
                : '勾选后保存会自动将节点追加到所选策略组，并绑定前置代理。',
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
    final customProfiles = _customProfiles(ref);
    final selectedId = _targetProfileId;
    final activeProfileId =
        selectedId != null &&
            customProfiles.any((profile) => profile.id == selectedId)
        ? selectedId
        : null;
    final loopError = _currentLoopError(activeProfileId);
    final bannerMessage = _error ?? loopError;
    return Scaffold(
      title: '添加单节点',
      isLoading: _parsing || _saving,
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: '保存节点',
        isLoading: _saving,
        onPressed: _saving || loopError != null
            ? null
            : () => unawaited(_handleSave()),
      ),
      body: SectionsView(
        bottom: 24,
        banner: ErrorBanner(message: bannerMessage),
        children: [
          _buildSourceSection(context),
          _buildRoleSection(context),
          _buildBindingSections(context, customProfiles),
        ],
      ),
    );
  }

  String? _currentLoopError(int? profileId) {
    final dialerTarget = _dialerTarget;
    if (profileId == null ||
        _role != SingleNodeRole.landing ||
        dialerTarget == null ||
        _selectedGroupIds.isEmpty) {
      return null;
    }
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
