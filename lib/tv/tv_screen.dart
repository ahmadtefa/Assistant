/// Whether this address belongs to the local network only.
///
/// The office programs are internal by design: they reach the private ranges,
/// loopback and link-local addresses, and nothing else. Anything else is
/// refused before a single byte goes out.
bool isLocalNetworkAddress(String ip) {
  final String v = ip.trim().toLowerCase();
  if (v.isEmpty) return false;
  if (v == '::1' || v.startsWith('fe80:')) return true;
  final List<String> parts = v.split('.');
  if (parts.length != 4) return false;
  final List<int?> nums = <int?>[for (final String p in parts) int.tryParse(p)];
  if (nums.any((int? n) => n == null || n < 0 || n > 255)) return false;
  final int a = nums[0]!;
  final int b = nums[1]!;
  if (a == 10 || a == 127) return true;
  if (a == 192 && b == 168) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 169 && b == 254) return true;
  return false;
}

/// One reception screen on the local network.
///
/// The screen is the server: it answers on a fixed TCP port, announces itself
/// on UDP, and asks for a six digit PIN once. Everything the office programs
/// need to know about it lives here.
class TvScreen {
  TvScreen({
    required this.id,
    required this.name,
    required this.ip,
    required this.port,
    this.version = '',
    this.protocol = protocolVersion,
  });

  final String id;
  final String name;
  final String ip;
  final int port;
  final String version;
  final int protocol;

  /// The fixed ports from the screen protocol.
  static const int discoveryPort = 47801;
  static const int screenPort = 47800;
  static const int protocolVersion = 1;

  String get baseUrl => 'http://$ip:$port';

  String get wsUrl => 'ws://$ip:$port/ws';

  /// What a client sends on the discovery port to ask who is out there.
  static Map<String, dynamic> get discoverPacket => <String, dynamic>{
        'kayan': 'tv',
        'v': protocolVersion,
        'type': 'discover',
      };

  /// Reads one announce packet, or null when the packet is something else.
  static TvScreen? fromAnnounce(Map<String, dynamic> j) {
    if (j['kayan'] != 'tv' || j['type'] != 'announce') return null;
    final Object? device = j['device'];
    if (device is! Map) return null;
    final Map<String, dynamic> d = Map<String, dynamic>.from(device);
    final String ip = (d['ip'] as String?) ?? '';
    final int port = (d['port'] as num?)?.toInt() ?? screenPort;
    if (ip.isEmpty || port <= 0) return null;
    // A screen announced from outside the local network is not ours: the
    // office programs never leave the internal network.
    if (!isLocalNetworkAddress(ip)) return null;
    return TvScreen(
      id: (d['id'] as String?) ?? '$ip:$port',
      name: (d['name'] as String?) ?? 'شاشة السكرتيرة',
      ip: ip,
      port: port,
      version: (d['version'] as String?) ?? '',
      protocol: (d['protocol'] as num?)?.toInt() ?? protocolVersion,
    );
  }

  /// A screen on a newer protocol than this program understands cannot be
  /// driven safely, and says so instead of failing silently later.
  bool get canTalk => protocol <= protocolVersion;

  /// Whether this screen is on the local network. The office programs talk to
  /// the office only: no internet, no cloud, ever.
  bool get isLocal => isLocalNetworkAddress(ip);
}
