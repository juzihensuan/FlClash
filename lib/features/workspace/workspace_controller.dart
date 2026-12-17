import 'dart:async';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/print.dart';
import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/workspace/data/rule_resource_catalog.dart';
import 'package:fl_clash/features/workspace/models/node_models.dart';
import 'package:fl_clash/features/workspace/models/routing_models.dart';
import 'package:fl_clash/features/workspace/services/rule_resource_service.dart';
import 'package:fl_clash/features/workspace/services/subscription_service.dart';
import 'package:fl_clash/features/workspace/services/warp_service.dart';
import 'package:fl_clash/features/workspace/workspace_compiler.dart';
import 'package:fl_clash/features/workspace/workspace_provider.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final workspaceControllerProvider = Provider<WorkspaceController>(
  WorkspaceController.new,
);

class WorkspaceController {
  const WorkspaceController(this.ref);

  final Ref ref;

  Future<void> selectNodeAndSwitch(String nodeId) async {
    final notifier = ref.read(workspaceProvider.notifier);
    notifier.selectNode(nodeId);

    final pending = ref.read(workspacePendingChangesProvider);
    final coreStatus = ref.read(coreStatusProvider);
    if (coreStatus != CoreStatus.connected) return;

    final compiledMap = ref.read(workspaceCompiledNamesProvider);
    final targetName = compiledMap[nodeId];
    if (pending || targetName == null) {
      notifier.applyPendingChanges();
      await ref.read(setupActionProvider.notifier).applyProfile(force: true);
      return;
    }
    try {
      await ref
          .read(coreHandlerProvider)
          .api
          .selectProxy(workspaceProxyGroupName, targetName);
    } catch (error) {
      commonPrint.log(
        'Hot switch node failed, applying config: $error',
        logLevel: LogLevel.warning,
      );
      await ref.read(setupActionProvider.notifier).applyProfile(force: true);
    }
  }

  Future<void> applyPendingNow() async {
    ref.read(workspaceProvider.notifier).applyPendingChanges();
    await ref.read(setupActionProvider.notifier).applyProfile(force: true);
  }

  Future<int> testNodeLatency(String nodeId) async {
    if (ref.read(coreStatusProvider) != CoreStatus.connected) {
      ref.read(workspaceLatenciesProvider.notifier).setDelay(nodeId, -1);
      return -1;
    }
    var compiledName = ref.read(workspaceCompiledNamesProvider)[nodeId];
    if (compiledName == null && ref.read(workspacePendingChangesProvider)) {
      await applyPendingNow();
      compiledName = ref.read(workspaceCompiledNamesProvider)[nodeId];
    }
    if (compiledName == null) {
      ref.read(workspaceLatenciesProvider.notifier).setDelay(nodeId, -1);
      return -1;
    }
    final configuredUrl = ref.read(patchClashConfigProvider).testUrl.trim();
    final testUrl = configuredUrl.isNotEmpty ? configuredUrl : defaultTestUrl;
    final configuredTimeout = ref.read(appSettingProvider).delayTestTimeout;
    final timeout = configuredTimeout > 0 ? configuredTimeout : 8000;
    ref.read(workspaceTestingNodesProvider.notifier).start([nodeId]);
    try {
      final result = await ref
          .read(coreHandlerProvider)
          .api
          .testDelay(compiledName, url: testUrl, timeout: timeout);
      final value = result.value > 0 ? result.value : -1;
      ref.read(workspaceLatenciesProvider.notifier).setDelay(nodeId, value);
      return value;
    } catch (_) {
      ref.read(workspaceLatenciesProvider.notifier).setDelay(nodeId, -1);
      return -1;
    } finally {
      ref.read(workspaceTestingNodesProvider.notifier).finish([nodeId]);
    }
  }

