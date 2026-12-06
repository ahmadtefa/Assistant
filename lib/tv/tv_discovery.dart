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
    this.interval = const Duration(seconds: 2),
  });

  final int port;
  final Duration interval;

  final Map<String, TvScreen> screens = <String, TvScreen>{};

  /// Called whenever the list of screens changes.
  void Function()? onChanged;

  RawDatagramSocket? _socket;
  RawDatagramSocket? _listener;
  Timer? _timer;

  bool get isRunning => _socket != null;

  Future<void> start({InternetAddress? target}) async {
    if (_socket != null) return;
    // The question goes out from a free port, and the answers come back to it.
    final RawDatagramSocket socket =
        await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    socket.listen((RawSocketEvent event) {
      if (event != RawSocketEvent.read) return;
      final Datagram? d = socket.receive();
      if (d == null) return;
      _handle(d.data);
    });
    _socket = socket;

    // The discovery port is opened as well, best effort: a screen that answers
    // to the fixed port instead of to the port it was asked from is heard here.
    // When something else already holds that port (a screen on this very
    // machine, or a second office program), the free port above still works.
    try {
      final RawDatagramSocket listener = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4, port,
          reuseAddress: true);
      listener.broadcastEnabled = true;
      listener.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? d = listener.receive();
        if (d == null) return;
        _handle(d.data);
      });
      _listener = listener;
    } catch (_) {
      _listener = null;
    }

    await _readLocalAddresses();
    _send(target);
    _timer = Timer.periodic(interval, (_) => _send(target));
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
    final Set<String> out = <String>{
      '255.255.255.255',
      '127.0.0.1',
    };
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
    _send(null);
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
    final TvScreen? screen =
        TvScreen.fromAnnounce(Map<String, dynamic>.from(decoded));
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
