class ParsedWgQuick {
  const ParsedWgQuick({required this.name, required this.config});

  final String name;
  final Map<String, dynamic> config;
}

({String host, int port})? _parseEndpoint(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  String host;
  String portStr;
  if (s.startsWith('[')) {
    final close = s.indexOf(']');
    if (close < 0) return null;
    host = s.substring(1, close);
    final rest = s.substring(close + 1);
    if (!rest.startsWith(':')) return null;
    portStr = rest.substring(1);
  } else {
    final idx = s.lastIndexOf(':');
    if (idx <= 0) return null;
    host = s.substring(0, idx);
    portStr = s.substring(idx + 1);
  }
  final port = int.tryParse(portStr.trim());
  if (host.isEmpty || port == null || port <= 0 || port > 65535) return null;
  return (host: host, port: port);
}

List<String> _splitCsv(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  return raw
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

String _stripCidr(String addr) {
  final slash = addr.indexOf('/');
  return slash > 0 ? addr.substring(0, slash).trim() : addr.trim();
}

ParsedWgQuick? parseWgQuickConf(String raw, {String? fallbackName}) {
  if (!raw.contains('[Interface]') && !raw.contains('[interface]')) {
    return null;
  }
  var section = '';
  final iface = <String, String>{};
  final peer = <String, String>{};

  for (final lineRaw in raw.split(RegExp(r'\r?\n'))) {
    final line = lineRaw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
    final secMatch = RegExp(r'^\[(\w+)\]$').firstMatch(line);
    if (secMatch != null) {
      section = secMatch.group(1)!.toLowerCase();
      continue;
    }
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim().toLowerCase();
    final val = line.substring(eq + 1).trim();
    if (section == 'interface') {
      iface.putIfAbsent(key, () => val);
    } else if (section == 'peer') {
      peer.putIfAbsent(key, () => val);
    }
  }

  final privateKey = iface['privatekey'];
  final peerPublicKey = peer['publickey'];
  final endpointRaw = peer['endpoint'];
  final addresses = _splitCsv(iface['address']);
  if (privateKey == null ||
      peerPublicKey == null ||
      endpointRaw == null ||
      addresses.isEmpty) {
    return null;
  }
  final ep = _parseEndpoint(endpointRaw);
  if (ep == null) return null;

  String? ipv4;
  String? ipv6;
  for (final addr in addresses) {
    final clean = _stripCidr(addr);
    if (clean.contains(':')) {
      ipv6 ??= clean;
    } else if (clean.isNotEmpty) {
      ipv4 ??= clean;
    }
  }

  final name = (fallbackName != null && fallbackName.trim().isNotEmpty)
      ? fallbackName.trim()
      : 'WireGuard ${ep.host}';

  final config = <String, dynamic>{
    'name': name,
    'type': 'wireguard',
    'server': ep.host,
    'port': ep.port,
    'private-key': privateKey,
    'public-key': peerPublicKey,
    'ip': ?ipv4,
    'ipv6': ?ipv6,
    if (peer['presharedkey'] != null && peer['presharedkey']!.isNotEmpty)
      'pre-shared-key': peer['presharedkey'],
    'udp': true,
    'remote-dns-resolve': true,
  };

  final mtu = int.tryParse(iface['mtu'] ?? '');
  if (mtu != null && mtu > 0) {
    config['mtu'] = mtu;
  }
  final reserved = _splitCsv(
    iface['reserved'],
  ).map(int.tryParse).whereType<int>().toList();
  if (reserved.length == 3) {
    config['reserved'] = reserved;
  }

  return ParsedWgQuick(name: name, config: config);
}
