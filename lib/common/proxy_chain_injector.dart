import 'package:fl_clash/common/yaml.dart';
import 'package:fl_clash/models/proxy_chain.dart';

typedef ParsedProxyChain = ({Map<String, dynamic>? proxy, String? error});

Map<String, dynamic> _normalizeMap(Map<Object?, Object?> raw) {
  final result = <String, dynamic>{};
  for (final MapEntry(:key, :value) in raw.entries) {
    if (key == null) {
      continue;
    }
    result[key.toString()] = _normalizeValue(value);
  }
  return result;
}

dynamic _normalizeValue(Object? value) {
  if (value is Map) {
    return _normalizeMap(value);
  }
  if (value is List) {
    return [for (final item in value) _normalizeValue(item)];
  }
  return value;
}

ParsedProxyChain parseProxyChainYaml(
  String yamlText, {
  required String name,
  required String protocol,
  String? dialerProxy,
}) {
  final trimmedName = name.trim();
  if (trimmedName.isEmpty) {
    return (proxy: null, error: 'Name is required');
  }
  final trimmedYaml = yamlText.trim();
  if (trimmedYaml.isEmpty) {
    return (proxy: null, error: 'YAML parameters are empty');
  }
  final Object? decoded;
  try {
    decoded = loadPlainYaml(trimmedYaml);
  } catch (error) {
    return (proxy: null, error: 'Invalid YAML: $error');
  }
  if (decoded is! Map) {
    return (proxy: null, error: 'YAML must be a key-value mapping');
  }

  final map = _normalizeMap(decoded);
  map.remove('name');
  map.remove('dialer-proxy');

  final rawType = map['type']?.toString().trim();
  final effectiveType = (rawType == null || rawType.isEmpty)
      ? protocol.trim()
      : rawType;
  if (effectiveType.isEmpty) {
    return (proxy: null, error: 'Protocol type is required');
  }

  final server = map['server']?.toString().trim() ?? '';
  if (server.isEmpty) {
    return (proxy: null, error: 'Server address is required');
  }

  final rawPort = map['port'];
  final port = rawPort is int
      ? rawPort
      : int.tryParse(rawPort?.toString().trim() ?? '');
  if (port == null || port <= 0 || port > 65535) {
    return (proxy: null, error: 'Valid port (1-65535) is required');
  }

  map['name'] = trimmedName;
  map['type'] = effectiveType;
  map['server'] = server;
  map['port'] = port;

  final trimmedDialer = dialerProxy?.trim() ?? '';
  if (trimmedDialer.isNotEmpty) {
    map['dialer-proxy'] = trimmedDialer;
  }

  return (proxy: map, error: null);
}

