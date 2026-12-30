import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/aggregate_profile.dart';
import 'package:fl_clash/models/custom_profile_issues.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/models/models.dart';

enum SingleNodeRole { regular, landing }

const _tcpOnlyProxyTypes = {'http', 'ssh', 'anytls'};

const _udpRequiredLandingTypes = {
  'wireguard',
  'hysteria',
  'hysteria2',
  'tuic',
  'masque',
};

const _udpOptInProxyTypes = {
  'ss',
  'ssr',
  'vmess',
  'vless',
  'trojan',
  'socks5',
  'snell',
};

bool looksLikeYamlProxy(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return false;
  }
  final lines = trimmed.split('\n').map((line) => line.trim()).where((line) {
    return line.isNotEmpty && !line.startsWith('#');
  }).toList();
  if (lines.isEmpty) {
    return false;
  }
  if (lines.every((line) => line.isShareLink)) {
    return false;
  }
  return trimmed.contains('proxies:') ||
      RegExp(r'(^|\n)\s*-?\s*type\s*:', multiLine: true).hasMatch(trimmed);
}

List<String> extractShareLinkLines(String raw) {
  final links = <String>[];
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) {
      continue;
    }
    if (trimmed.isShareLink) {
      links.add(trimmed);
    }
  }
  return links;
}

Map<String, dynamic>? _normalizeProxyMap(Object? entry) {
  if (entry is! Map) {
    return null;
  }
  final map = <String, dynamic>{
    for (final item in entry.entries) item.key.toString(): item.value,
  };
  final type = map['type']?.toString().trim() ?? '';
  if (type.isEmpty) {
    return null;
  }
  map.remove('dialer-proxy');
  return map;
}

List<Map<String, dynamic>> extractYamlProxyDefinitions(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return const [];
  }
  final Object? decoded;
  try {
    decoded = loadPlainYaml(trimmed);
  } catch (_) {
    return const [];
  }
  if (decoded is Map) {
    final proxies = decoded['proxies'];
    if (proxies is List) {
      return [for (final item in proxies) ?_normalizeProxyMap(item)];
    }
    final single = _normalizeProxyMap(decoded);
    return single == null ? const [] : [single];
  }
  if (decoded is List) {
    return [for (final item in decoded) ?_normalizeProxyMap(item)];
  }
  return const [];
}

String? dialerUdpWarningOf({
  required String dialerTarget,
  required Map<String, dynamic> landingDefinition,
  required Iterable<ProxyGroup> groups,
  required Iterable<CustomProxy> proxies,
}) {
  final target = dialerTarget.trim();
  if (target.isEmpty) {
    return null;
  }
  for (final group in groups) {
    if (group.name == target) {
      if (group.disableUDP == true) {
        return '前置策略组「$target」已禁用 UDP，可能导致依赖 UDP 的落地协议或流量无法转发。';
      }
      return null;
    }
  }
  CustomProxy? matched;
  for (final proxy in proxies) {
    if (proxy.name == target) {
      matched = proxy;
      break;
    }
  }
  if (matched == null) {
    return null;
  }
  final dialerType = matched.type.toLowerCase();
  final udpFlag = matched.definition['udp'];
  if (_tcpOnlyProxyTypes.contains(dialerType) || udpFlag == false) {
    return '前置节点「$target」不支持或已关闭 UDP，落地链式中的 UDP 流量（如 QUIC/WireGuard/Hysteria2）可能无法连通。';
  }
  final landingType = landingDefinition['type']?.toString().toLowerCase() ?? '';
  if (_udpRequiredLandingTypes.contains(landingType) &&
      _udpOptInProxyTypes.contains(dialerType) &&
      udpFlag != true) {
    return '当前落地协议为 $landingType，但前置节点「$target」未显式开启 udp: true，建议确认前置支持 UDP 转发。';
  }
  return null;
}

String? aggregateDialerUdpWarningOf({
  required String dialerTarget,
  required Map<String, dynamic> landingDefinition,
  required Iterable<AggregateDialerCandidate> candidates,
}) {
  final target = dialerTarget.trim();
  if (target.isEmpty) {
    return null;
  }
  AggregateDialerCandidate? matched;
  for (final candidate in candidates) {
    if (candidate.name == target) {
      matched = candidate;
      break;
    }
  }
  if (matched == null) {
    return null;
  }
  final dialerType = matched.type.toLowerCase();
  if (_tcpOnlyProxyTypes.contains(dialerType) || matched.udp == false) {
    return '前置节点「$target」不支持或已关闭 UDP，落地链式中的 UDP 流量（如 QUIC/WireGuard/Hysteria2）可能无法连通。';
  }
  final landingType = landingDefinition['type']?.toString().toLowerCase() ?? '';
  if (_udpRequiredLandingTypes.contains(landingType) &&
      _udpOptInProxyTypes.contains(dialerType) &&
      matched.udp != true) {
    return '当前落地协议为 $landingType，但前置节点「$target」未显式开启 udp: true，建议确认前置支持 UDP 转发。';
  }
  return null;
}