  Future<void> testNodesLatency(List<String> nodeIds) async {
    if (nodeIds.isEmpty) return;
    if (ref.read(workspacePendingChangesProvider)) {
      await applyPendingNow();
    }
    const maxConcurrent = 12;
    final queue = List<String>.from(nodeIds);
    final workers = List.generate(
      queue.length < maxConcurrent ? queue.length : maxConcurrent,
      (_) async {
        while (queue.isNotEmpty) {
          final id = queue.removeAt(0);
          await testNodeLatency(id);
        }
      },
    );
    await Future.wait(workers);
  }

  Future<SubscriptionRefreshResult> refreshSubscription(
    NodeSubscription sub, {
    bool forceFullFetch = false,
  }) async {
    final ws = ref.read(workspaceProvider);
    final isRunning = ref.read(isStartProvider);
    final mixedPort = isRunning
        ? ref.read(patchClashConfigProvider).mixedPort
        : null;
    try {
      final result = await subscriptionService.refresh(
        subscription: sub,
        existingNodes: ws.nodesForSubscription(sub.id),
        globalPolicy: ws.subscriptionProxyPolicy,
        globalUserAgent: ws.subscriptionUserAgent,
        localProxyPort: mixedPort,
        forceFullFetch: forceFullFetch,
      );
      if (result.notModified) {
        ref
            .read(workspaceProvider.notifier)
            .upsertSubscription(result.subscription);
      } else {
        ref
            .read(workspaceProvider.notifier)
            .replaceSubscriptionNodes(
              subscription: result.subscription,
              nodes: result.nodes,
              failedProviders: result.failedProviders,
            );
      }
      return result;
    } catch (error) {
      ref
          .read(workspaceProvider.notifier)
          .upsertSubscription(sub.copyWith(lastError: error.toString()));
      rethrow;
    }
  }

  Future<NodeSubscription> addAndFetchSubscription({
    required String name,
    required String url,
    String? userAgent,
    bool autoUpdate = true,
    bool updateViaProxy = false,
  }) async {
    final sub = NodeSubscription(
      id: 'sub_$uniqueId',
      name: name.trim().isEmpty ? _hostOf(url) : name.trim(),
      url: url.trim(),
      createdAt: DateTime.now().toIso8601String(),
      autoUpdate: autoUpdate,
      userAgent: (userAgent ?? '').trim().isEmpty ? null : userAgent!.trim(),
      updateViaProxy: updateViaProxy,
    );
    ref.read(workspaceProvider.notifier).upsertSubscription(sub);
    final result = await refreshSubscription(sub, forceFullFetch: true);
    return result.subscription;
  }

  Future<ManagedNode> registerWarp({String? licenseKey}) async {
    final node = await warpService.register(licenseKey: licenseKey);
    ref.read(workspaceProvider.notifier).upsertNode(node);
    return node;
  }

  Future<ManagedNode> upgradeWarpLicense(
    ManagedNode warpNode,
    String licenseKey,
  ) async {
    final meta = warpNode.warpMeta;
    if (meta == null) {
      throw StateError('WARP device credentials missing');
    }
    final res = await warpService.applyLicense(
      deviceId: meta.deviceId,
      accessToken: meta.accessToken,
      licenseKey: licenseKey,
    );
    final updated = warpNode.copyWith(
      warpMeta: meta.copyWith(
        licenseKey: res.license,
        accountType: res.isPlus ? 'plus' : meta.accountType,
      ),
    );
    ref.read(workspaceProvider.notifier).upsertNode(updated);
    return updated;
  }

  Future<void> deleteWarpNode(ManagedNode warpNode) async {
    final meta = warpNode.warpMeta;
    if (meta != null &&
        meta.deviceId.isNotEmpty &&
        meta.accessToken.isNotEmpty) {
      unawaited(
        warpService
            .unregister(deviceId: meta.deviceId, accessToken: meta.accessToken)
            .catchError((_) => false),
      );
    }
    ref.read(workspaceProvider.notifier).deleteNodes({warpNode.id});
  }

