import 'dart:async';

import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/workspace/data/rule_resource_catalog.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/models/workspace_state.dart';
import 'package:fl_clash/features/workspace/workspace_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final workspaceStorageProvider = Provider<WorkspaceStorage>(
  (_) => workspaceStorage,
);

final workspaceProvider = NotifierProvider<WorkspaceNotifier, WorkspaceState>(
  WorkspaceNotifier.new,
);

final workspacePendingChangesProvider =
    NotifierProvider<WorkspacePendingNotifier, bool>(
      WorkspacePendingNotifier.new,
    );

final workspaceConfigRevisionProvider =
    NotifierProvider<WorkspaceConfigRevisionNotifier, int>(
      WorkspaceConfigRevisionNotifier.new,
    );

final workspaceLatenciesProvider =
    NotifierProvider<WorkspaceLatenciesNotifier, Map<String, int?>>(
      WorkspaceLatenciesNotifier.new,
    );

final workspaceTestingNodesProvider =
    NotifierProvider<WorkspaceTestingNodesNotifier, Set<String>>(
      WorkspaceTestingNodesNotifier.new,
    );

final workspaceResourceProgressProvider =
    NotifierProvider<
      WorkspaceResourceProgressNotifier,
      Map<String, RuleResourceDownloadProgress>
    >(WorkspaceResourceProgressNotifier.new);

final workspaceCompiledNamesProvider =
    NotifierProvider<WorkspaceCompiledNamesNotifier, Map<String, String>>(
      WorkspaceCompiledNamesNotifier.new,
    );

class WorkspaceCompiledNamesNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  void setMapping(Map<String, String> nodeIdToCompiledName) {
    state = nodeIdToCompiledName;
  }
}

class WorkspacePendingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markPending() => state = true;

  void clear() => state = false;
}

class WorkspaceConfigRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

class WorkspaceLatenciesNotifier extends Notifier<Map<String, int?>> {
  @override
  Map<String, int?> build() => const {};

  void setDelay(String nodeId, int? delayMs) {
    state = {...state, nodeId: delayMs};
  }

  void setMany(Map<String, int?> entries) {
    state = {...state, ...entries};
  }

  void removeIds(Iterable<String> ids) {
    final next = Map<String, int?>.from(state);
    for (final id in ids) {
      next.remove(id);
    }
    state = next;
  }
}

class WorkspaceTestingNodesNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void start(Iterable<String> ids) {
    state = {...state, ...ids};
  }

  void finish(Iterable<String> ids) {
    final next = Set<String>.from(state);
    for (final id in ids) {
      next.remove(id);
    }
    state = next;
  }
}

class WorkspaceResourceProgressNotifier
    extends Notifier<Map<String, RuleResourceDownloadProgress>> {
  @override
  Map<String, RuleResourceDownloadProgress> build() => const {};

  void update(RuleResourceDownloadProgress progress) {
    state = {...state, progress.id: progress};
  }

  void clear(String id) {
    final next = Map<String, RuleResourceDownloadProgress>.from(state)
      ..remove(id);
    state = next;
  }
}

class WorkspaceNotifier extends Notifier<WorkspaceState> {
  Future<void> _saveQueue = Future<void>.value();

  @override
  WorkspaceState build() {
    return WorkspaceState.initial();
  }

  Future<void> init() async {
    final storage = ref.read(workspaceStorageProvider);
    final loaded = await storage.load();
    state = loaded;
    ref.read(workspaceConfigRevisionProvider.notifier).bump();
  }

  void _commit(
    WorkspaceState next, {
    bool structural = false,
    bool autoApply = true,
  }) {
    state = next;
    _persist(next);
    if (structural) {
      if (autoApply) {
        ref.read(workspacePendingChangesProvider.notifier).clear();
        ref.read(workspaceConfigRevisionProvider.notifier).bump();
      } else {
        ref.read(workspacePendingChangesProvider.notifier).markPending();
      }
    }
  }

