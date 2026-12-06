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
  Timer? _timer;

  bool get isRunning => _socket != null;

  Future<void> start({InternetAddress? target}) async {
    if (_socket != null) return;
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
    _send(target);
    _timer = Timer.periodic(interval, (_) => _send(target));
  }

  void _send(InternetAddress? target) {
    final RawDatagramSocket? socket = _socket;
    if (socket == null) return;
    final List<int> packet = utf8.encode(jsonEncode(TvScreen.discoverPacket));
    try {
      socket.send(packet, target ?? InternetAddress('255.255.255.255'), port);
    } catch (_) {
      // A network without broadcast still works through the unicast replies.
    }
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

  void stop() {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
  }
}
