import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;

void main() {
  group('parseProxyChainYaml', () {
    test('parses HTTP proxy and strips user name and dialer-proxy', () {
      final res = parseProxyChainYaml(
        '''
name: ignored-name
dialer-proxy: ignored-relay
type: http
server: 168.158.184.172
port: 6183
username: user1
password: secret
udp: false
''',
        name: 'Webshare-US-ISP',
        protocol: 'http',
        dialerProxy: 'MESL',
      );
      expect(res.error, isNull);
      expect(res.proxy, {
        'type': 'http',
        'server': '168.158.184.172',
        'port': 6183,
        'username': 'user1',
        'password': 'secret',
        'udp': false,
        'name': 'Webshare-US-ISP',
        'dialer-proxy': 'MESL',
      });
    });

    test('parses string port and omits dialer-proxy when empty', () {
      final res = parseProxyChainYaml(
        '''
server: example.com
port: "1080"
''',
        name: 'Socks-Node',
        protocol: 'socks5',
      );
      expect(res.error, isNull);
      expect(res.proxy?['type'], 'socks5');
      expect(res.proxy?['port'], 1080);
      expect(res.proxy?.containsKey('dialer-proxy'), isFalse);
    });

    test('rejects invalid YAML or missing server/port', () {
      expect(
        parseProxyChainYaml(
          'server: ""\nport: 443',
          name: 'Bad',
          protocol: 'http',
        ).error,
        isNotNull,
      );
      expect(
        parseProxyChainYaml(
          'server: 1.2.3.4\nport: 70000',
          name: 'Bad',
          protocol: 'http',
        ).error,
        isNotNull,
      );
      expect(
        parseProxyChainYaml(
          '- just a list',
          name: 'Bad',
          protocol: 'http',
        ).error,
        isNotNull,
      );
    });
  });

  group('applyProxyChainsToConfig', () {
    Map<String, dynamic> baseConfig() => {
      'proxies': [
        {'name': 'HK-01', 'type': 'ss', 'server': 'hk.example', 'port': 443},
        {'name': 'US-01', 'type': 'ss', 'server': 'us.example', 'port': 443},
      ],
      'proxy-groups': [
        {
          'name': 'MESL',
          'type': 'select',
          'proxies': ['HK-01', 'US-01'],
        },
        {
          'name': 'AI',
          'type': 'select',
          'proxies': ['MESL', 'HK-01', 'US-01'],
        },
        {
          'name': 'Auto',
          'type': 'url-test',
          'proxies': ['HK-01', 'US-01'],
        },
      ],
    };

    const httpYaml = '''
type: http
server: 168.158.184.172
port: 6183
username: u
password: p
udp: false''';

    test('injects at end, skips dialer group to prevent loop', () {
      final chains = [
        const ProxyChainNode(
          id: '1',
          name: 'Webshare-US-ISP',
          protocol: 'http',
          dialerProxy: 'MESL',
          position: ProxyChainPosition.end,
          yamlParams: httpYaml,
        ),
      ];
      final out = applyProxyChainsToConfig(baseConfig(), chains);
      final proxies = out['proxies'] as List;
      expect(proxies.length, 3);
      expect((proxies.last as Map)['dialer-proxy'], 'MESL');

      final groups = out['proxy-groups'] as List;
      final meslMembers = (groups[0] as Map)['proxies'] as List;
      final aiMembers = (groups[1] as Map)['proxies'] as List;
      final autoMembers = (groups[2] as Map)['proxies'] as List;
      expect(meslMembers, isNot(contains('Webshare-US-ISP')));
      expect(aiMembers.last, 'Webshare-US-ISP');
      expect(autoMembers, isNot(contains('Webshare-US-ISP')));
    });

    test('inserts at start of primary select group only', () {
      final chains = [
        const ProxyChainNode(
          id: '1',
          name: 'Webshare-US-ISP',
          protocol: 'http',
          dialerProxy: 'HK-01',
          position: ProxyChainPosition.start,
          yamlParams: httpYaml,
        ),
      ];
      final out = applyProxyChainsToConfig(baseConfig(), chains);
      final groups = out['proxy-groups'] as List;
      final meslMembers = (groups[0] as Map)['proxies'] as List;
      final aiMembers = (groups[1] as Map)['proxies'] as List;
      expect(meslMembers.first, 'Webshare-US-ISP');
      expect(aiMembers, isNot(contains('Webshare-US-ISP')));
    });

    test('inserts after anchor node across matching select groups', () {
      final chains = [
        const ProxyChainNode(
          id: '1',
          name: 'Webshare-US-ISP',
          protocol: 'http',
          dialerProxy: 'HK-01',
          position: ProxyChainPosition.afterNode,
          afterNodeName: 'HK-01',
          yamlParams: httpYaml,
        ),
      ];
      final out = applyProxyChainsToConfig(baseConfig(), chains);
      final groups = out['proxy-groups'] as List;
      expect((groups[0] as Map)['proxies'], [
        'HK-01',
        'Webshare-US-ISP',
        'US-01',
      ]);
      expect((groups[1] as Map)['proxies'], [
        'MESL',
        'HK-01',
        'Webshare-US-ISP',
        'US-01',
      ]);
    });

    test('skips missing relay safely and respects profileDialers override', () {
      final chains = [
        const ProxyChainNode(
          id: '1',
          name: 'Webshare-US-ISP',
          protocol: 'http',
          dialerProxy: 'NonExistentNode',
          profileDialers: {42: 'US-01'},
          yamlParams: httpYaml,
        ),
      ];
      final skipped = applyProxyChainsToConfig(
        baseConfig(),
        chains,
        profileId: 1,
      );
      expect((skipped['proxies'] as List).length, 2);

      final applied = applyProxyChainsToConfig(
        baseConfig(),
        chains,
        profileId: 42,
      );
      final proxies = applied['proxies'] as List;
      expect(proxies.length, 3);
      expect((proxies.last as Map)['dialer-proxy'], 'US-01');
    });

    test('ignores disabled chains', () {
      final chains = [
        const ProxyChainNode(
          id: '1',
          name: 'Webshare-US-ISP',
          protocol: 'http',
          dialerProxy: 'HK-01',
          yamlParams: httpYaml,
          enabled: false,
        ),
      ];
      final out = applyProxyChainsToConfig(baseConfig(), chains);
      expect((out['proxies'] as List).length, 2);
    });

    test('creates hidden fallback relay group for multiple relays', () {
      final chains = [
        const ProxyChainNode(
          id: '1',
          name: 'Webshare-US-ISP',
          protocol: 'http',
          dialerProxy: 'HK-01',
          fallbackRelays: ['US-01', 'MESL'],
          fallbackInterval: 60,
          yamlParams: httpYaml,
        ),
      ];
      final out = applyProxyChainsToConfig(baseConfig(), chains);
      final proxies = out['proxies'] as List;
      expect(proxies.length, 3);
      expect((proxies.last as Map)['dialer-proxy'], 'Webshare-US-ISP Fallback');

      final groups = out['proxy-groups'] as List;
      final fallbackGroup = groups.cast<Map>().firstWhere(
        (g) => g['name'] == 'Webshare-US-ISP Fallback',
      );
      expect(fallbackGroup['type'], 'fallback');
      expect(fallbackGroup['interval'], 60);
      expect(fallbackGroup['hidden'], isTrue);
      expect(fallbackGroup['proxies'], ['HK-01', 'US-01', 'MESL']);

      // Indirect loop prevention: not inserted into MESL (referenced in fallbackRelays),
      // but inserted into AI select group.
      final meslGroup = groups.cast<Map>().firstWhere(
        (g) => g['name'] == 'MESL',
      );
      final aiGroup = groups.cast<Map>().firstWhere((g) => g['name'] == 'AI');
      expect(meslGroup['proxies'], isNot(contains('Webshare-US-ISP')));
      expect(aiGroup['proxies'], contains('Webshare-US-ISP'));
    });

    test('falls back cleanly when some configured relays are missing', () {
      final chains = [
        const ProxyChainNode(
          id: '1',
          name: 'Webshare-US-ISP',
          protocol: 'http',
          dialerProxy: 'Missing-1',
          fallbackRelays: ['US-01', 'Missing-2'],
          yamlParams: httpYaml,
        ),
      ];
      final out = applyProxyChainsToConfig(baseConfig(), chains);
      final proxies = out['proxies'] as List;
      expect((proxies.last as Map)['dialer-proxy'], 'US-01');
      final groups = out['proxy-groups'] as List;
      expect(
        groups.cast<Map>().any((g) => g['name'] == 'Webshare-US-ISP Fallback'),
        isFalse,
      );
    });
  });

  group('ProxyChainsStore', () {
    test('saves and loads nodes round-trip with fallback fields', () async {
      final dir = await Directory.systemTemp.createTemp('proxy_chains_test_');
      addTearDown(() => dir.delete(recursive: true));
      final store = ProxyChainsStore(
        pathProvider: () async => join(dir.path, 'proxy_chains.json'),
      );
      expect(await store.load(), isEmpty);

      const node = ProxyChainNode(
        id: '100',
        name: 'Webshare-US-ISP',
        protocol: 'http',
        dialerProxy: 'MESL',
        profileDialers: {7: 'US-01'},
        fallbackRelays: ['HK-01', 'US-01'],
        fallbackInterval: 300,
        position: ProxyChainPosition.afterNode,
        afterNodeName: 'HK-01',
        yamlParams: 'type: http\nserver: 1.2.3.4\nport: 6183',
        enabled: true,
      );
      await store.save([node]);
      final loaded = await store.load();
      expect(loaded, [node]);

      final legacy = ProxyChainNode.fromJson({
        'id': '101',
        'name': 'Legacy',
        'protocol': 'http',
        'dialerProxy': 'HK-01',
        'yamlParams': 'type: http\nserver: 1.2.3.4\nport: 6183',
      });
      expect(legacy.fallbackRelays, isEmpty);
      expect(legacy.fallbackInterval, 120);
    });
  });
}
