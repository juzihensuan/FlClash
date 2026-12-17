part of '../action.dart';

typedef BuiltProfile = ({
  String? via,
  String yaml,
  String md5,
  ConfigCounts counts,
  SetupBase? base,
  int ignoredInbounds,
});

class _SetupProfileBuilder {
  _SetupProfileBuilder(this._readRef, CoreController Function() core);

  final Ref Function() _readRef;

  Ref get _ref => _readRef();

  Future<BuiltProfile> build({
    required SetupState setupState,
    required ConfigInputs inputs,
  }) async {
    final defaultUA = globalState.packageInfo.ua;
    final workspace = _ref.read(workspaceProvider);
    final storage = _ref.read(workspaceStorageProvider);
    final ruleResourcesDir = await storage.ruleResourcesDirPath();
    final compiled = compileWorkspaceConfig(
      workspace,
      tailscaleEnabled: inputs.tailscale.enable,
      ruleResourcesDir: ruleResourcesDir,
    );
    _ref
        .read(workspaceCompiledNamesProvider.notifier)
        .setMapping(compiled.nodeIdToCompiledName);

    final rawConfig = Map<String, dynamic>.from(compiled.rawConfig);
    var effectiveOverrides = setupState.overrides;
    if (compiled.extraFakeIpFilters.isNotEmpty) {
      final mergedFilters = {
        ...effectiveOverrides.dns.fakeIpFilter,
        ...compiled.extraFakeIpFilters,
      }.toList();
      rawConfig['dns'] = {
        ...baselineDns.overrideJson(baselineDnsOverrideKeys),
        'fake-ip-filter': mergedFilters,
      };
      if (effectiveOverrides.dnsOverrideKeys.contains(
        DnsOverrideKey.fakeIpFilter,
      )) {
        effectiveOverrides = effectiveOverrides.copyWith(
          dns: effectiveOverrides.dns.copyWith(fakeIpFilter: mergedFilters),
        );
      }
    }

    final directory = await appPath.profilesPath;
    final res = await makeRealProfileTask(
      MakeRealProfileState(
        rules: const [],
        proxyGroups: const [],
        injectedProxyProviders: const {},
        injectedRuleProviders: compiled.ruleProviders,
        profilesPath: directory,
        profileId: setupState.profileId,
        rawConfig: rawConfig,
        realPatchConfig: inputs.patchConfig,
        overrides: effectiveOverrides,
        bypassPrivateRoute: inputs.bypassPrivateRoute,
        appendSystemDns: inputs.appendSystemDns,
        addedRules: const [],
        defaultUA: defaultUA,
        authentication: inputs.authentication.credentials,
        exitTargets: const {},
        outboundNames: null,
        defaultExitTarget: null,
        safeMode: _ref.read(safeModeProvider),
        mitmModules: setupState.mitmModules,
        tailscale: await inputs.tailscale.withDefaultHostname(
          () => _ref.read(tailnetDefaultHostnameProvider.future),
        ),
        keepOverlay: false,
      ),
    );
    return (
      yaml: res.yaml,
      via: res.via,
      md5: res.md5,
      counts: res.counts,
      base: null,
      ignoredInbounds: 0,
    );
  }
}
