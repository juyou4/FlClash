import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProxyChainsStore {
  final Future<String> Function() _pathProvider;

  ProxyChainsStore({Future<String> Function()? pathProvider})
    : _pathProvider = pathProvider ?? (() => appPath.proxyChainsFilePath);

  Future<List<ProxyChainNode>> load() async {
    try {
      final file = File(await _pathProvider());
      if (!await file.exists()) {
        return const [];
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return const [];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      return [
        for (final item in decoded)
          if (item is Map)
            ProxyChainNode.fromJson({
              for (final MapEntry(:key, :value) in item.entries)
                if (key != null) key.toString(): value,
            }),
      ];
    } catch (error) {
      commonPrint.log(
        'load proxy chains failed: $error',
        logLevel: LogLevel.warning,
      );
      return const [];
    }
  }

  Future<void> save(List<ProxyChainNode> nodes) async {
    final file = File(await _pathProvider());
    final encoded = jsonEncode([for (final node in nodes) node.toJson()]);
    await file.writeAsStringAtomically(encoded);
  }
}

class ProxyChainsNotifier extends AsyncNotifier<List<ProxyChainNode>> {
  final ProxyChainsStore _store = ProxyChainsStore();

  @override
  Future<List<ProxyChainNode>> build() {
    return _store.load();
  }

  Future<List<ProxyChainNode>> _current() async {
    return state.asData?.value ?? await future;
  }

  Future<void> add(ProxyChainNode node) async {
    final current = await _current();
    final next = [...current, node];
    await _store.save(next);
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(next);
  }

  Future<void> updateNode(ProxyChainNode node) async {
    final current = await _current();
    final next = [
      for (final item in current) item.id == node.id ? node : item,
    ];
    await _store.save(next);
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(next);
  }

  Future<void> remove(String id) async {
    final current = await _current();
    final next = [
      for (final item in current)
        if (item.id != id) item,
    ];
    await _store.save(next);
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(next);
  }

  Future<void> toggleEnabled(String id, bool enabled) async {
    final current = await _current();
    final next = [
      for (final item in current)
        item.id == id ? item.copyWith(enabled: enabled) : item,
    ];
    await _store.save(next);
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(next);
  }

  Future<void> setProfileDialer(
    String id,
    int profileId,
    String dialer,
  ) async {
    final current = await _current();
    final next = [
      for (final item in current)
        if (item.id == id)
          item.copyWith(
            profileDialers: {...item.profileDialers, profileId: dialer},
          )
        else
          item,
    ];
    await _store.save(next);
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(next);
  }
}

final proxyChainsProvider =
    AsyncNotifierProvider<ProxyChainsNotifier, List<ProxyChainNode>>(
      ProxyChainsNotifier.new,
    );
