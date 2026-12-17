import 'dart:convert';

import 'package:fl_clash/features/workspace/data/app_presets.dart';
import 'package:fl_clash/features/workspace/data/rule_resource_catalog.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';

const tailscaleExitNodeId = 'mesh:tailscale';

class WorkspaceState {
  const WorkspaceState({
    this.nodes = const [],
    this.subscriptions = const [],
    this.selectedNodeId,
    this.rules = const [],
    this.regionRouting = const RegionRoutingConfig(),
    this.bypassLan = true,
    this.appRoutingEnabled = true,
    this.appEntries = const [],
    this.ruleResources = const [],
    this.githubMirror = '',
    this.ruleResourceAutoUpdateHours = 24,
    this.subscriptionProxyPolicy = SubscriptionProxyPolicy.follow,
    this.subscriptionUserAgent = '',
    this.nodeViewMode = NodeViewMode.card,
    this.nodeSortMode = NodeSortMode.defaultOrder,
    this.restartOnNodeChange = false,
    this.savedTestUrls = const [],
    this.loaded = false,
  });

  final List<ManagedNode> nodes;
  final List<NodeSubscription> subscriptions;
  final String? selectedNodeId;
  final List<FlowRule> rules;
  final RegionRoutingConfig regionRouting;
  final bool bypassLan;
  final bool appRoutingEnabled;
  final List<AppRoutingEntry> appEntries;
  final List<RuleResource> ruleResources;
  final String githubMirror;
  final int ruleResourceAutoUpdateHours;
  final SubscriptionProxyPolicy subscriptionProxyPolicy;
  final String subscriptionUserAgent;
  final NodeViewMode nodeViewMode;
  final NodeSortMode nodeSortMode;
  final bool restartOnNodeChange;
  final List<String> savedTestUrls;
  final bool loaded;

  factory WorkspaceState.initial({bool loaded = false}) {
    return WorkspaceState(
      appEntries: List<AppRoutingEntry>.from(builtinAppPresets),
      ruleResources: defaultBuiltinRuleResources(),
      loaded: loaded,
    );
  }

  ManagedNode? get selectedNode {
    if (selectedNodeId == null) return null;
    for (final node in nodes) {
      if (node.id == selectedNodeId) return node;
    }
    return null;
  }

  List<ManagedNode> get manualNodes => nodes.where((n) => n.isManual).toList();

  List<ManagedNode> get meshNodes => nodes.where((n) => n.isMesh).toList();

  List<ManagedNode> nodesForSubscription(String subscriptionId) =>
      nodes.where((n) => n.subscriptionId == subscriptionId).toList();

