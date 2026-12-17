part of 'flowz_backup_service.dart';

class FlowZMergeResult {
  const FlowZMergeResult({
    required this.state,
    required this.restoredNodesCount,
    required this.restoredRulesCount,
    required this.disabledCrossPlatformRules,
    this.tailscaleConfig,
  });

  final WorkspaceState state;
  final int restoredNodesCount;
  final int restoredRulesCount;
  final int disabledCrossPlatformRules;
  final FlowZTailscaleRestore? tailscaleConfig;
}

FlowZMergeResult mergeFlowZBackup({
  required WorkspaceState current,
  required ParsedFlowZBackup backup,
  required Set<FlowZBackupCategory> categories,
  bool replaceMode = true,
}) {
  final nodesPart = _mergeNodeCategories(
    current: current,
    backup: backup,
    categories: categories,
    replaceMode: replaceMode,
  );
  final routingPart = _mergeRoutingCategories(
    current: current,
    backup: backup,
    categories: categories,
    replaceMode: replaceMode,
  );

  final nextSelected = _resolveSelectedNodeId(
    currentSelected: current.selectedNodeId,
    backupSelected: backup.selectedServerId,
    tailscaleServerIds: backup.tailscaleServerIds,
    hasTailscale: nodesPart.tailscaleConfig != null,
    allNodes: nodesPart.allNodes,
  );

  final nextState = current.copyWith(
    nodes: nodesPart.allNodes,
    subscriptions: nodesPart.subscriptions,
    selectedNodeId: nextSelected,
    clearSelectedNodeId: nextSelected == null,
    rules: routingPart.rules,
    ruleResources: routingPart.resources,
    appEntries: routingPart.appEntries,
    appRoutingEnabled: routingPart.appRoutingEnabled,
    loaded: true,
  );

  return FlowZMergeResult(
    state: nextState,
    restoredNodesCount: nodesPart.restoredNodesCount,
    restoredRulesCount: routingPart.restoredRulesCount,
    disabledCrossPlatformRules:
        categories.contains(FlowZBackupCategory.customRules)
        ? backup.disabledCrossPlatformRuleCount
        : 0,
    tailscaleConfig: nodesPart.tailscaleConfig,
  );
}

({
  List<ManagedNode> allNodes,
  List<NodeSubscription> subscriptions,
  int restoredNodesCount,
  FlowZTailscaleRestore? tailscaleConfig,
})
_mergeNodeCategories({
  required WorkspaceState current,
  required ParsedFlowZBackup backup,
  required Set<FlowZBackupCategory> categories,
  required bool replaceMode,
}) {
  var manualNodes = List<ManagedNode>.from(current.manualNodes);
  var meshNodes = List<ManagedNode>.from(current.meshNodes);
  var subscriptions = List<NodeSubscription>.from(current.subscriptions);
  var subNodes = current.nodes
      .where((n) => n.subscriptionId != null && n.subscriptionId!.isNotEmpty)
      .toList();
  var restoredNodesCount = 0;
  FlowZTailscaleRestore? tailscaleOut;

  if (categories.contains(FlowZBackupCategory.manualNodes) &&
      backup.manualNodes.isNotEmpty) {
    manualNodes = replaceMode
        ? List<ManagedNode>.from(backup.manualNodes)
        : _mergeById(manualNodes, backup.manualNodes, (n) => n.id);
    restoredNodesCount += backup.manualNodes.length;
  }

  if (categories.contains(FlowZBackupCategory.meshNodes) &&
      backup.meshCount > 0) {
    if (backup.meshNodes.isNotEmpty) {
      meshNodes = replaceMode
          ? List<ManagedNode>.from(backup.meshNodes)
          : _mergeById(meshNodes, backup.meshNodes, (n) => n.id);
      restoredNodesCount += backup.meshNodes.length;
    }
    tailscaleOut = backup.tailscaleConfig;
  }

  if (categories.contains(FlowZBackupCategory.subscriptions) &&
      (backup.subscriptions.isNotEmpty ||
          backup.subscriptionNodes.isNotEmpty)) {
    subscriptions = replaceMode
        ? List<NodeSubscription>.from(backup.subscriptions)
        : _mergeById(subscriptions, backup.subscriptions, (s) => s.id);
    subNodes = replaceMode
        ? List<ManagedNode>.from(backup.subscriptionNodes)
        : _mergeById(subNodes, backup.subscriptionNodes, (n) => n.id);
    restoredNodesCount += backup.subscriptionNodes.length;
  }

  return (
    allNodes: <ManagedNode>[...manualNodes, ...meshNodes, ...subNodes],
    subscriptions: subscriptions,
    restoredNodesCount: restoredNodesCount,
    tailscaleConfig: tailscaleOut,
  );
}