  void _persist(WorkspaceState snapshot) {
    final storage = ref.read(workspaceStorageProvider);
    _saveQueue = _saveQueue.then((_) async {
      try {
        await storage.save(snapshot);
      } catch (error) {
        commonPrint.log(
          'Saving workspace state failed: $error',
          logLevel: LogLevel.warning,
        );
      }
    });
  }

  Future<void> flush() => _saveQueue;

  void applyPendingChanges() {
    ref.read(workspacePendingChangesProvider.notifier).clear();
    ref.read(workspaceConfigRevisionProvider.notifier).bump();
  }

  void selectNode(String? nodeId) {
    if (state.selectedNodeId == nodeId) return;
    _commit(
      state.copyWith(
        selectedNodeId: nodeId,
        clearSelectedNodeId: nodeId == null,
      ),
    );
  }

  void upsertNode(ManagedNode node) {
    final now = DateTime.now().toIso8601String();
    final stamped = node.copyWith(
      id: node.id.isEmpty ? 'node_$uniqueId' : node.id,
      config: {...node.config, 'name': node.name},
      createdAt: node.createdAt ?? now,
      updatedAt: now,
    );
    final idx = state.nodes.indexWhere((n) => n.id == stamped.id);
    final updated = List<ManagedNode>.from(state.nodes);
    if (idx >= 0) {
      updated[idx] = stamped;
    } else {
      updated.add(stamped);
    }
    final nextSelected = state.selectedNodeId ?? stamped.id;
    final affectsActive =
        stamped.id == state.selectedNodeId ||
        state.selectedNodeId == null ||
        state.restartOnNodeChange;
    _commit(
      state.copyWith(nodes: updated, selectedNodeId: nextSelected),
      structural: true,
      autoApply: affectsActive,
    );
  }

  void addNodes(List<ManagedNode> incoming, {bool selectFirstIfEmpty = true}) {
    if (incoming.isEmpty) return;
    final now = DateTime.now().toIso8601String();
    final stamped = incoming.map((node) {
      return node.copyWith(
        id: node.id.isEmpty ? 'node_$uniqueId' : node.id,
        config: {...node.config, 'name': node.name},
        createdAt: node.createdAt ?? now,
        updatedAt: now,
      );
    }).toList();
    final updated = [...state.nodes, ...stamped];
    final nextSelected =
        state.selectedNodeId ?? (selectFirstIfEmpty ? stamped.first.id : null);
    _commit(
      state.copyWith(nodes: updated, selectedNodeId: nextSelected),
      structural: true,
      autoApply: state.selectedNodeId == null || state.restartOnNodeChange,
    );
  }

  void deleteNodes(Set<String> ids) {
    if (ids.isEmpty) return;
    final remaining = state.nodes.where((n) => !ids.contains(n.id)).toList();
    final activeDeleted =
        state.selectedNodeId != null && ids.contains(state.selectedNodeId);
    final nextSelected = activeDeleted
        ? (remaining.isNotEmpty ? remaining.first.id : null)
        : state.selectedNodeId;
    final cleanedNodes = remaining.map((n) {
      return ids.contains(n.detourId) ? n.copyWith(clearDetourId: true) : n;
    }).toList();
    ref.read(workspaceLatenciesProvider.notifier).removeIds(ids);
    _commit(
      state.copyWith(
        nodes: cleanedNodes,
        selectedNodeId: nextSelected,
        clearSelectedNodeId: nextSelected == null,
      ),
      structural: true,
      autoApply: activeDeleted || state.restartOnNodeChange,
    );
  }

  ManagedNode cloneNodeToManual(ManagedNode source, {String? suffix}) {
    final copyName = suffix == null
        ? '${source.name} Copy'
        : '${source.name} $suffix';
    final cloned = source.copyWith(
      id: 'node_$uniqueId',
      name: copyName,
      source: NodeSource.manual,
      clearMeshKind: true,
      clearSubscriptionId: true,
      clearProviderName: true,
      clearWarpMeta: true,
      config: {...source.config, 'name': copyName},
      createdAt: DateTime.now().toIso8601String(),
      updatedAt: DateTime.now().toIso8601String(),
    );
    upsertNode(cloned);
    return cloned;
  }

