import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProxyChainEditorDialog extends ConsumerStatefulWidget {
  final ProxyChainNode? initialNode;
  final Set<String> existingNames;

  const ProxyChainEditorDialog({
    super.key,
    this.initialNode,
    this.existingNames = const {},
  });

  @override
  ConsumerState<ProxyChainEditorDialog> createState() =>
      _ProxyChainEditorDialogState();
}

class _ProxyChainEditorDialogState
    extends ConsumerState<ProxyChainEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _yamlController;
  late ProxyChainProtocol _protocol;
  late String _dialerProxy;
  late List<String> _fallbackRelays;
  late int _fallbackInterval;
  late ProxyChainPosition _position;
  late String _afterNodeName;
  late bool _yamlTouched;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialNode;
    _protocol = initial != null
        ? ProxyChainProtocol.fromClashType(initial.protocol)
        : ProxyChainProtocol.http;
    _nameController = TextEditingController(text: initial?.name ?? '');
    _yamlController = TextEditingController(
      text: initial?.yamlParams ?? _protocol.defaultYamlTemplate,
    );
    _dialerProxy = initial?.dialerProxy ?? '';
    _fallbackRelays = [...?initial?.fallbackRelays];
    _fallbackInterval = initial?.fallbackInterval ?? 120;
    _position = initial?.position ?? ProxyChainPosition.end;
    _afterNodeName = initial?.afterNodeName ?? '';
    _yamlTouched = initial != null;

    if (initial == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        final defaultRelay = _suggestDefaultRelay();
        if (defaultRelay.isNotEmpty && _dialerProxy.isEmpty) {
          setState(() {
            _dialerProxy = defaultRelay;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _yamlController.dispose();
    super.dispose();
  }

  String _suggestDefaultRelay() {
    final groups = ref.read(groupsProvider);
    for (final group in groups) {
      if (group.type.value == 'select' && group.name != 'GLOBAL') {
        if (group.now != null && group.now!.isNotEmpty) {
          return group.now!;
        }
        return group.name;
      }
    }
    return '';
  }

  ({Map<String, String> nodes, Map<String, String> groups}) _availableRelays() {
    final groups = ref.read(groupsProvider);
    final groupNames = {for (final g in groups) g.name};
    final selfName = _nameController.text.trim();
    final existingChains =
        ref.read(proxyChainsProvider).asData?.value ?? const [];
    final chainNames = {for (final item in existingChains) item.name};

    final groupTypes = <String, String>{};
    final nodeTypes = <String, String>{};

    for (final group in groups) {
      if (group.name == 'GLOBAL' || group.name == selfName) {
        continue;
      }
      groupTypes[group.name] = group.type.value;
      for (final proxy in group.all) {
        final name = proxy.name;
        if (name == 'DIRECT' ||
            name == 'REJECT' ||
            name == selfName ||
            chainNames.contains(name) ||
            groupNames.contains(name)) {
          continue;
        }
        nodeTypes.putIfAbsent(name, () => proxy.type);
      }
    }
    return (nodes: nodeTypes, groups: groupTypes);
  }

  void _handleProtocolChanged(ProxyChainProtocol next) {
    setState(() {
      _protocol = next;
      if (!_yamlTouched) {
        _yamlController.text = next.defaultYamlTemplate;
      } else {
        final lines = _yamlController.text.split('\n');
        final typeIndex = lines.indexWhere(
          (line) => line.trimLeft().startsWith('type:'),
        );
        if (typeIndex >= 0) {
          lines[typeIndex] = 'type: ${next.clashType}';
          _yamlController.text = lines.join('\n');
        }
      }
      _errorText = null;
    });
  }

  Future<void> _pickRelay() async {
    final appLocalizations = context.appLocalizations;
    final (:nodes, :groups) = _availableRelays();
    final current = _dialerProxy;
    final picked = await showNestedSheet<String>(
      context,
      builder: (context) => SelectionSheet<String>(
        title: appLocalizations.relayNode,
        sections: [
          const SelectionSection(items: ['']),
          if (nodes.isNotEmpty)
            SelectionSection(
              label: appLocalizations.proxies,
              items: nodes.keys.toList(),
              subtitleBuilder: (_, name) => nodes[name],
            ),
          if (groups.isNotEmpty)
            SelectionSection(
              label: appLocalizations.proxyGroup,
              items: groups.keys.toList(),
              subtitleBuilder: (_, name) => groups[name],
            ),
        ],
        labelBuilder: (item) =>
            item.isEmpty ? appLocalizations.relayNodeNone : item,
        selectedOf: (_) => current,
        onSelected: (item) => Navigator.of(context).pop(item),
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _dialerProxy = picked;
      if (picked.isEmpty) {
        _fallbackRelays = [];
      } else {
        _fallbackRelays.remove(picked);
      }
    });
  }

  Future<void> _pickFallbackRelay() async {
    final appLocalizations = context.appLocalizations;
    final (:nodes, :groups) = _availableRelays();
    final excluded = {_dialerProxy, ..._fallbackRelays};
    final filteredNodes = <String, String>{
      for (final entry in nodes.entries)
        if (!excluded.contains(entry.key)) entry.key: entry.value,
    };
    final filteredGroups = <String, String>{
      for (final entry in groups.entries)
        if (!excluded.contains(entry.key)) entry.key: entry.value,
    };
    final picked = await showNestedSheet<String>(
      context,
      builder: (context) => SelectionSheet<String>(
        title: appLocalizations.addFallbackRelay,
        sections: [
          if (filteredNodes.isNotEmpty)
            SelectionSection(
              label: appLocalizations.proxies,
              items: filteredNodes.keys.toList(),
              subtitleBuilder: (_, name) => filteredNodes[name],
            ),
          if (filteredGroups.isNotEmpty)
            SelectionSection(
              label: appLocalizations.proxyGroup,
              items: filteredGroups.keys.toList(),
              subtitleBuilder: (_, name) => filteredGroups[name],
            ),
        ],
        labelBuilder: (item) => item,
        selectedOf: (_) => null,
        onSelected: (item) => Navigator.of(context).pop(item),
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    setState(() {
      if (!_fallbackRelays.contains(picked)) {
        _fallbackRelays.add(picked);
      }
    });
  }

  void _moveFallbackRelay(int index, int delta) {
    final nextIndex = index + delta;
    if (nextIndex < 0 || nextIndex >= _fallbackRelays.length) {
      return;
    }
    setState(() {
      final item = _fallbackRelays.removeAt(index);
      _fallbackRelays.insert(nextIndex, item);
    });
  }

  Future<void> _pickAnchorNode() async {
    final appLocalizations = context.appLocalizations;
    final (:nodes, :groups) = _availableRelays();
    final items = [...nodes.keys, ...groups.keys];
    final current = _afterNodeName;
    final picked = await showNestedSheet<String>(
      context,
      builder: (context) => SelectionSheet<String>(
        title: appLocalizations.anchorNode,
        sections: [
          SelectionSection(
            items: items,
            subtitleBuilder: (_, name) => nodes[name] ?? groups[name],
          ),
        ],
        labelBuilder: (item) => item,
        selectedOf: (_) => current,
        onSelected: (item) => Navigator.of(context).pop(item),
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _afterNodeName = picked;
    });
  }

  String _positionLabel(ProxyChainPosition position) {
    final appLocalizations = context.appLocalizations;
    return switch (position) {
      ProxyChainPosition.end => appLocalizations.positionEnd,
      ProxyChainPosition.start => appLocalizations.positionStart,
      ProxyChainPosition.afterNode => appLocalizations.positionAfterNode,
    };
  }

  void _submit() {
    final appLocalizations = context.appLocalizations;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _errorText = appLocalizations.emptyTip(
          appLocalizations.landingNodeName,
        );
      });
      return;
    }
    if (widget.existingNames.contains(name) &&
        name != widget.initialNode?.name) {
      setState(() {
        _errorText = appLocalizations.existsTip(
          appLocalizations.landingNodeName,
        );
      });
      return;
    }
    if (_position == ProxyChainPosition.afterNode &&
        _afterNodeName.trim().isEmpty) {
      setState(() {
        _errorText = appLocalizations.emptyTip(appLocalizations.anchorNode);
      });
      return;
    }
    final parsed = parseProxyChainYaml(
      _yamlController.text,
      name: name,
      protocol: _protocol.clashType,
      dialerProxy: _dialerProxy,
    );
    if (parsed.error != null) {
      setState(() {
        _errorText = parsed.error;
      });
      return;
    }

    final initial = widget.initialNode;
    final trimmedDialer = _dialerProxy.trim();
    final result = ProxyChainNode(
      id: initial?.id ?? snowflake.id.toString(),
      name: name,
      protocol: _protocol.clashType,
      dialerProxy: trimmedDialer,
      profileDialers: initial?.profileDialers ?? const {},
      fallbackRelays: trimmedDialer.isEmpty
          ? const []
          : List<String>.from(_fallbackRelays),
      fallbackInterval: _fallbackInterval,
      position: _position,
      afterNodeName: _position == ProxyChainPosition.afterNode
          ? _afterNodeName.trim()
          : null,
      yamlParams: _yamlController.text.trim(),
      enabled: initial?.enabled ?? true,
    );
    Navigator.of(context).pop(result);
  }

  Widget _buildPickerButton({
    required String label,
    required VoidCallback onPressed,
  }) {
    final colorScheme = context.colorScheme;
    return PressSurface(
      fill:
          InputDecorationTheme.of(context).fillColor ??
          context.raisedSurfaceLevel.colorOf(colorScheme),
      shape: AppShape.all(AppCorner.md),
      onPressed: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.body.of(context),
              ),
            ),
            GlyphIcon(
              AppGlyphs.chevronDown,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFieldLabel(String label) {
    return Text(
      label,
      style: AppTextStyle.footnote
          .of(context, emphasized: true)
          .copyWith(color: context.colorScheme.onSurfaceVariant),
    );
  }

  Widget _buildFallbackSection(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final fill =
        InputDecorationTheme.of(context).fillColor ??
        context.raisedSurfaceLevel.colorOf(colorScheme);
    const intervals = [60, 120, 300, 600];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildFieldLabel(appLocalizations.fallbackRelays),
            if (_fallbackRelays.isNotEmpty)
              PopupAnchor(
                targetBuilder: (open) {
                  final intervalLabel =
                      '${appLocalizations.fallbackInterval}: '
                      '${_fallbackInterval}s';
                  return TextButton(
                    onPressed: open,
                    child: Text(intervalLabel),
                  );
                },
                popupBuilder: (_) => PopupMenu(
                  items: [
                    for (final sec in intervals)
                      PopupMenuItem(
                        label: '${sec}s',
                        checked: sec == _fallbackInterval,
                        onPressed: () {
                          setState(() {
                            _fallbackInterval = sec;
                          });
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
        for (final (index, relay) in _fallbackRelays.indexed)
          DecoratedBox(
            decoration: ShapeDecoration(
              color: fill,
              shape: AppShape.all(AppCorner.md),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '#${index + 1} $relay',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.footnote.of(context),
                    ),
                  ),
                  if (index > 0)
                    IconButton(
                      onPressed: () => _moveFallbackRelay(index, -1),
                      icon: const GlyphIcon(AppGlyphs.arrowUp, size: 16),
                    ),
                  if (index < _fallbackRelays.length - 1)
                    IconButton(
                      onPressed: () => _moveFallbackRelay(index, 1),
                      icon: const GlyphIcon(AppGlyphs.arrowDown, size: 16),
                    ),
                  IconButton(
                    tooltip: appLocalizations.delete,
                    onPressed: () {
                      setState(() {
                        _fallbackRelays.removeAt(index);
                      });
                    },
                    icon: GlyphIcon(
                      AppGlyphs.delete,
                      size: 16,
                      color: colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ),
        _buildPickerButton(
          label: '+ ${appLocalizations.addFallbackRelay}',
          onPressed: () => unawaited(_pickFallbackRelay()),
        ),
        Text(
          appLocalizations.fallbackRelaysHint,
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final isEditing = widget.initialNode != null;
    final relayText = _dialerProxy.isEmpty
        ? appLocalizations.relayNodeNone
        : _dialerProxy;

    return AlertDialog(
      title: isEditing
          ? appLocalizations.editLandingNode
          : appLocalizations.addLandingNode,
      hasFields: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(appLocalizations.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(appLocalizations.save)),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [
                        _buildFieldLabel(appLocalizations.landingNodeName),
                        TextField(
                          controller: _nameController,
                          autofocus: !isEditing,
                          autocorrect: false,
                          decoration: InputDecoration(
                            hintText: appLocalizations.landingNodeNameHint,
                          ),
                          onChanged: (_) {
                            if (_errorText != null) {
                              setState(() {
                                _errorText = null;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [
                        _buildFieldLabel(appLocalizations.protocol),
                        PopupAnchor(
                          targetBuilder: (open) => _buildPickerButton(
                            label: _protocol.displayName,
                            onPressed: open,
                          ),
                          popupBuilder: (_) => PopupMenu(
                            items: [
                              for (final proto in ProxyChainProtocol.values)
                                PopupMenuItem(
                                  label: proto.displayName,
                                  checked: proto == _protocol,
                                  onPressed: () =>
                                      _handleProtocolChanged(proto),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  _buildFieldLabel(appLocalizations.relayNode),
                  _buildPickerButton(
                    label: relayText,
                    onPressed: () => unawaited(_pickRelay()),
                  ),
                  Text(
                    appLocalizations.relayNodeHint,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              if (_dialerProxy.isNotEmpty) _buildFallbackSection(context),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  _buildFieldLabel(appLocalizations.nodeListPosition),
                  PopupAnchor(
                    targetBuilder: (open) => _buildPickerButton(
                      label: _positionLabel(_position),
                      onPressed: open,
                    ),
                    popupBuilder: (_) => PopupMenu(
                      items: [
                        for (final pos in ProxyChainPosition.values)
                          PopupMenuItem(
                            label: _positionLabel(pos),
                            checked: pos == _position,
                            onPressed: () {
                              setState(() {
                                _position = pos;
                                _errorText = null;
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                  if (_position == ProxyChainPosition.afterNode)
                    _buildPickerButton(
                      label: _afterNodeName.isEmpty
                          ? appLocalizations.anchorNode
                          : _afterNodeName,
                      onPressed: () => unawaited(_pickAnchorNode()),
                    ),
                  Text(
                    appLocalizations.positionHelp,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  _buildFieldLabel(appLocalizations.nodeParamsYaml),
                  TextField(
                    controller: _yamlController,
                    maxLines: 8,
                    minLines: 6,
                    autocorrect: false,
                    style: AppTextStyle.footnote.of(context).toJetBrainsMono,
                    onChanged: (_) {
                      _yamlTouched = true;
                      if (_errorText != null) {
                        setState(() {
                          _errorText = null;
                        });
                      }
                    },
                  ),
                  Text(
                    appLocalizations.nodeParamsYamlHint,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              if (_errorText != null)
                Text(
                  _errorText!,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