({
  List<FlowRule> rules,
  List<RuleResource> resources,
  List<AppRoutingEntry> appEntries,
  bool appRoutingEnabled,
  int restoredRulesCount,
})
_mergeRoutingCategories({
  required WorkspaceState current,
  required ParsedFlowZBackup backup,
  required Set<FlowZBackupCategory> categories,
  required bool replaceMode,
}) {
  var rules = List<FlowRule>.from(current.rules);
  var resources = List<RuleResource>.from(current.ruleResources);
  var appEntries = List<AppRoutingEntry>.from(current.appEntries);
  var appRoutingEnabled = current.appRoutingEnabled;
  var restoredRulesCount = 0;

  if (categories.contains(FlowZBackupCategory.customRules) &&
      (backup.rules.isNotEmpty || backup.ruleResources.isNotEmpty)) {
    if (backup.rules.isNotEmpty) {
      rules = replaceMode
          ? List<FlowRule>.from(backup.rules)
          : _mergeById(rules, backup.rules, (r) => r.id);
      restoredRulesCount += backup.rules.length;
    }
    if (backup.ruleResources.isNotEmpty) {
      final base = replaceMode
          ? backup.ruleResources
          : _mergeById(resources, backup.ruleResources, (r) => r.id);
      resources = mergeBuiltinRuleResources(base);
    }
  }

  if (categories.contains(FlowZBackupCategory.appRules) &&
      (backup.appEntries.isNotEmpty || backup.appRoutingEnabled != null)) {
    if (backup.appRoutingEnabled != null) {
      appRoutingEnabled = backup.appRoutingEnabled!;
    }
    if (backup.appEntries.isNotEmpty) {
      appEntries = replaceMode
          ? mergeBuiltinAppPresets(backup.appEntries)
          : mergeBuiltinAppPresets(
              _mergeById(appEntries, backup.appEntries, (a) => a.id),
            );
    }
  }

  return (
    rules: rules,
    resources: resources,
    appEntries: appEntries,
    appRoutingEnabled: appRoutingEnabled,
    restoredRulesCount: restoredRulesCount,
  );
}

String? _resolveSelectedNodeId({
  required String? currentSelected,
  required String? backupSelected,
  required Set<String> tailscaleServerIds,
  required bool hasTailscale,
  required List<ManagedNode> allNodes,
}) {
  final validIds = allNodes.map((n) => n.id).toSet();
  var nextSelected = currentSelected;
  if (backupSelected != null && backupSelected.isNotEmpty) {
    if (tailscaleServerIds.contains(backupSelected) && hasTailscale) {
      nextSelected = tailscaleExitNodeId;
    } else if (validIds.contains(backupSelected)) {
      nextSelected = backupSelected;
    }
  }
  if (nextSelected != tailscaleExitNodeId && !validIds.contains(nextSelected)) {
    nextSelected = allNodes.isNotEmpty ? allNodes.first.id : null;
  }
  return nextSelected;
}

List<T> _mergeById<T>(
  List<T> existing,
  List<T> incoming,
  String Function(T item) idOf,
) {
  final byId = <String, T>{for (final item in existing) idOf(item): item};
  final order = <String>[for (final item in existing) idOf(item)];
  for (final item in incoming) {
    final id = idOf(item);
    if (!byId.containsKey(id)) order.add(id);
    byId[id] = item;
  }
  return [for (final id in order) byId[id] as T];
}
