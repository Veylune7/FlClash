import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/custom_profile_template.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> pushStandardTemplateGenerator(
  BuildContext context, {
  required int profileId,
  required bool isEmpty,
}) {
  return BaseNavigator.push<void>(
    context,
    StandardTemplateGeneratorView(profileId: profileId, isEmpty: isEmpty),
  );
}

class StandardTemplateGeneratorView extends ConsumerStatefulWidget {
  final int profileId;
  final bool isEmpty;

  const StandardTemplateGeneratorView({
    super.key,
    required this.profileId,
    required this.isEmpty,
  });

  @override
  ConsumerState<StandardTemplateGeneratorView> createState() =>
      _StandardTemplateGeneratorViewState();
}

class _StandardTemplateGeneratorViewState
    extends ConsumerState<StandardTemplateGeneratorView> {
  final _selectedProviders = <String>{};
  final _selectedRegions = <String>{};
  final _selectedServices = <String>{};
  var _addProviderPrefix = true;
  var _includeAutoRegionGroups = true;
  var _excludeAdNodes = true;
  var _includeAntiLeakDns = true;
  var _generating = false;

  @override
  void initState() {
    super.initState();
    final providers = _availableProviders(ref.read(profilesProvider));
    final defaults = StandardTemplateOptions.defaults(
      providerLabels: [for (final p in providers) p.realLabel],
    );
    _selectedProviders.addAll(defaults.selectedProviderLabels);
    _selectedRegions.addAll(defaults.selectedRegionIds);
    _selectedServices.addAll(defaults.selectedServiceIds);
    _addProviderPrefix = defaults.addProviderPrefix;
  }

  List<Profile> _availableProviders(List<Profile> profiles) => [
    for (final profile in profiles)
      if (profile.type != ProfileType.custom) profile,
  ];

  Future<void> _handleGenerate() async {
    if (_generating) {
      return;
    }
    if (!widget.isEmpty) {
      final confirmed = await dialogs.showMessage(
        title: '替换当前自定义配置',
        message: const TextSpan(
          text: '当前自定义配置已有内容，生成标准分流模板将替换现有策略组、规则、拨号代理与覆写设置，是否继续？',
        ),
        destructive: true,
        confirmText: '继续生成',
      );
      if (confirmed != true || !mounted) {
        return;
      }
    }
    setState(() {
      _generating = true;
    });
    try {
      final profiles = _availableProviders(ref.read(profilesProvider));
      final orderedProviders = [
        for (final profile in profiles)
          if (_selectedProviders.contains(profile.realLabel)) profile.realLabel,
      ];
      final existingRuleProviders = await ref.read(
        clashProvidersProvider.future,
      );
      if (!mounted) {
        return;
      }
      final existingByUrl = <String, String>{
        for (final provider in existingRuleProviders)
          if (provider.isRemote) provider.url: provider.label,
      };
      final existingLabels = {
        for (final provider in existingRuleProviders) provider.label,
      };
      final generated = buildStandardTemplateImport(
        options: StandardTemplateOptions(
          selectedProviderLabels: orderedProviders,
          addProviderPrefix: _addProviderPrefix,
          selectedRegionIds: _selectedRegions,
          includeAutoRegionGroups: _includeAutoRegionGroups,
          excludeAdNodes: _excludeAdNodes,
          selectedServiceIds: _selectedServices,
          includeAntiLeakDns: _includeAntiLeakDns,
        ),
        existingRuleProviderUrls: existingByUrl,
        existingRuleProviderLabels: existingLabels,
      );
      await ref
          .read(profilesActionProvider.notifier)
          .importCustomProfile(widget.profileId, generated);
      if (!mounted) {
        return;
      }
      dialogs.showBanner(
        '已生成标准分流模板，可继续手工调整策略组与规则',
        level: BannerLevel.success,
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        dialogs.showBanner(compactError(error), level: BannerLevel.error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _generating = false;
        });
      }
    }
  }

  Widget _buildProvidersSection(List<Profile> providers) {
    if (providers.isEmpty) {
      return generateSection(
        title: '聚合订阅源',
        footer: '暂无普通订阅，可先生成标准分流骨架，之后在「外部资源」或策略组中再补充订阅。',
        items: const [
          ListItem(title: Text('已有订阅'), subtitle: Text('未找到 URL 或本地订阅')),
        ],
      );
    }
    final validLabels = {for (final p in providers) p.realLabel};
    final selectedCount = _selectedProviders.intersection(validLabels).length;
    return generateSection(
      title: '聚合订阅源（已选 $selectedCount / ${providers.length}）',
      footer: '所选订阅会直接作为代理集合引用，订阅定时更新时无需重新生成配置。',
      items: [
        for (final profile in providers)
          ListItem.checkbox(
            title: Text(
              profile.realLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(profile.type == ProfileType.url ? '远程订阅' : '本地文件'),
            value: _selectedProviders.contains(profile.realLabel),
            onChanged: (checked) {
              setState(() {
                if (checked == true) {
                  _selectedProviders.add(profile.realLabel);
                } else {
                  _selectedProviders.remove(profile.realLabel);
                }
              });
            },
          ),
        if (selectedCount >= 2)
          ListItem.toggle(
            title: const Text('多订阅自动添加前缀'),
            subtitle: const Text('避免不同订阅节点重名，可在外部资源中修改'),
            value: _addProviderPrefix,
            onChanged: (value) => setState(() => _addProviderPrefix = value),
          ),
      ],
    );
  }

  Widget _buildRegionsSection() {
    return generateSection(
      title: '地区策略组（复用内置正则）',
      items: [
        for (final region in standardRegionSpecs)
          ListItem.checkbox(
            title: Text(region.groupName),
            subtitle: Text(region.filterLabel),
            value: _selectedRegions.contains(region.id),
            onChanged: (checked) {
              setState(() {
                if (checked == true) {
                  _selectedRegions.add(region.id);
                } else {
                  _selectedRegions.remove(region.id);
                }
              });
            },
          ),
        ListItem.toggle(
          title: const Text('同时生成地区自动测速组'),
          subtitle: const Text('如「香港自动」，作为地区手动组默认子项'),
          value: _includeAutoRegionGroups,
          onChanged: (value) =>
              setState(() => _includeAutoRegionGroups = value),
        ),
        ListItem.toggle(
          title: const Text('过滤流量与公告等非节点项'),
          subtitle: const Text('复用内置剩余流量、到期时间、重置与官网正则'),
          value: _excludeAdNodes,
          onChanged: (value) => setState(() => _excludeAdNodes = value),
        ),
      ],
    );
  }

  Widget _buildServicesSection() {
    return generateSection(
      title: '常用服务分流组',
      footer: '规则集自动引用并按依赖顺序排布（如 AI 与 YouTube 优先于 Google），已存在的同链接规则集会自动复用。',
      items: [
        for (final service in standardServiceSpecs)
          ListItem.checkbox(
            title: Text(service.groupName),
            subtitle: Text(
              service.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            value: _selectedServices.contains(service.id),
            onChanged: (checked) {
              setState(() {
                if (checked == true) {
                  _selectedServices.add(service.id);
                } else {
                  _selectedServices.remove(service.id);
                }
              });
            },
          ),
      ],
    );
  }

  Widget _buildDnsSection() {
    return generateSection(
      title: '配套 DNS 覆写',
      footer: '生成结果为原生自定义配置，可在策略组、规则、外部资源、DNS 与拨号代理页面继续自由修改。',
      items: [
        ListItem.toggle(
          title: const Text('写入防泄露 DNS 配置'),
          subtitle: const Text('Fake-IP + 国内直连 DNS 策略 + 海外 DoH'),
          value: _includeAntiLeakDns,
          onChanged: (value) => setState(() => _includeAntiLeakDns = value),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final providers = _availableProviders(ref.watch(profilesProvider));
    return Scaffold(
      title: '标准分流模板',
      isLoading: _generating,
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: '生成模板',
        isLoading: _generating,
        onPressed: _generating ? null : () => unawaited(_handleGenerate()),
      ),
      body: SectionsView(
        bottom: 24,
        children: [
          _buildProvidersSection(providers),
          _buildRegionsSection(),
          _buildServicesSection(),
          _buildDnsSection(),
        ],
      ),
    );
  }
}
