enum RegionId {
  cn,
  ir,
  ru;

  static RegionId fromJson(String? raw) {
    return RegionId.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => RegionId.cn,
    );
  }

  List<String> get localGeositeTags => switch (this) {
    RegionId.cn => const ['cn'],
    RegionId.ir => const ['category-ir'],
    RegionId.ru => const ['category-ru'],
  };

  List<String> get localGeoipTags => switch (this) {
    RegionId.cn => const ['cn'],
    RegionId.ir => const ['ir'],
    RegionId.ru => const ['ru'],
  };

  List<String> get foreignGeositeTags => switch (this) {
    RegionId.cn => const ['geolocation-!cn'],
    RegionId.ir => const [],
    RegionId.ru => const [],
  };
}

class RegionRoutingConfig {
  const RegionRoutingConfig({
    this.enabled = true,
    this.region = RegionId.cn,
    this.reverse = false,
  });

  final bool enabled;
  final RegionId region;
  final bool reverse;

  Set<String> get baselineResourceTags {
    if (!enabled) return const {};
    return {
      ...region.localGeositeTags.map((t) => 'geosite-$t'),
      ...region.localGeoipTags.map((t) => 'geoip-$t'),
      ...region.foreignGeositeTags.map((t) => 'geosite-$t'),
    };
  }

  RegionRoutingConfig copyWith({
    bool? enabled,
    RegionId? region,
    bool? reverse,
  }) {
    return RegionRoutingConfig(
      enabled: enabled ?? this.enabled,
      region: region ?? this.region,
      reverse: reverse ?? this.reverse,
    );
  }

  Map<String, dynamic> toJson() {
    return {'enabled': enabled, 'region': region.name, 'reverse': reverse};
  }

  factory RegionRoutingConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const RegionRoutingConfig();
    return RegionRoutingConfig(
      enabled: json['enabled'] != false,
      region: RegionId.fromJson(json['region']?.toString()),
      reverse: json['reverse'] == true,
    );
  }
}

enum FlowRuleAction {
  proxy,
  direct,
  block;

  static FlowRuleAction fromJson(String? raw) {
    return FlowRuleAction.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => FlowRuleAction.proxy,
    );
  }
}

enum FlowRuleLogic {
  or,
  and;

  static FlowRuleLogic fromJson(String? raw) {
    return raw == 'and' ? FlowRuleLogic.and : FlowRuleLogic.or;
  }
}

enum FlowConditionType {
  domain,
  domainSuffix,
  domainKeyword,
  domainRegex,
  ipCidr,
  sourceIpCidr,
  port,
  sourcePort,
  processName,
  processPath,
  geosite,
  geoip,
  ruleSet;

  static FlowConditionType fromJson(String? raw) {
    return FlowConditionType.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => FlowConditionType.domainSuffix,
    );
  }

  bool get supportsFakeIpBypass => switch (this) {
    FlowConditionType.domain ||
    FlowConditionType.domainSuffix ||
    FlowConditionType.domainKeyword => true,
    _ => false,
  };
}

class FlowRuleCondition {
  const FlowRuleCondition({required this.type, required this.values});

  final FlowConditionType type;
  final List<String> values;

  FlowRuleCondition copyWith({FlowConditionType? type, List<String>? values}) {
    return FlowRuleCondition(
      type: type ?? this.type,
      values: values ?? List<String>.from(this.values),
    );
  }

  Map<String, dynamic> toJson() {
    return {'type': type.name, 'values': values};
  }

  factory FlowRuleCondition.fromJson(Map<String, dynamic> json) {
    final rawValues = json['values'];
    final values = rawValues is List
        ? rawValues
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : <String>[];
    return FlowRuleCondition(
      type: FlowConditionType.fromJson(json['type']?.toString()),
      values: values,
    );
  }
}

class FlowRule {
  const FlowRule({
    required this.id,
    required this.conditions,
    this.logic = FlowRuleLogic.or,
    this.action = FlowRuleAction.proxy,
    this.targetNodeId,
    this.enabled = true,
    this.bypassFakeIp = false,
    this.remarks = '',
  });

  final String id;
  final List<FlowRuleCondition> conditions;
  final FlowRuleLogic logic;
  final FlowRuleAction action;
  final String? targetNodeId;
  final bool enabled;
  final bool bypassFakeIp;
  final String remarks;

  bool get supportsFakeIpBypass =>
      conditions.any((c) => c.type.supportsFakeIpBypass);