Map<String, dynamic> applyProxyChainsToConfig(
  Map<String, dynamic> rawConfig,
  List<ProxyChainNode> chains, {
  int? profileId,
}) {
  final activeChains = [
    for (final chain in chains)
      if (chain.enabled) chain,
  ];
  if (activeChains.isEmpty) {
    return rawConfig;
  }

  final nextConfig = Map<String, dynamic>.from(rawConfig);
  final proxies = <dynamic>[
    if (nextConfig['proxies'] is List) ...nextConfig['proxies'] as List,
  ];
  final proxyGroups = <dynamic>[
    for (final group in (nextConfig['proxy-groups'] as List? ?? const []))
      if (group is Map)
        <String, dynamic>{
          ..._normalizeMap(group),
          if (group['proxies'] is List)
            'proxies': List<dynamic>.from(group['proxies'] as List),
        }
      else
        group,
  ];

  final existingOutbounds = <String>{'DIRECT', 'REJECT'};
  for (final proxy in proxies) {
    if (proxy is Map) {
      final proxyName = proxy['name']?.toString();
      if (proxyName != null && proxyName.isNotEmpty) {
        existingOutbounds.add(proxyName);
      }
    }
  }
  for (final group in proxyGroups) {
    if (group is Map) {
      final groupName = group['name']?.toString();
      if (groupName != null && groupName.isNotEmpty) {
        existingOutbounds.add(groupName);
      }
    }
  }

  for (final chain in activeChains) {
    final relays = chain.effectiveRelaysFor(profileId);
    var effectiveDialer = '';
    var excludedGroups = const <String>{};

    if (relays.isNotEmpty) {
      final availableRelays = [
        for (final relay in relays)
          if (existingOutbounds.contains(relay)) relay,
      ];
      if (availableRelays.isEmpty) {
        continue;
      }
      if (availableRelays.length == 1) {
        effectiveDialer = availableRelays.first;
        excludedGroups = {effectiveDialer};
      } else {
        var relayGroupName = '${chain.name} Fallback';
        if (existingOutbounds.contains(relayGroupName)) {
          relayGroupName = '${chain.name} Relay Fallback';
        }
        final interval = chain.fallbackInterval >= 10
            ? chain.fallbackInterval
            : 120;
        final fallbackGroup = <String, dynamic>{
          'name': relayGroupName,
          'type': 'fallback',
          'url': 'https://www.gstatic.com/generate_204',
          'interval': interval,
          'hidden': true,
          'proxies': availableRelays,
        };
        final existingGroupIdx = proxyGroups.indexWhere(
          (item) => item is Map && item['name']?.toString() == relayGroupName,
        );
        if (existingGroupIdx >= 0) {
          proxyGroups[existingGroupIdx] = fallbackGroup;
        } else {
          proxyGroups.add(fallbackGroup);
        }
        existingOutbounds.add(relayGroupName);
        effectiveDialer = relayGroupName;
        excludedGroups = {relayGroupName, ...availableRelays};
      }
    }

    final parsed = parseProxyChainYaml(
      chain.yamlParams,
      name: chain.name,
      protocol: chain.protocol,
      dialerProxy: effectiveDialer.isEmpty ? null : effectiveDialer,
    );
    final proxyMap = parsed.proxy;
    if (proxyMap == null) {
      continue;
    }

    final nodeName = proxyMap['name'] as String;
    final existingIdx = proxies.indexWhere(
      (item) => item is Map && item['name']?.toString() == nodeName,
    );
    if (existingIdx >= 0) {
      proxies[existingIdx] = proxyMap;
    } else {
      proxies.add(proxyMap);
    }
    existingOutbounds.add(nodeName);

    _insertNodeIntoGroups(
      proxyGroups,
      nodeName: nodeName,
      excludedGroups: excludedGroups,
      position: chain.position,
      afterNodeName: chain.afterNodeName?.trim(),
    );
  }

  nextConfig['proxies'] = proxies;
  nextConfig['proxy-groups'] = proxyGroups;
  return nextConfig;
}

void _insertNodeIntoGroups(
  List<dynamic> proxyGroups, {
  required String nodeName,
  required Set<String> excludedGroups,
  required ProxyChainPosition position,
  String? afterNodeName,
}) {
  final selectGroups = <Map<String, dynamic>>[
    for (final group in proxyGroups)
      if (group is Map<String, dynamic> &&
          group['type']?.toString() == 'select' &&
          !excludedGroups.contains(group['name']?.toString()))
        group,
  ];
  if (selectGroups.isEmpty) {
    return;
  }

  switch (position) {
    case ProxyChainPosition.start:
      final primary = selectGroups.first;
      final members = _ensureMembersList(primary);
      if (!members.contains(nodeName)) {
        members.insert(0, nodeName);
      }
    case ProxyChainPosition.afterNode:
      final anchor = afterNodeName ?? '';
      if (anchor.isEmpty) {
        return;
      }
      for (final group in selectGroups) {
        final members = _ensureMembersList(group);
        if (members.contains(nodeName)) {
          continue;
        }
        final anchorIdx = members.indexOf(anchor);
        if (anchorIdx >= 0) {
          members.insert(anchorIdx + 1, nodeName);
        }
      }
    case ProxyChainPosition.end:
      for (final group in selectGroups) {
        final members = _ensureMembersList(group);
        if (!members.contains(nodeName)) {
          members.add(nodeName);
        }
      }
  }
}

List<dynamic> _ensureMembersList(Map<String, dynamic> group) {
  final raw = group['proxies'];
  if (raw is List<dynamic>) {
    return raw;
  }
  final next = raw is List ? List<dynamic>.from(raw) : <dynamic>[];
  group['proxies'] = next;
  return next;
}
