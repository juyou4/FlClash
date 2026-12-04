import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'chain_editor_dialog.dart';

class ProxyChainsView extends ConsumerStatefulWidget {
  const ProxyChainsView({super.key});

  @override
  ConsumerState<ProxyChainsView> createState() => _ProxyChainsViewState();
}

class _ProxyChainsViewState extends ConsumerState<ProxyChainsView> {
  Future<void> _applyChanges() async {
    await ref.read(setupActionProvider.notifier).applyProfile();
  }

  Future<void> _openEditor([ProxyChainNode? initial]) async {
    final chains = ref.read(proxyChainsProvider).asData?.value ?? const [];
    final existingNames = {for (final item in chains) item.name};
    final result = await dialogs.showCommonDialog<ProxyChainNode>(
      context: context,
      child: ProxyChainEditorDialog(
        initialNode: initial,
        existingNames: existingNames,
      ),
    );
    if (result == null || !mounted) {
      return;
    }
    final notifier = ref.read(proxyChainsProvider.notifier);
    if (initial == null) {
      await notifier.add(result);
    } else {
      await notifier.updateNode(result);
    }
    if (!mounted) {
      return;
    }
    unawaited(_applyChanges());
  }

  Future<void> _handleDelete(ProxyChainNode node) async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(text: appLocalizations.deleteTip(node.name)),
      destructive: true,
      confirmText: appLocalizations.delete,
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await ref.read(proxyChainsProvider.notifier).remove(node.id);
    if (!mounted) {
      return;
    }
    unawaited(_applyChanges());
  }

  Future<void> _handleToggle(ProxyChainNode node, bool enabled) async {
    await ref
        .read(proxyChainsProvider.notifier)
        .toggleEnabled(node.id, enabled);
    if (!mounted) {
      return;
    }
    unawaited(_applyChanges());
  }

  Set<String> _liveOutbounds(List<Group> groups) {
    final outbounds = <String>{'DIRECT', 'REJECT'};
    for (final group in groups) {
      outbounds.add(group.name);
      for (final proxy in group.all) {
        outbounds.add(proxy.name);
      }
    }
    return outbounds;
  }

  String _positionText(BuildContext context, ProxyChainNode node) {
    final appLocalizations = context.appLocalizations;
    return switch (node.position) {
      ProxyChainPosition.end => appLocalizations.positionEnd,
      ProxyChainPosition.start => appLocalizations.positionStart,
      ProxyChainPosition.afterNode =>
        '${appLocalizations.positionAfterNode}: ${node.afterNodeName ?? ''}',
    };
  }

  Widget _buildItem(
    BuildContext context,
    ProxyChainNode node,
    int index,
    int total,
    int? profileId,
    Set<String> liveOutbounds,
  ) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final relays = node.effectiveRelaysFor(profileId);
    final anyRelayFound = relays.any(liveOutbounds.contains);
    final relayMissing =
        relays.isNotEmpty && liveOutbounds.length > 2 && !anyRelayFound;
    final routeSummary = switch (relays.length) {
      0 => '${appLocalizations.localRelayPrefix} → ${node.name}',
      1 =>
        '${appLocalizations.localRelayPrefix} → ${relays.first} → ${node.name}',
      _ =>
        '${appLocalizations.localRelayPrefix} → ${relays.first} '
            '(+${relays.length - 1} ${appLocalizations.fallbackBackupTag}) '
            '→ ${node.name}',
    };

    return ItemPositionProvider(
      key: ValueKey(node.id),
      position: ItemPosition.get(index, total),
      child: DecorationListItem(
        contentPadding: EdgeInsetsDirectional.only(
          start: context.listInsets.leading,
          end: context.listInsets.trailing,
        ),
        title: ChipTitle(title: node.name, chip: node.protocol.toUpperCase()),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(
              '$routeSummary · ${_positionText(context, node)}',
              style: context.listCaptionStyle,
            ),
            if (relayMissing)
              Text(
                appLocalizations.relayMissingInProfile,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.error),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Switch(
              value: node.enabled,
              onChanged: (value) => unawaited(_handleToggle(node, value)),
            ),
            IconButton(
              tooltip: appLocalizations.edit,
              onPressed: () => unawaited(_openEditor(node)),
              icon: const GlyphIcon(AppGlyphs.edit),
            ),
            IconButton(
              tooltip: appLocalizations.delete,
              onPressed: () => unawaited(_handleDelete(node)),
              icon: GlyphIcon(AppGlyphs.delete, color: colorScheme.error),
            ),
          ],
        ),
        onPressed: () => unawaited(_openEditor(node)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final chainsState = ref.watch(proxyChainsProvider);
    final chains = chainsState.asData?.value ?? const <ProxyChainNode>[];
    final profileId = ref.watch(currentProfileIdProvider);
    final groups = ref.watch(groupsProvider);
    final liveOutbounds = _liveOutbounds(groups);

    return Scaffold(
      title: appLocalizations.proxyChains,
      actions: [
        FilledButton(
          onPressed: () => unawaited(_openEditor()),
          child: Text('+ ${appLocalizations.addLandingNode}'),
        ),
      ],
      body: NullStatusSwitcher(
        isLoading: chainsState.isLoading && !chainsState.hasValue,
        isEmpty: chains.isEmpty,
        nullStatus: NullStatus(
          illustration: NullStatusIllustration.proxyChains,
          label: appLocalizations.proxyChainsEmptyTip,
        ),
        child: PrismListView(
          padding: EdgeInsets.fromLTRB(
            16,
            context.contentTopPadding,
            16,
            24 + context.bottomInset,
          ),
          itemCount: chains.length,
          itemBuilder: (_, index) => _buildItem(
            context,
            chains[index],
            index,
            chains.length,
            profileId,
            liveOutbounds,
          ),
        ),
      ),
    );
  }
}