  ManagedNode? findNodeById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final node in nodes) {
      if (node.id == id) return node;
    }
    return null;
  }

  NodeSubscription? findSubscriptionById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final sub in subscriptions) {
      if (sub.id == id) return sub;
    }
    return null;
  }

  WorkspaceState copyWith({
    List<ManagedNode>? nodes,
    List<NodeSubscription>? subscriptions,
    String? selectedNodeId,
    bool clearSelectedNodeId = false,
    List<FlowRule>? rules,
    RegionRoutingConfig? regionRouting,
    bool? bypassLan,
    bool? appRoutingEnabled,
    List<AppRoutingEntry>? appEntries,
    List<RuleResource>? ruleResources,
    String? githubMirror,
    int? ruleResourceAutoUpdateHours,
    SubscriptionProxyPolicy? subscriptionProxyPolicy,
    String? subscriptionUserAgent,
    NodeViewMode? nodeViewMode,
    NodeSortMode? nodeSortMode,
    bool? restartOnNodeChange,
    List<String>? savedTestUrls,
    bool? loaded,
  }) {
    return WorkspaceState(
      nodes: nodes ?? this.nodes,
      subscriptions: subscriptions ?? this.subscriptions,
      selectedNodeId: clearSelectedNodeId
          ? null
          : (selectedNodeId ?? this.selectedNodeId),
      rules: rules ?? this.rules,
      regionRouting: regionRouting ?? this.regionRouting,
      bypassLan: bypassLan ?? this.bypassLan,
      appRoutingEnabled: appRoutingEnabled ?? this.appRoutingEnabled,
      appEntries: appEntries ?? this.appEntries,
      ruleResources: ruleResources ?? this.ruleResources,
      githubMirror: githubMirror ?? this.githubMirror,
      ruleResourceAutoUpdateHours:
          ruleResourceAutoUpdateHours ?? this.ruleResourceAutoUpdateHours,
      subscriptionProxyPolicy:
          subscriptionProxyPolicy ?? this.subscriptionProxyPolicy,
      subscriptionUserAgent:
          subscriptionUserAgent ?? this.subscriptionUserAgent,
      nodeViewMode: nodeViewMode ?? this.nodeViewMode,
      nodeSortMode: nodeSortMode ?? this.nodeSortMode,
      restartOnNodeChange: restartOnNodeChange ?? this.restartOnNodeChange,
      savedTestUrls: savedTestUrls ?? this.savedTestUrls,
      loaded: loaded ?? this.loaded,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'version': 1,
      'nodes': nodes.map((n) => n.toJson()).toList(),
      'subscriptions': subscriptions.map((s) => s.toJson()).toList(),
      if (selectedNodeId != null) 'selectedNodeId': selectedNodeId,
      'rules': rules.map((r) => r.toJson()).toList(),
      'regionRouting': regionRouting.toJson(),
      'bypassLan': bypassLan,
      'appRoutingEnabled': appRoutingEnabled,
      'appEntries': appEntries.map((a) => a.toJson()).toList(),
      'ruleResources': ruleResources.map((r) => r.toJson()).toList(),
      'githubMirror': githubMirror,
      'ruleResourceAutoUpdateHours': ruleResourceAutoUpdateHours,
      'subscriptionProxyPolicy': subscriptionProxyPolicy.name,
      'subscriptionUserAgent': subscriptionUserAgent,
      'nodeViewMode': nodeViewMode.name,
      'nodeSortMode': nodeSortMode.name,
      'restartOnNodeChange': restartOnNodeChange,
      'savedTestUrls': savedTestUrls,
    };
  }

  String toJsonString() {
    return const JsonEncoder.withIndent('  ').convert(toJson());
  }

  factory WorkspaceState.fromJson(Map<String, dynamic> json) {
    final rawNodes = json['nodes'];
    final nodes = rawNodes is List
        ? rawNodes
              .whereType<Map>()
              .map((m) => ManagedNode.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : <ManagedNode>[];

    final rawSubs = json['subscriptions'];
    final subscriptions = rawSubs is List
        ? rawSubs
              .whereType<Map>()
              .map(
                (m) => NodeSubscription.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList()
        : <NodeSubscription>[];

    final rawRules = json['rules'];
    final rules = rawRules is List
        ? rawRules
              .whereType<Map>()
              .map((m) => FlowRule.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : <FlowRule>[];

    final rawApps = json['appEntries'];
    final savedApps = rawApps is List
        ? rawApps
              .whereType<Map>()
              .map(
                (m) => AppRoutingEntry.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList()
        : <AppRoutingEntry>[];

    final rawResources = json['ruleResources'];
    final savedResources = rawResources is List
        ? rawResources
              .whereType<Map>()
              .map((m) => RuleResource.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : <RuleResource>[];

    final rawRegion = json['regionRouting'];
    return WorkspaceState(
      nodes: nodes,
      subscriptions: subscriptions,
      selectedNodeId: json['selectedNodeId']?.toString(),
      rules: rules,
      regionRouting: RegionRoutingConfig.fromJson(
        rawRegion is Map ? Map<String, dynamic>.from(rawRegion) : null,
      ),
      bypassLan: json['bypassLan'] != false,
      appRoutingEnabled: json['appRoutingEnabled'] != false,
      appEntries: mergeBuiltinAppPresets(savedApps),
      ruleResources: mergeBuiltinRuleResources(savedResources),
      githubMirror: json['githubMirror']?.toString() ?? '',
      ruleResourceAutoUpdateHours: json['ruleResourceAutoUpdateHours'] is int
          ? json['ruleResourceAutoUpdateHours'] as int
          : 24,
      subscriptionProxyPolicy: SubscriptionProxyPolicy.fromJson(
        json['subscriptionProxyPolicy']?.toString(),
      ),
      subscriptionUserAgent: json['subscriptionUserAgent']?.toString() ?? '',
      nodeViewMode: NodeViewMode.fromJson(json['nodeViewMode']?.toString()),
      nodeSortMode: NodeSortMode.fromJson(json['nodeSortMode']?.toString()),
      restartOnNodeChange: json['restartOnNodeChange'] == true,
      savedTestUrls: json['savedTestUrls'] is List
          ? (json['savedTestUrls'] as List)
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList()
          : const [],
      loaded: true,
    );
  }
}
