import 'package:fl_clash/features/workspace/models/routing_models.dart';

const List<AppRoutingEntry> builtinAppPresets = [
  AppRoutingEntry(
    id: 'youtube',
    name: 'YouTube',
    category: AppCategory.video,
    emoji: '▶️',
    isBuiltin: true,
    geositeTags: ['youtube'],
  ),
  AppRoutingEntry(
    id: 'netflix',
    name: 'Netflix',
    category: AppCategory.video,
    emoji: '🎬',
    isBuiltin: true,
    geositeTags: ['netflix'],
    geoipTags: ['netflix'],
    processNames: ['Netflix', 'Netflix.exe'],
  ),
  AppRoutingEntry(
    id: 'tiktok',
    name: 'TikTok',
    category: AppCategory.video,
    emoji: '🎵',
    isBuiltin: true,
    geositeTags: ['tiktok'],
    processNames: ['TikTok', 'TikTok.exe'],
  ),
  AppRoutingEntry(
    id: 'disney',
    name: 'Disney+',
    category: AppCategory.video,
    emoji: '🏰',
    isBuiltin: true,
    geositeTags: ['disney'],
    processNames: ['Disney+'],
  ),
  AppRoutingEntry(
    id: 'telegram',
    name: 'Telegram',
    category: AppCategory.social,
    emoji: '✈️',
    isBuiltin: true,
    geositeTags: ['telegram'],
    geoipTags: ['telegram'],
    processNames: ['Telegram', 'Telegram.exe', 'Telegram Desktop'],
  ),
  AppRoutingEntry(
    id: 'twitter',
    name: 'Twitter / X',
    category: AppCategory.social,
    emoji: '🐦',
    isBuiltin: true,
    geositeTags: ['twitter'],
    geoipTags: ['twitter'],
    processNames: ['Twitter', 'X', 'Twitter.exe'],
  ),
  AppRoutingEntry(
    id: 'instagram',
    name: 'Instagram',
    category: AppCategory.social,
    emoji: '📷',
    isBuiltin: true,
    geositeTags: ['instagram'],
    processNames: ['Instagram', 'Instagram.exe'],
  ),
  AppRoutingEntry(
    id: 'openai',
    name: 'OpenAI / ChatGPT',
    category: AppCategory.ai,
    emoji: '🤖',
    isBuiltin: true,
    geositeTags: ['openai'],
    processNames: ['ChatGPT', 'ChatGPT.exe'],
  ),
  AppRoutingEntry(
    id: 'anthropic',
    name: 'Claude / Anthropic',
    category: AppCategory.ai,
    emoji: '🧠',
    isBuiltin: true,
    geositeTags: ['anthropic', 'category-ai-!cn'],
    processNames: ['Claude', 'Claude.exe'],
  ),
  AppRoutingEntry(
    id: 'gemini',
    name: 'Google Gemini',
    category: AppCategory.ai,
    emoji: '✨',
    isBuiltin: true,
    geositeTags: ['google'],
  ),
  AppRoutingEntry(
    id: 'github',
    name: 'GitHub',
    category: AppCategory.tools,
    emoji: '🐙',
    isBuiltin: true,
    geositeTags: ['github'],
    processNames: [
      'GitHub Desktop',
      'GitHubDesktop.exe',
      'git',
      'git.exe',
      'GitHub',
    ],
  ),
  AppRoutingEntry(
    id: 'google',
    name: 'Google',
    category: AppCategory.tools,
    emoji: '🔍',
    isBuiltin: true,
    geositeTags: ['google'],
  ),
  AppRoutingEntry(
    id: 'spotify',
    name: 'Spotify',
    category: AppCategory.tools,
    emoji: '🎧',
    isBuiltin: true,
    geositeTags: ['spotify'],
    processNames: ['Spotify', 'Spotify.exe'],
  ),
  AppRoutingEntry(
    id: 'steam',
    name: 'Steam',
    category: AppCategory.game,
    emoji: '🎮',
    isBuiltin: true,
    geositeTags: ['steam'],
    processNames: [
      'Steam',
      'steam.exe',
      'steamwebhelper',
      'steamwebhelper.exe',
      'GameOverlayUI.exe',
      'GameOverlayUI',
      'cs2',
      'cs2.exe',
      'dota2',
      'dota2.exe',
      'TslGame.exe',
      'TslGame',
      'r5apex.exe',
      'r5apex',
      'EscapeFromTarkov.exe',
      'FortniteClient-Win64-Shipping.exe',
      'Hearthstone.exe',
      'Hearthstone',
      'GenshinImpact.exe',
      'YuanShen.exe',
      'StarRail.exe',
      'ZenlessZoneZero.exe',
      'valheim.exe',
      'valheim',
      'RustClient.exe',
      'Palworld-Win64-Shipping.exe',
    ],
  ),
  AppRoutingEntry(
    id: 'epic',
    name: 'Epic Games',
    category: AppCategory.game,
    emoji: '🕹️',
    isBuiltin: true,
    geositeTags: ['epicgames'],
    processNames: [
      'EpicGamesLauncher',
      'EpicGamesLauncher.exe',
      'EpicWebHelper.exe',
      'FortniteClient-Win64-Shipping.exe',
      'UnrealEngineLauncher.exe',
    ],
  ),
  AppRoutingEntry(
    id: 'riot',
    name: 'Riot Games',
    category: AppCategory.game,
    emoji: '⚔️',
    isBuiltin: true,
    geositeTags: ['riot'],
    processNames: [
      'RiotClientServices.exe',
      'RiotClientServices',
      'LeagueClient.exe',
      'LeagueClient',
      'League of Legends.exe',
      'League of Legends',
      'VALORANT-Win64-Shipping.exe',
      'LoR.exe',
    ],
  ),
];

List<AppRoutingEntry> mergeBuiltinAppPresets(List<AppRoutingEntry> existing) {
  final byId = <String, AppRoutingEntry>{
    for (final entry in existing) entry.id: entry,
  };
  final merged = <AppRoutingEntry>[];
  for (final preset in builtinAppPresets) {
    final saved = byId.remove(preset.id);
    if (saved != null) {
      merged.add(
        preset.copyWith(
          enabled: saved.enabled,
          action: saved.action,
          targetNodeId: saved.targetNodeId,
        ),
      );
    } else {
      merged.add(preset);
    }
  }
  for (final custom in existing) {
    if (!custom.isBuiltin && byId.containsKey(custom.id)) {
      merged.add(custom);
    }
  }
  return merged;
}