List<ProxyGroup> previewGroupsWithNode(
  List<ProxyGroup> groups, {
  required Set<int> selectedGroupIds,
  required String nodeName,
}) {
  if (selectedGroupIds.isEmpty || nodeName.isEmpty) {
    return groups;
  }
  return [
    for (final group in groups)
      if (selectedGroupIds.contains(group.id))
        group.copyWith(
          proxies: [
            ...?group.proxies,
            if (!(group.proxies?.contains(nodeName) ?? false)) nodeName,
          ],
        )
      else
        group,
  ];
}

Set<String> Function(String target) landingDialerLoopsOf(
  List<ProxyGroup> groups, {
  required Set<int> selectedGroupIds,
  required String nodeName,
  required Map<String, String> existingDialers,
}) {
  final previewGroups = previewGroupsWithNode(
    groups,
    selectedGroupIds: selectedGroupIds,
    nodeName: nodeName,
  );
  return dialerLoopsOf(
    previewGroups,
    proxy: nodeName,
    dialers: existingDialers,
  );
}

class SingleNodeSavePlan {
  final CustomProxy? proxy;
  final List<ProxyGroup> updatedGroups;
  final String? dialerTarget;
  final String? udpWarning;
  final String? error;

  const SingleNodeSavePlan({
    required this.proxy,
    required this.updatedGroups,
    this.dialerTarget,
    this.udpWarning,
    this.error,
  });

  bool get isValid => error == null && proxy != null;
}

SingleNodeSavePlan buildSingleNodeSavePlan({
  required Map<String, dynamic> definition,
  required String preferredName,
  required SingleNodeRole role,
  required Iterable<CustomProxy> existingProxies,
  required Set<String> existingGroupNames,
  required List<ProxyGroup> profileGroups,
  required Map<String, String> existingDialers,
  required Set<int> selectedGroupIds,
  String? dialerTarget,
  int? proxyId,
}) {
  final type = definition['type']?.toString().trim() ?? '';
  if (type.isEmpty) {
    return const SingleNodeSavePlan(
      proxy: null,
      updatedGroups: [],
      error: '请先解析或填写包含有效协议类型（type）的节点配置。',
    );
  }
  final taken = {
    ...reservedCustomProxyNames,
    ...existingGroupNames,
    for (final proxy in existingProxies) proxy.name,
  };
  final rawName = preferredName.trim().isNotEmpty
      ? preferredName.trim()
      : linkProxyName(definition);
  final resolvedName = freeProxyName(
    rawName.isEmpty ? type : rawName,
    taken,
  );
  final cleaned = <String, dynamic>{...definition, 'name': resolvedName}
    ..remove('dialer-proxy');
  final updatedGroups = previewGroupsWithNode(
    profileGroups,
    selectedGroupIds: selectedGroupIds,
    nodeName: resolvedName,
  );
  final effectiveDialer = role == SingleNodeRole.landing
      ? dialerTarget?.trim()
      : null;
  if (effectiveDialer != null && effectiveDialer.isNotEmpty) {
    final loop = dialerLoopsOf(
      updatedGroups,
      proxy: resolvedName,
      dialers: existingDialers,
    )(effectiveDialer);
    if (loop.isNotEmpty) {
      return SingleNodeSavePlan(
        proxy: null,
        updatedGroups: updatedGroups,
        error: '前置代理「$effectiveDialer」与已选策略组存在环路，请更换前置或取消对应策略组。',
      );
    }
  }
  final udpWarning =
      effectiveDialer != null && effectiveDialer.isNotEmpty
      ? dialerUdpWarningOf(
          dialerTarget: effectiveDialer,
          landingDefinition: cleaned,
          groups: updatedGroups,
          proxies: existingProxies,
        )
      : null;
  return SingleNodeSavePlan(
    proxy: CustomProxy.fromDefinition(cleaned, id: proxyId),
    updatedGroups: updatedGroups,
    dialerTarget: effectiveDialer?.isNotEmpty == true ? effectiveDialer : null,
    udpWarning: udpWarning,
  );
}