  Future<RuleResource> downloadRuleResource(RuleResource resource) async {
    final ws = ref.read(workspaceProvider);
    final storage = ref.read(workspaceStorageProvider);
    final dirPath = await storage.ruleResourcesDirPath();
    final isRunning = ref.read(isStartProvider);
    final mixedPort = isRunning
        ? ref.read(patchClashConfigProvider).mixedPort
        : null;
    try {
      final updated = await ruleResourceService.download(
        resource: resource,
        dirPath: dirPath,
        githubMirror: ws.githubMirror,
        localProxyPort: mixedPort,
        onProgress: (p) {
          ref.read(workspaceResourceProgressProvider.notifier).update(p);
        },
      );
      final refs = enumerateResourceRefs(
        updated.id,
        ref.read(workspaceProvider),
      );
      ref
          .read(workspaceProvider.notifier)
          .upsertRuleResource(updated, triggerApply: refs.isNotEmpty);
      return updated;
    } catch (error) {
      ref
          .read(workspaceProvider.notifier)
          .upsertRuleResource(resource.copyWith(lastError: error.toString()));
      rethrow;
    } finally {
      ref.read(workspaceResourceProgressProvider.notifier).clear(resource.id);
    }
  }

  Future<RuleResource> addCustomRuleResource({
    required String url,
    String? customName,
    RuleResourceBehavior? behaviorOverride,
  }) async {
    final meta = deriveResourceMetaFromUrl(url);
    final name = (customName ?? '').trim().isNotEmpty
        ? customName!.trim()
        : meta.name;
    final id = 'res_$uniqueId';
    final ext = switch (meta.format) {
      RuleResourceFormat.mrs => 'mrs',
      RuleResourceFormat.yaml => 'yaml',
      RuleResourceFormat.text => 'txt',
    };
    final resource = RuleResource(
      id: id,
      name: name,
      category: meta.category,
      sourceUrl: url.trim(),
      fileName: '$id.$ext',
      format: meta.format,
      behavior: behaviorOverride ?? meta.behavior,
      isBuiltin: false,
    );
    ref.read(workspaceProvider.notifier).upsertRuleResource(resource);
    return downloadRuleResource(resource);
  }

  Future<void> resetBuiltinRuleResource(RuleResource resource) async {
    final storage = ref.read(workspaceStorageProvider);
    final dirPath = await storage.ruleResourcesDirPath();
    await ruleResourceService.removeFile(resource, dirPath);
    ref.read(workspaceProvider.notifier).resetBuiltinResourceMeta(resource.id);
  }

  Future<void> deleteExternalRuleResource(RuleResource resource) async {
    if (resource.isBuiltin) return;
    final storage = ref.read(workspaceStorageProvider);
    final dirPath = await storage.ruleResourcesDirPath();
    await ruleResourceService.removeFile(resource, dirPath);
    final refs = enumerateResourceRefs(
      resource.id,
      ref.read(workspaceProvider),
    );
    ref
        .read(workspaceProvider.notifier)
        .deleteRuleResource(resource.id, triggerApply: refs.isNotEmpty);
  }

  Future<void> autoUpdateAllIfDue() async {
    final ws = ref.read(workspaceProvider);
    final now = DateTime.now();

    for (final sub in ws.subscriptions) {
      if (!sub.autoUpdate) continue;
      final last = sub.lastUpdated != null
          ? DateTime.tryParse(sub.lastUpdated!)
          : null;
      if (last == null ||
          now.difference(last).inHours >= sub.updateIntervalHours) {
        unawaited(
          refreshSubscription(sub).catchError(
            (_) =>
                SubscriptionRefreshResult(subscription: sub, nodes: const []),
          ),
        );
      }
    }

    if (ws.ruleResourceAutoUpdateHours > 0) {
      for (final res in ws.ruleResources) {
        if (res.downloadedAt == null) continue;
        final last = DateTime.tryParse(res.downloadedAt!);
        if (last == null ||
            now.difference(last).inHours >= ws.ruleResourceAutoUpdateHours) {
          unawaited(downloadRuleResource(res).catchError((_) => res));
        }
      }
    }
  }

  String _hostOf(String url) {
    final uri = Uri.tryParse(url.trim());
    return (uri != null && uri.host.isNotEmpty) ? uri.host : 'Subscription';
  }
}
