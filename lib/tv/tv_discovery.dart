import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'tv_screen.dart';

/// Finds the reception screens on the local network.
///
/// It broadcasts the discovery packet every [interval] and listens for the
/// announce packets the screens send back. Nothing is typed by hand.
class TvDiscovery {
  TvDiscovery({
    this.port = TvScreen.discoveryPort,
    int? listenPort,
    this.interval = const Duration(seconds: 2),
  }) : listenPort = listenPort ?? port;

  /// The port the questions go to: the screen listens on it.
  final int port;

  /// The port this program keeps for itself while it asks. It is the same
  /// number as [port] in the office, because a screen answers to the port it
  /// was asked from, and a screen on another machine holds its own copy of it.
  /// Zero lets the system pick one, which is what a test does when the screen
  /// and the program share a machine.
  final int listenPort;

  final Duration interval;

  final Map<String, TvScreen> screens = <String, TvScreen>{};

  /// Called whenever the list of screens changes.
  void Function()? onChanged;

  /// Called when any packet arrives, so the screen can say what it heard.
  void Function()? onHeard;

  /// How many packets have arrived on the discovery port, and where the last
  /// one came from. This is the line that tells a person whether the network
  /// answers at all, which is the difference between a firewall and a screen
  /// that is not running.
  int received = 0;
  String? lastFrom;
  DateTime? lastAt;

  RawDatagramSocket? _socket;
  RawDatagramSocket? _listener;
  Timer? _timer;

  bool get isRunning => _socket != null;

  Future<void> start({InternetAddress? target}) async {
    if (_socket != null) return;
    // One socket does the asking and the hearing: the question goes out from
    // the discovery port and the answers come back to the same port, which is
    // what a screen answering to the address it was asked from expects.
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        listenPort,
        reuseAddress: true,
      );
    } catch (_) {
      socket = null;
    }
    if (socket != null) {
      _socket = socket;
    } else {
      // Something else holds the discovery port on this machine (a screen, or
      // a second office program). A free port still sends and hears the
      // answers that come back to it, and the fixed port is listened on as
      // well for a screen that answers there.
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      try {
        _listener = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          listenPort,
          reuseAddress: true,
        );
      } catch (_) {
        _listener = null;
      }
    }
    _attach(_socket!);
    final RawDatagramSocket? extra = _listener;
    if (extra != null) _attach(extra);

    await _readLocalAddresses();
    await _burst(target);
    _timer = Timer.periodic(interval, (_) => _send(target));
  }

  /// Listens on one socket. Every packet is read whatever its source: the
  /// screen may answer to this port, to the port the question came from, or to
  /// the whole network, and all three are the same answer.
  void _attach(RawDatagramSocket socket) {
    socket.broadcastEnabled = true;
    socket.listen((RawSocketEvent event) {
      if (event != RawSocketEvent.read) return;
      final Datagram? d = socket.receive();
      if (d == null) return;
      // A question coming back to this socket is this machine hearing itself,
      // not a screen answering. Counting it would make a silent network look
      // like a screen that is there.
      if (_isQuestion(d.data)) return;
      received++;
      lastFrom = d.address.address;
      lastAt = DateTime.now();
      _handle(d.data);
      onHeard?.call();
    });
  }

  /// True when the packet is a discovery question, ours or another program's,
  /// rather than an answer.
  static bool _isQuestion(List<int> data) {
    try {
      final Object? decoded = jsonDecode(utf8.decode(data));
      return decoded is Map && decoded['type'] == 'discover';
    } catch (_) {
      return false;
    }
  }

  /// The first seconds are the ones that matter, and a UDP packet is easily
  /// lost: the question goes out a few times instead of once.
  Future<void> _burst(InternetAddress? target) async {
    _send(target);
    for (final int after in <int>[300, 900, 1800, 3000]) {
      Timer(Duration(milliseconds: after), () => _send(target));
    }
  }

  void _send(InternetAddress? target) {
    final RawDatagramSocket? socket = _socket;
    if (socket == null) return;
    final List<int> packet = utf8.encode(jsonEncode(TvScreen.discoverPacket));
    final Iterable<String> targets = target == null
        ? _targets
        : <String>[target.address];
    for (final String one in targets) {
      try {
        socket.send(packet, InternetAddress(one), port);
      } catch (_) {
        // One address refusing is not the end: the others still go out.
      }
    }
  }

  /// The addresses the question goes to.
  ///
  /// The broadcast address alone is not enough on an office network: Windows
  /// and the access point often drop it, and a network with more than one
  /// subnet only answers on its own. So the question also goes to the broadcast
  /// address of every network this machine is on, and to the machine itself.
  static List<String> targetsFor(List<String> localAddresses) {
    final Set<String> out = <String>{'255.255.255.255', '127.0.0.1'};
    for (final String address in localAddresses) {
      final List<String> parts = address.split('.');
      if (parts.length != 4) continue;
      out.add(address);
      out.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
    }
    return out.toList();
  }

  List<String> _targets = <String>['255.255.255.255', '127.0.0.1'];

  /// Asks the network again right now, for the button on the screen.
  void rescan() {
    _burst(null);
  }

  /// Adds a screen the person typed the address of, so it behaves like one the
  /// network answered for.
  void add(TvScreen screen) {
    screens[screen.id] = screen;
    onChanged?.call();
  }

  void _handle(List<int> data) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(data));
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final TvScreen? screen = TvScreen.fromAnnounce(
      Map<String, dynamic>.from(decoded),
    );
    if (screen == null) return;
    screens[screen.id] = screen;
    onChanged?.call();
  }

  /// Forgets one screen, so a screen that went away leaves the list.
  void forget(String id) {
    if (screens.remove(id) != null) onChanged?.call();
  }

  /// This machine's own addresses, so the question covers every network it is
  /// on and the screen shows the person which address it is talking from.
  Future<void> _readLocalAddresses() async {
    final List<String> addresses = <String>[];
    try {
      for (final NetworkInterface ni in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      )) {
        for (final InternetAddress a in ni.addresses) {
          addresses.add(a.address);
        }
      }
    } catch (_) {}
    _localAddresses = addresses;
    _targets = targetsFor(addresses);
  }

  List<String> _localAddresses = <String>[];

  /// The addresses of this machine on the office network.
  List<String> get localAddresses => _localAddresses;

  void stop() {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
    _listener?.close();
    _listener = null;
  }
}
