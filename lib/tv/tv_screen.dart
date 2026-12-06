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
}
