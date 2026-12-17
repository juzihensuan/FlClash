import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/workspace/flag_detect.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/nodes/node_edit_fields.dart';
import 'package:fl_clash/views/nodes/node_widgets.dart';
import 'package:fl_clash/views/routing/routing_pickers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NodeEditSheet extends ConsumerStatefulWidget {
  const NodeEditSheet({
    super.key,
    this.existing,
    this.initialProtocol = 'vless',
    this.asMeshWireGuard = false,
  });

  final ManagedNode? existing;
  final String initialProtocol;
  final bool asMeshWireGuard;

  @override
  ConsumerState<NodeEditSheet> createState() => _NodeEditSheetState();
}

class _NodeEditSheetState extends ConsumerState<NodeEditSheet> {
  late final NodeFormControllers _ctrl;
  late String _protocol;
  late String _network;
  late bool _tlsEnabled;
  late bool _realityEnabled;
  late bool _skipCertVerify;
  late bool _udpEnabled;
  late bool _rawMode;
  String? _detourId;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cfg =
        widget.existing?.config ??
        <String, dynamic>{
          'type': widget.asMeshWireGuard ? 'wireguard' : widget.initialProtocol,
          'port': 443,
        };
    _ctrl = NodeFormControllers(cfg);
    final rawProto = (cfg['type']?.toString() ?? widget.initialProtocol)
        .toLowerCase();
    _protocol = editableNodeProtocols.contains(rawProto) ? rawProto : 'vless';
    _rawMode =
        (widget.existing?.rawCustom == true) ||
        !editableNodeProtocols.contains(rawProto);
    _network = (cfg['network']?.toString() ?? 'tcp').toLowerCase();
    final reality = cfg['reality-opts'];
    _realityEnabled =
        reality is Map &&
        (reality['public-key']?.toString().isNotEmpty ?? false);
    _tlsEnabled =
        cfg['tls'] == true ||
        _realityEnabled ||
        _protocol == 'trojan' ||
        _protocol == 'anytls' ||
        _protocol == 'hysteria2' ||
        _protocol == 'tuic';
    _skipCertVerify = cfg['skip-cert-verify'] == true;
    _udpEnabled = cfg['udp'] != false;
    _detourId = widget.existing?.detourId;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _pasteWgQuick() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty || !_ctrl.tryFillFromWgQuick(text)) {
      if (!mounted) return;
      setState(() => _error = context.appLocalizations.importConfigInvalid);
      return;
    }
    setState(() {
      _protocol = 'wireguard';
      _error = null;
    });
  }

  Future<void> _pickDetour() async {
    final ws = ref.read(workspaceProvider);
    final filtered = ws.copyWith(
      nodes: ws.nodes.where((n) => n.id != widget.existing?.id).toList(),
    );
    final picked = await showNodePickerSheet(
      context,
      state: filtered,
      currentNodeId: _detourId,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _detourId = picked == followGlobalNodeSentinel ? null : picked;
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final Map<String, dynamic> config;
      if (_rawMode) {
        final parsed = parseRawNodeMapping(_ctrl.rawYaml.text);
        if (parsed == null) {
          setState(() {
            _saving = false;
            _error = context.appLocalizations.definitionNotMap;
          });
          return;
        }
        config = parsed;
      } else {
        if (_ctrl.server.text.trim().isEmpty) {
          setState(() {
            _saving = false;
            _error = context.appLocalizations.emptyTip(
              context.appLocalizations.server,
            );
          });
          return;
        }
        config = _ctrl.buildConfig(
          protocol: _protocol,
          network: _network,
          tlsEnabled: _tlsEnabled,
          realityEnabled: _realityEnabled,
          skipCertVerify: _skipCertVerify,
          udpEnabled: _udpEnabled,
        );
      }

      if (ref.read(coreStatusProvider) == CoreStatus.connected) {
        try {
          final rejected = await ref.read(coreHandlerProvider).validateProxies([
            config,
          ]);
          if (rejected[0] case final issue?) {
            if (!mounted) return;
            setState(() {
              _saving = false;
              _error = issue;
            });
            return;
          }
        } catch (_) {}
      }

      final isWgMesh =
          widget.asMeshWireGuard ||
          widget.existing?.meshKind == MeshKind.wireguard ||
          config['type']?.toString().toLowerCase() == 'wireguard';
      final nodeName = config['name']?.toString().trim().isNotEmpty == true
          ? config['name'].toString().trim()
          : '${customProxyTypeLabel(config['type']?.toString() ?? '')} ${config['server'] ?? ''}';
      config['name'] = nodeName;

      final node =
          (widget.existing ??
                  ManagedNode(
                    id: '',
                    name: nodeName,
                    config: config,
                    source: isWgMesh ? NodeSource.mesh : NodeSource.manual,
                    meshKind: isWgMesh ? MeshKind.wireguard : null,
                  ))
              .copyWith(
                name: nodeName,
                config: config,
                detourId: _detourId,
                clearDetourId: _detourId == null,
                rawCustom: _rawMode,
              );

      ref.read(workspaceProvider.notifier).upsertNode(node);
      if (!mounted) return;
      Navigator.of(context).pop(node);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final allNodes = ref.watch(workspaceProvider.select((s) => s.nodes));
    final detourNode = _detourId == null
        ? null
        : allNodes.where((n) => n.id == _detourId).firstOrNull;
    final detourName = detourNode?.name ?? l.wsNoProxyChain;

    return FormPage(
      title: widget.existing == null ? l.wsAddNode : l.wsEditNode,
      onSave: _save,
      saving: _saving,
      error: _error,
      actions: [
        if (!_rawMode && _protocol == 'wireguard')
          IconButtonData(
            glyph: AppGlyphs.paste,
            tooltip: l.wsPasteWgQuick,
            onPressed: _pasteWgQuick,
          ),
      ],
      children: [
        generateSection(
          items: [
            ListItem<bool>.options(
              title: Text(l.mode),
              options: const [false, true],
              value: _rawMode,
              textBuilder: (raw) =>
                  raw ? l.wsRawConfigMode : l.wsStructuredMode,
              onChanged: (raw) {
                if (raw && !_rawMode) {
                  final built = _ctrl.buildConfig(
                    protocol: _protocol,
                    network: _network,
                    tlsEnabled: _tlsEnabled,
                    realityEnabled: _realityEnabled,
                    skipCertVerify: _skipCertVerify,
                    udpEnabled: _udpEnabled,
                  );
                  _ctrl.rawYaml.text = yaml.encode(built);
                }
                setState(() => _rawMode = raw);
              },
            ),
          ],
        ),
        if (_rawMode)
          generateSection(
            title: l.wsRawConfigMode,
            last: true,
            items: [
              DecorationListItem(
                title: TextField(
                  controller: _ctrl.rawYaml,
                  minLines: 10,
                  maxLines: 18,
                  style: AppTextStyle.footnote.of(context),
                  decoration: const InputDecoration.collapsed(
                    border: NoInputBorder(),
                    hintText: 'name: My Node\ntype: vless\nserver: ...',
                  ),
                ),
              ),
            ],
          )
        else ...[
          generateSection(
            title: l.wsBasicInfo,
            items: [
              ListItem<String>.options(
                title: Text(l.protocol),
                options: editableNodeProtocols,
                value: _protocol,
                textBuilder: customProxyTypeLabel,
                onChanged: (proto) {
                  setState(() {
                    _protocol = proto;
                    if (proto == 'trojan' ||
                        proto == 'anytls' ||
                        proto == 'hysteria2' ||
                        proto == 'tuic') {
                      _tlsEnabled = true;
                    }
                  });
                },
              ),
              FormRow(
                title: l.name,
                trailing: FormRowTextField(
                  controller: _ctrl.name,
                  hintText: l.optional,
                  textInputAction: TextInputAction.next,
                ),
              ),
              FormRow(
                title: l.server,
                trailing: FormRowTextField(
                  controller: _ctrl.server,
                  hintText: l.required,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                ),
              ),
              FormRow(
                title: l.port,
                trailing: FormRowTextField(
                  controller: _ctrl.port,
                  hintText: '443',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textInputAction: TextInputAction.next,
                ),
              ),
            ],
          ),
          if (_buildAuthRows(context) case final authRows
              when authRows.isNotEmpty)
            generateSection(
              title: customProxyTypeLabel(_protocol),
              items: authRows,
            ),
          if (_buildSecurityRows(context) case final secRows
              when secRows.isNotEmpty)
            generateSection(title: l.wsSecurityTransport, items: secRows),
          generateSection(
            title: l.wsAdvancedOptions,
            last: true,
            items: [
              ListItem.toggle(
                title: const Text('UDP'),
                value: _udpEnabled,
                onChanged: (v) => setState(() => _udpEnabled = v),
              ),
              ListItem(
                title: Text(l.wsProxyChain),
                subtitle: detourNode == null
                    ? Text(l.wsNoProxyChain)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        spacing: 6,
                        children: [
                          if (!hasFlagEmoji(detourNode.name))
                            NodeFlagBadge(name: detourNode.name, size: 16),
                          Flexible(
                            child: EmojiText(
                              detourName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                trailing: const GlyphIcon(AppGlyphs.chevronForward),
                onTap: () => unawaited(_pickDetour()),
              ),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _buildAuthRows(BuildContext context) {
    final l = context.appLocalizations;
    if (_protocol == 'wireguard') return _buildWireGuardRows(context);
    final rows = <Widget>[];
    if (_protocol == 'vless' || _protocol == 'vmess' || _protocol == 'tuic') {
      rows.add(
        FormRow(
          title: 'UUID',
          trailing: FormRowTextField(
            controller: _ctrl.uuid,
            hintText: l.required,
            autocorrect: false,
          ),
        ),
      );
    }
    if (_protocol == 'vless') {
      rows.add(
        FormRow(
          title: 'Flow',
          trailing: FormRowTextField(
            controller: _ctrl.flow,
            hintText: 'xtls-rprx-vision',
            autocorrect: false,
          ),
        ),
      );
    }
    if (_protocol == 'vmess' || _protocol == 'ss') {
      rows.add(
        FormRow(
          title: l.cipher,
          trailing: FormRowTextField(
            controller: _ctrl.cipher,
            hintText: _protocol == 'vmess' ? 'auto' : 'aes-256-gcm',
            autocorrect: false,
          ),
        ),
      );
    }
    if (_protocol == 'vmess') {
      rows.add(
        FormRow(
          title: 'AlterId',
          trailing: FormRowTextField(
            controller: _ctrl.alterId,
            hintText: '0',
            keyboardType: TextInputType.number,
          ),
        ),
      );
    }
    if (_protocol == 'ssh' || _protocol == 'socks5' || _protocol == 'http') {
      rows.add(
        FormRow(
          title: l.username,
          trailing: FormRowTextField(
            controller: _ctrl.username,
            hintText: l.optional,
            autocorrect: false,
          ),
        ),
      );
    }
    if (_protocol == 'trojan' ||
        _protocol == 'anytls' ||
        _protocol == 'ss' ||
        _protocol == 'hysteria2' ||
        _protocol == 'tuic' ||
        _protocol == 'ssh' ||
        _protocol == 'socks5' ||
        _protocol == 'http') {
      rows.add(
        FormRow(
          title: l.password,
          trailing: FormRowSecretTextField(
            controller: _ctrl.password,
            hintText: _protocol == 'socks5' || _protocol == 'http'
                ? l.optional
                : l.required,
          ),
        ),
      );
    }
    if (_protocol == 'hysteria2') {
      rows.addAll([
        FormRow(
          title: l.obfs,
          trailing: FormRowTextField(
            controller: _ctrl.obfs,
            hintText: 'salamander',
            autocorrect: false,
          ),
        ),
        FormRow(
          title: l.obfsPassword,
          trailing: FormRowSecretTextField(
            controller: _ctrl.obfsPassword,
            hintText: l.optional,
          ),
        ),
      ]);
    }
    if (_protocol == 'tuic') {
      rows.addAll([
        FormRow(
          title: l.congestionControl,
          trailing: FormRowTextField(
            controller: _ctrl.congestionControl,
            hintText: 'bbr',
            autocorrect: false,
          ),
        ),
        FormRow(
          title: l.udpRelayMode,
          trailing: FormRowTextField(
            controller: _ctrl.udpRelayMode,
            hintText: 'native',
            autocorrect: false,
          ),
        ),
      ]);
    }
    if (_protocol == 'snell') {
      rows.addAll([
        FormRow(
          title: 'PSK',
          trailing: FormRowSecretTextField(
            controller: _ctrl.psk,
            hintText: l.required,
          ),
        ),
        FormRow(
          title: l.protocolVersion,
          trailing: FormRowTextField(
            controller: _ctrl.snellVersion,
            hintText: '4',
            keyboardType: TextInputType.number,
          ),
        ),
      ]);
    }
    return rows;
  }

  List<Widget> _buildWireGuardRows(BuildContext context) {
    final l = context.appLocalizations;
    return [
      FormRow(
        title: l.privateKey,
        trailing: FormRowSecretTextField(
          controller: _ctrl.wgPrivateKey,
          hintText: l.required,
        ),
      ),
      FormRow(
        title: l.publicKey,
        trailing: FormRowTextField(
          controller: _ctrl.wgPublicKey,
          hintText: l.required,
          autocorrect: false,
        ),
      ),
      FormRow(
        title: l.preSharedKey,
        trailing: FormRowSecretTextField(
          controller: _ctrl.wgPreSharedKey,
          hintText: l.optional,
        ),
      ),
      FormRow(
        title: 'IPv4',
        trailing: FormRowTextField(
          controller: _ctrl.wgIp,
          hintText: '172.16.0.2/32',
          autocorrect: false,
        ),
      ),
      FormRow(
        title: 'IPv6',
        trailing: FormRowTextField(
          controller: _ctrl.wgIpv6,
          hintText: l.optional,
          autocorrect: false,
        ),
      ),
      FormRow(
        title: 'MTU',
        trailing: FormRowTextField(
          controller: _ctrl.wgMtu,
          hintText: '1280',
          keyboardType: TextInputType.number,
        ),
      ),
      FormRow(
        title: 'Reserved',
        trailing: FormRowTextField(
          controller: _ctrl.wgReserved,
          hintText: '0, 0, 0',
          autocorrect: false,
        ),
      ),
    ];
  }

  List<Widget> _buildSecurityRows(BuildContext context) {
    final l = context.appLocalizations;
    final rows = <Widget>[..._buildTransportRows(context)];
    final supportsTls =
        _protocol == 'vless' ||
        _protocol == 'vmess' ||
        _protocol == 'trojan' ||
        _protocol == 'anytls' ||
        _protocol == 'hysteria2' ||
        _protocol == 'tuic' ||
        _protocol == 'http';
    if (!supportsTls) return rows;

    if (_protocol == 'vless' || _protocol == 'vmess' || _protocol == 'http') {
      rows.add(
        ListItem.toggle(
          title: const Text('TLS'),
          value: _tlsEnabled,
          onChanged: (v) => setState(() => _tlsEnabled = v),
        ),
      );
    }
    if (_protocol == 'vless' ||
        _protocol == 'trojan' ||
        _protocol == 'anytls') {
      rows.add(
        ListItem.toggle(
          title: const Text('REALITY'),
          value: _realityEnabled,
          onChanged: (v) => setState(() {
            _realityEnabled = v;
            if (v) _tlsEnabled = true;
          }),
        ),
      );
    }
    rows.add(
      ListItem.toggle(
        title: Text(l.skipCertVerify),
        value: _skipCertVerify,
        onChanged: (v) => setState(() => _skipCertVerify = v),
      ),
    );
    if (_tlsEnabled || _realityEnabled) {
      rows.addAll([
        FormRow(
          title: 'SNI',
          trailing: FormRowTextField(
            controller: _ctrl.sni,
            hintText: l.optional,
            autocorrect: false,
          ),
        ),
        FormRow(
          title: l.clientFingerprint,
          trailing: FormRowTextField(
            controller: _ctrl.fingerprint,
            hintText: 'chrome',
            autocorrect: false,
          ),
        ),
        FormRow(
          title: 'ALPN',
          trailing: FormRowTextField(
            controller: _ctrl.alpn,
            hintText: 'h2, http/1.1',
            autocorrect: false,
          ),
        ),
      ]);
    }
    if (_realityEnabled) {
      rows.addAll([
        FormRow(
          title: 'REALITY ${l.publicKey}',
          trailing: FormRowTextField(
            controller: _ctrl.realityPublicKey,
            hintText: l.required,
            autocorrect: false,
          ),
        ),
        FormRow(
          title: 'REALITY Short ID',
          trailing: FormRowTextField(
            controller: _ctrl.realityShortId,
            hintText: l.optional,
            autocorrect: false,
          ),
        ),
      ]);
    }
    if (_protocol == 'anytls') {
      rows.addAll([
        FormRow(
          title: l.idleSessionCheckInterval,
          trailing: FormRowTextField(
            controller: _ctrl.anyTlsIdleCheck,
            hintText: '30',
            keyboardType: TextInputType.number,
          ),
        ),
        FormRow(
          title: l.idleSessionTimeout,
          trailing: FormRowTextField(
            controller: _ctrl.anyTlsIdleTimeout,
            hintText: '30',
            keyboardType: TextInputType.number,
          ),
        ),
        FormRow(
          title: l.minIdleSessions,
          trailing: FormRowTextField(
            controller: _ctrl.anyTlsMinIdle,
            hintText: '0',
            keyboardType: TextInputType.number,
          ),
        ),
      ]);
    }
    return rows;
  }

  List<Widget> _buildTransportRows(BuildContext context) {
    final l = context.appLocalizations;
    if (_protocol != 'vless' && _protocol != 'vmess' && _protocol != 'trojan') {
      return const [];
    }
    return [
      ListItem<String>.options(
        title: Text(l.network),
        options: const ['tcp', 'ws', 'grpc'],
        value: _network,
        textBuilder: (v) => v.toUpperCase(),
        onChanged: (v) => setState(() => _network = v),
      ),
      if (_network == 'ws') ...[
        FormRow(
          title: 'WS Path',
          trailing: FormRowTextField(
            controller: _ctrl.wsPath,
            hintText: '/',
            autocorrect: false,
          ),
        ),
        FormRow(
          title: 'WS Host',
          trailing: FormRowTextField(
            controller: _ctrl.wsHost,
            hintText: l.optional,
            autocorrect: false,
          ),
        ),
      ] else if (_network == 'grpc')
        FormRow(
          title: 'gRPC Service',
          trailing: FormRowTextField(
            controller: _ctrl.grpcService,
            hintText: l.optional,
            autocorrect: false,
          ),
        ),
    ];
  }
}
