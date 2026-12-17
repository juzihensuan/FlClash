const List<String> builtinLatencyTestUrls = [
  'https://www.gstatic.com/generate_204',
  'https://cp.cloudflare.com/generate_204',
  'https://www.google.com/generate_204',
  'https://captive.apple.com/hotspot-detect.html',
  'http://connectivitycheck.gstatic.com/generate_204',
];

bool isValidLatencyTestUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) return false;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return false;
  return uri.host.isNotEmpty;
}

List<String> visibleCustomTestUrls(List<String> saved, String selected) {
  final out = <String>[];
  void addIfCustom(String raw) {
    final u = raw.trim();
    if (u.isEmpty || builtinLatencyTestUrls.contains(u) || out.contains(u)) {
      return;
    }
    out.add(u);
  }

  for (final item in saved) {
    addIfCustom(item);
  }
  addIfCustom(selected);
  return out;
}