  String get displayTitle {
    final trimmed = remarks.trim();
    if (trimmed.isNotEmpty) return trimmed;
    if (conditions.isEmpty) return id;
    final first = conditions.first;
    final sample = first.values.isEmpty ? '' : first.values.first;
    final suffix = first.values.length > 1
        ? ' +${first.values.length - 1}'
        : '';
    return '${first.type.name}: $sample$suffix';
  }

  FlowRule copyWith({
    String? id,
    List<FlowRuleCondition>? conditions,
    FlowRuleLogic? logic,
    FlowRuleAction? action,
    String? targetNodeId,
    bool clearTargetNodeId = false,
    bool? enabled,
    bool? bypassFakeIp,
    String? remarks,
  }) {
    return FlowRule(
      id: id ?? this.id,
      conditions: conditions ?? this.conditions,
      logic: logic ?? this.logic,
      action: action ?? this.action,
      targetNodeId: clearTargetNodeId
          ? null
          : (targetNodeId ?? this.targetNodeId),
      enabled: enabled ?? this.enabled,
      bypassFakeIp: bypassFakeIp ?? this.bypassFakeIp,
      remarks: remarks ?? this.remarks,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'conditions': conditions.map((c) => c.toJson()).toList(),
      'logic': logic.name,
      'action': action.name,
      if (targetNodeId != null) 'targetNodeId': targetNodeId,
      'enabled': enabled,
      if (bypassFakeIp) 'bypassFakeIp': true,
      if (remarks.isNotEmpty) 'remarks': remarks,
    };
  }

  factory FlowRule.fromJson(Map<String, dynamic> json) {
    final rawConds = json['conditions'];
    final conditions = rawConds is List
        ? rawConds
              .whereType<Map>()
              .map(
                (m) => FlowRuleCondition.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList()
        : <FlowRuleCondition>[];
    return FlowRule(
      id: json['id']?.toString() ?? '',
      conditions: conditions,
      logic: FlowRuleLogic.fromJson(json['logic']?.toString()),
      action: FlowRuleAction.fromJson(json['action']?.toString()),
      targetNodeId: json['targetNodeId']?.toString(),
      enabled: json['enabled'] != false,
      bypassFakeIp: json['bypassFakeIp'] == true,
      remarks: json['remarks']?.toString() ?? '',
    );
  }
}

enum AppCategory {
  video,
  social,
  ai,
  tools,
  game,
  custom;

  static AppCategory fromJson(String? raw) {
    return AppCategory.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AppCategory.custom,
    );
  }
}

class AppRoutingEntry {
  const AppRoutingEntry({
    required this.id,
    required this.name,
    required this.category,
    this.emoji = '📦',
    this.isBuiltin = false,
    this.enabled = true,
    this.action = FlowRuleAction.proxy,
    this.targetNodeId,
    this.processNames = const [],
    this.geositeTags = const [],
    this.geoipTags = const [],
  });

  final String id;
  final String name;
  final AppCategory category;
  final String emoji;
  final bool isBuiltin;
  final bool enabled;
  final FlowRuleAction action;
  final String? targetNodeId;
  final List<String> processNames;
  final List<String> geositeTags;
  final List<String> geoipTags;

  List<String> get resourceTags => [
    ...geositeTags.map((t) => 'geosite-${t.trim().toLowerCase()}'),
    ...geoipTags.map((t) => 'geoip-${t.trim().toLowerCase()}'),
  ];

  AppRoutingEntry copyWith({
    String? id,
    String? name,
    AppCategory? category,
    String? emoji,
    bool? isBuiltin,
    bool? enabled,
    FlowRuleAction? action,
    String? targetNodeId,
    bool clearTargetNodeId = false,
    List<String>? processNames,
    List<String>? geositeTags,
    List<String>? geoipTags,
  }) {
    return AppRoutingEntry(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      emoji: emoji ?? this.emoji,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      enabled: enabled ?? this.enabled,
      action: action ?? this.action,
      targetNodeId: clearTargetNodeId
          ? null
          : (targetNodeId ?? this.targetNodeId),
      processNames: processNames ?? this.processNames,
      geositeTags: geositeTags ?? this.geositeTags,
      geoipTags: geoipTags ?? this.geoipTags,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'category': category.name,
      'emoji': emoji,
      'isBuiltin': isBuiltin,
      'enabled': enabled,
      'action': action.name,
      if (targetNodeId != null) 'targetNodeId': targetNodeId,
      'processNames': processNames,
      'geositeTags': geositeTags,
      'geoipTags': geoipTags,
    };
  }