  void upsertSubscription(NodeSubscription sub) {
    final idx = state.subscriptions.indexWhere((s) => s.id == sub.id);
    final updated = List<NodeSubscription>.from(state.subscriptions);
    if (idx >= 0) {
      updated[idx] = sub;
    } else {
      updated.add(sub);
    }
    _commit(state.copyWith(subscriptions: updated));
  }

  void replaceSubscriptionNodes({
    required NodeSubscription subscription,
    required List<ManagedNode> nodes,
    Set<String> failedProviders = const {},
  }) {
    final keptOthers = <ManagedNode>[];
    for (final existing in state.nodes) {
      if (existing.subscriptionId != subscription.id) {
        keptOthers.add(existing);
      } else if (existing.providerName != null &&
          failedProviders.contains(existing.providerName)) {
        keptOthers.add(existing);
      }
    }
    final merged = [...keptOthers, ...nodes];
    final validIds = merged.map((n) => n.id).toSet();
    final nextSelected =
        (state.selectedNodeId != null &&
            (state.selectedNodeId == tailscaleExitNodeId ||
                validIds.contains(state.selectedNodeId)))
        ? state.selectedNodeId
        : (merged.isNotEmpty ? merged.first.id : null);

    final subs = List<NodeSubscription>.from(state.subscriptions);
    final subIdx = subs.indexWhere((s) => s.id == subscription.id);
    if (subIdx >= 0) {
      subs[subIdx] = subscription;
    } else {
      subs.add(subscription);
    }
    _commit(
      state.copyWith(
        nodes: merged,
        subscriptions: subs,
        selectedNodeId: nextSelected,
        clearSelectedNodeId: nextSelected == null,
      ),
      structural: true,
      autoApply: true,
    );
  }

  void deleteSubscription(String subscriptionId) {
    final removedIds = state.nodes
        .where((n) => n.subscriptionId == subscriptionId)
        .map((n) => n.id)
        .toSet();
    final subs = state.subscriptions
        .where((s) => s.id != subscriptionId)
        .toList();
    final remaining = state.nodes
        .where((n) => n.subscriptionId != subscriptionId)
        .toList();
    final activeDeleted =
        state.selectedNodeId != null &&
        removedIds.contains(state.selectedNodeId);
    final nextSelected = activeDeleted
        ? (remaining.isNotEmpty ? remaining.first.id : null)
        : state.selectedNodeId;
    ref.read(workspaceLatenciesProvider.notifier).removeIds(removedIds);
    _commit(
      state.copyWith(
        nodes: remaining,
        subscriptions: subs,
        selectedNodeId: nextSelected,
        clearSelectedNodeId: nextSelected == null,
      ),
      structural: true,
      autoApply: true,
    );
  }

  void setNodeViewMode(NodeViewMode mode) {
    if (state.nodeViewMode == mode) return;
    _commit(state.copyWith(nodeViewMode: mode));
  }

  void setNodeSortMode(NodeSortMode mode) {
    if (state.nodeSortMode == mode) return;
    _commit(state.copyWith(nodeSortMode: mode));
  }

  void setRegionRouting(RegionRoutingConfig config) {
    _commit(state.copyWith(regionRouting: config), structural: true);
  }

  void setBypassLan(bool enabled) {
    _commit(state.copyWith(bypassLan: enabled), structural: true);
  }

  void upsertRule(FlowRule rule) {
    final stamped = rule.id.isEmpty
        ? rule.copyWith(id: 'rule_$uniqueId')
        : rule;
    final idx = state.rules.indexWhere((r) => r.id == stamped.id);
    final updated = List<FlowRule>.from(state.rules);
    if (idx >= 0) {
      updated[idx] = stamped;
    } else {
      updated.add(stamped);
    }
    _commit(state.copyWith(rules: updated), structural: true);
  }

