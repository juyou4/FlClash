import 'package:collection/collection.dart';

enum ProxyChainPosition {
  end,
  start,
  afterNode;

  static ProxyChainPosition fromName(String? value) {
    return ProxyChainPosition.values.firstWhere(
      (item) => item.name == value,
      orElse: () => ProxyChainPosition.end,
    );
  }
}

enum ProxyChainProtocol {
  shadowsocks('ss', 'shadowsocks'),
  vmess('vmess', 'vmess'),
  vless('vless', 'vless'),
  trojan('trojan', 'trojan'),
  hysteria2('hysteria2', 'hysteria2'),
  tuic('tuic', 'tuic'),
  wireguard('wireguard', 'wireguard'),
  snell('snell', 'snell'),
  anytls('anytls', 'anytls'),
  socks5('socks5', 'socks5'),
  http('http', 'http'),
  ssh('ssh', 'ssh');

  final String clashType;
  final String displayName;

  const ProxyChainProtocol(this.clashType, this.displayName);

  static ProxyChainProtocol fromClashType(String? value) {
    final normalized = value?.trim().toLowerCase();
    return ProxyChainProtocol.values.firstWhere(
      (item) => item.clashType == normalized || item.displayName == normalized,
      orElse: () => ProxyChainProtocol.http,
    );
  }

  String get defaultYamlTemplate => switch (this) {
    ProxyChainProtocol.shadowsocks =>
      '''
type: ss
server:
port: 8388
cipher: aes-256-gcm
password:
udp: true''',
    ProxyChainProtocol.vmess =>
      '''
type: vmess
server:
port: 443
uuid:
alterId: 0
cipher: auto
udp: true''',
    ProxyChainProtocol.vless =>
      '''
type: vless
server:
port: 443
uuid:
udp: true
tls: true''',
    ProxyChainProtocol.trojan =>
      '''
type: trojan
server:
port: 443
password:
udp: true''',
    ProxyChainProtocol.hysteria2 =>
      '''
type: hysteria2
server:
port: 443
password:''',
    ProxyChainProtocol.tuic =>
      '''
type: tuic
server:
port: 443
uuid:
password:''',
    ProxyChainProtocol.wireguard =>
      '''
type: wireguard
server:
port: 51820
ip: 10.0.0.2
private-key:
public-key:
udp: true''',
    ProxyChainProtocol.snell =>
      '''
type: snell
server:
port: 443
psk:
version: 4''',
    ProxyChainProtocol.anytls =>
      '''
type: anytls
server:
port: 443
password:
udp: true''',
    ProxyChainProtocol.socks5 =>
      '''
type: socks5
server:
port: 1080
username:
password:
udp: true''',
    ProxyChainProtocol.http =>
      '''
type: http
server:
port: 8080
username:
password:
udp: false''',
    ProxyChainProtocol.ssh =>
      '''
type: ssh
server:
port: 22
username:
password:''',
  };
}

const _profileDialersEquality = MapEquality<int, String>();

class ProxyChainNode {
  final String id;
  final String name;
  final String protocol;
  final String dialerProxy;
  final Map<int, String> profileDialers;
  final ProxyChainPosition position;
  final String? afterNodeName;
  final String yamlParams;
  final bool enabled;

  const ProxyChainNode({
    required this.id,
    required this.name,
    required this.protocol,
    this.dialerProxy = '',
    this.profileDialers = const {},
    this.position = ProxyChainPosition.end,
    this.afterNodeName,
    required this.yamlParams,
    this.enabled = true,
  });

  String effectiveDialerFor(int? profileId) {
    if (profileId != null) {
      final override = profileDialers[profileId]?.trim();
      if (override != null && override.isNotEmpty) {
        return override;
      }
    }
    return dialerProxy.trim();
  }

  ProxyChainNode copyWith({
    String? id,
    String? name,
    String? protocol,
    String? dialerProxy,
    Map<int, String>? profileDialers,
    ProxyChainPosition? position,
    String? afterNodeName,
    bool clearAfterNodeName = false,
    String? yamlParams,
    bool? enabled,
  }) {
    return ProxyChainNode(
      id: id ?? this.id,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      dialerProxy: dialerProxy ?? this.dialerProxy,
      profileDialers: profileDialers ?? this.profileDialers,
      position: position ?? this.position,
      afterNodeName: clearAfterNodeName
          ? null
          : (afterNodeName ?? this.afterNodeName),
      yamlParams: yamlParams ?? this.yamlParams,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'name': name,
      'protocol': protocol,
      'dialerProxy': dialerProxy,
      'profileDialers': {
        for (final entry in profileDialers.entries)
          entry.key.toString(): entry.value,
      },
      'position': position.name,
      if (afterNodeName != null) 'afterNodeName': afterNodeName,
      'yamlParams': yamlParams,
      'enabled': enabled,
    };
  }

  factory ProxyChainNode.fromJson(Map<String, Object?> json) {
    final rawProfileDialers = json['profileDialers'];
    final parsedProfileDialers = <int, String>{};
    if (rawProfileDialers is Map) {
      for (final MapEntry(:key, :value) in rawProfileDialers.entries) {
        final parsedKey = int.tryParse(key.toString());
        if (parsedKey != null && value != null) {
          parsedProfileDialers[parsedKey] = value.toString();
        }
      }
    }
    return ProxyChainNode(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      protocol: json['protocol']?.toString() ?? 'http',
      dialerProxy: json['dialerProxy']?.toString() ?? '',
      profileDialers: parsedProfileDialers,
      position: ProxyChainPosition.fromName(json['position']?.toString()),
      afterNodeName: json['afterNodeName']?.toString(),
      yamlParams: json['yamlParams']?.toString() ?? '',
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ProxyChainNode &&
        other.id == id &&
        other.name == name &&
        other.protocol == protocol &&
        other.dialerProxy == dialerProxy &&
        _profileDialersEquality.equals(other.profileDialers, profileDialers) &&
        other.position == position &&
        other.afterNodeName == afterNodeName &&
        other.yamlParams == yamlParams &&
        other.enabled == enabled;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    protocol,
    dialerProxy,
    _profileDialersEquality.hash(profileDialers),
    position,
    afterNodeName,
    yamlParams,
    enabled,
  );
}