  factory AppRoutingEntry.fromJson(Map<String, dynamic> json) {
    return AppRoutingEntry(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      category: AppCategory.fromJson(json['category']?.toString()),
      emoji: json['emoji']?.toString() ?? '📦',
      isBuiltin: json['isBuiltin'] == true,
      enabled: json['enabled'] != false,
      action: FlowRuleAction.fromJson(json['action']?.toString()),
      targetNodeId: json['targetNodeId']?.toString(),
      processNames: _stringList(json['processNames']),
      geositeTags: _stringList(json['geositeTags']),
      geoipTags: _stringList(json['geoipTags']),
    );
  }
}

enum RuleResourceCategory {
  geosite,
  geoip,
  geositeLite,
  geoipLite,
  custom;

  static RuleResourceCategory fromJson(String? raw) {
    return RuleResourceCategory.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => RuleResourceCategory.custom,
    );
  }
}

enum RuleResourceFormat {
  mrs,
  yaml,
  text;

  static RuleResourceFormat fromJson(String? raw) {
    return RuleResourceFormat.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => RuleResourceFormat.mrs,
    );
  }
}

enum RuleResourceBehavior {
  domain,
  ipcidr,
  classical;

  static RuleResourceBehavior fromJson(String? raw) {
    return RuleResourceBehavior.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => RuleResourceBehavior.domain,
    );
  }
}

class RuleResource {
  const RuleResource({
    required this.id,
    required this.name,
    required this.category,
    required this.sourceUrl,
    required this.fileName,
    this.format = RuleResourceFormat.mrs,
    this.behavior = RuleResourceBehavior.domain,
    this.isBuiltin = false,
    this.size = 0,
    this.downloadedAt,
    this.lastError,
  });

  final String id;
  final String name;
  final RuleResourceCategory category;
  final String sourceUrl;
  final String fileName;
  final RuleResourceFormat format;
  final RuleResourceBehavior behavior;
  final bool isBuiltin;
  final int size;
  final String? downloadedAt;
  final String? lastError;

  String get normalizedTag =>
      id.startsWith('builtin:') ? id.substring('builtin:'.length) : id;

  RuleResource copyWith({
    String? id,
    String? name,
    RuleResourceCategory? category,
    String? sourceUrl,
    String? fileName,
    RuleResourceFormat? format,
    RuleResourceBehavior? behavior,
    bool? isBuiltin,
    int? size,
    String? downloadedAt,
    bool clearDownloadedAt = false,
    String? lastError,
    bool clearLastError = false,
  }) {
    return RuleResource(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      fileName: fileName ?? this.fileName,
      format: format ?? this.format,
      behavior: behavior ?? this.behavior,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      size: size ?? this.size,
      downloadedAt: clearDownloadedAt
          ? null
          : (downloadedAt ?? this.downloadedAt),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'category': category.name,
      'sourceUrl': sourceUrl,
      'fileName': fileName,
      'format': format.name,
      'behavior': behavior.name,
      'isBuiltin': isBuiltin,
      'size': size,
      if (downloadedAt != null) 'downloadedAt': downloadedAt,
      if (lastError != null) 'lastError': lastError,
    };
  }

  factory RuleResource.fromJson(Map<String, dynamic> json) {
    return RuleResource(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      category: RuleResourceCategory.fromJson(json['category']?.toString()),
      sourceUrl: json['sourceUrl']?.toString() ?? '',
      fileName: json['fileName']?.toString() ?? '',
      format: RuleResourceFormat.fromJson(json['format']?.toString()),
      behavior: RuleResourceBehavior.fromJson(json['behavior']?.toString()),
      isBuiltin: json['isBuiltin'] == true,
      size: json['size'] is int ? json['size'] as int : 0,
      downloadedAt: json['downloadedAt']?.toString(),
      lastError: json['lastError']?.toString(),
    );
  }
}

enum ResourceRefKind { rule, app, system }

class RuleResourceRef {
  const RuleResourceRef({
    required this.kind,
    required this.id,
    required this.label,
  });

  final ResourceRefKind kind;
  final String id;
  final String label;
}

class RuleResourceDownloadProgress {
  const RuleResourceDownloadProgress({
    required this.id,
    required this.received,
    this.total,
    this.done = false,
    this.error,
  });

  final String id;
  final int received;
  final int? total;
  final bool done;
  final String? error;

  double? get fraction {
    final t = total;
    if (t == null || t <= 0) return null;
    return (received / t).clamp(0.0, 1.0);
  }
}

List<String> _stringList(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();
}