  void deleteRule(String ruleId) {
    _commit(
      state.copyWith(rules: state.rules.where((r) => r.id != ruleId).toList()),
      structural: true,
    );
  }

  void reorderRules(List<FlowRule> reordered) {
    _commit(state.copyWith(rules: reordered), structural: true);
  }

  void setAppRoutingEnabled(bool enabled) {
    _commit(state.copyWith(appRoutingEnabled: enabled), structural: true);
  }

  void upsertAppEntry(AppRoutingEntry entry) {
    final stamped = entry.id.isEmpty
        ? entry.copyWith(id: 'custom-$uniqueId', isBuiltin: false)
        : entry;
    final idx = state.appEntries.indexWhere((a) => a.id == stamped.id);
    final updated = List<AppRoutingEntry>.from(state.appEntries);
    if (idx >= 0) {
      updated[idx] = stamped;
    } else {
      updated.add(stamped);
    }
    _commit(state.copyWith(appEntries: updated), structural: true);
  }

  void deleteAppEntry(String appId) {
    _commit(
      state.copyWith(
        appEntries: state.appEntries
            .where((a) => a.id != appId || a.isBuiltin)
            .toList(),
      ),
      structural: true,
    );
  }

  void upsertRuleResource(RuleResource resource, {bool triggerApply = false}) {
    final idx = state.ruleResources.indexWhere((r) => r.id == resource.id);
    final updated = List<RuleResource>.from(state.ruleResources);
    if (idx >= 0) {
      updated[idx] = resource;
    } else {
      updated.add(resource);
    }
    _commit(state.copyWith(ruleResources: updated), structural: triggerApply);
  }

  void deleteRuleResource(String resourceId, {bool triggerApply = false}) {
    _commit(
      state.copyWith(
        ruleResources: state.ruleResources
            .where((r) => r.id != resourceId || r.isBuiltin)
            .toList(),
      ),
      structural: triggerApply,
    );
  }

  void setGithubMirror(String mirror) {
    _commit(state.copyWith(githubMirror: mirror.trim()));
  }

  void setRuleResourceAutoUpdateHours(int hours) {
    _commit(state.copyWith(ruleResourceAutoUpdateHours: hours));
  }

  void setSubscriptionSettings({
    SubscriptionProxyPolicy? proxyPolicy,
    String? userAgent,
  }) {
    _commit(
      state.copyWith(
        subscriptionProxyPolicy: proxyPolicy ?? state.subscriptionProxyPolicy,
        subscriptionUserAgent: userAgent ?? state.subscriptionUserAgent,
      ),
    );
  }

  void resetBuiltinResourceMeta(String resourceId) {
    final updated = state.ruleResources.map((r) {
      if (r.id != resourceId) return r;
      return r.copyWith(size: 0, clearDownloadedAt: true, clearLastError: true);
    }).toList();
    _commit(state.copyWith(ruleResources: updated), structural: true);
  }

  void seedDefaultResourcesIfEmpty() {
    if (state.ruleResources.isEmpty) {
      _commit(state.copyWith(ruleResources: defaultBuiltinRuleResources()));
    }
  }

  void replaceState(WorkspaceState next, {bool structural = true}) {
    _commit(next.copyWith(loaded: true), structural: structural);
  }

  void setSavedTestUrls(List<String> urls) {
    final cleaned = <String>[];
    for (final raw in urls) {
      final u = raw.trim();
      if (u.isNotEmpty && !cleaned.contains(u)) cleaned.add(u);
    }
    _commit(state.copyWith(savedTestUrls: cleaned));
  }

  void addSavedTestUrl(String url) {
    final u = url.trim();
    if (u.isEmpty || state.savedTestUrls.contains(u)) return;
    _commit(state.copyWith(savedTestUrls: [...state.savedTestUrls, u]));
  }

  void removeSavedTestUrl(String url) {
    _commit(
      state.copyWith(
        savedTestUrls: state.savedTestUrls.where((u) => u != url).toList(),
      ),
    );
  }
}
