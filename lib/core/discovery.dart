import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'protocol.dart';

/// A secretary program seen on the local network.
class DiscoveredServer {
  DiscoveredServer({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.secretaryName,
    required this.status,
    this.seenAt,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String secretaryName;
  final String status;
  final DateTime? seenAt;

  factory DiscoveredServer.fromJson(Map<String, dynamic> j, String host) =>
      DiscoveredServer(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? 'سكرتاريا',
        host: host,
        port: (j['port'] as num?)?.toInt() ?? Protocol.tcpPort,
        secretaryName: (j['secretary'] as String?) ?? '',
        status: (j['status'] as String?) ?? 'available',
        seenAt: DateTime.now(),
      );
}

/// Answers the "is a secretary program here?" datagram.
///
/// This is what makes setup zero: the manager program shouts on the local
/// network and the secretary program answers with its address and port.
class DiscoveryResponder {
  RawDatagramSocket? _socket;
  int port = 0;

  Future<bool> start({
    int port = Protocol.udpPort,
    required Map<String, dynamic> Function() info,
  }) async {
    try {
      final RawDatagramSocket s = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      s.broadcastEnabled = true;
      this.port = s.port;
      s.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? dg = s.receive();
        if (dg == null) return;
        final String text = utf8.decode(dg.data, allowMalformed: true).trim();
        if (text != Protocol.discoveryMagic) return;
        try {
          s.send(utf8.encode(jsonEncode(info())), dg.address, dg.port);
        } catch (_) {}
      });
      _socket = s;
      return true;
    } catch (_) {
      _socket = null;
      return false;
    }
  }

  void stop() {
    _socket?.close();
    _socket = null;
  }
}

/// Finds secretary programs on the local network without any address typed in.
///
/// It repeats the search every couple of seconds, so a manager program that
/// starts before the secretary program still finds it moments later.
class DiscoveryScanner {
  RawDatagramSocket? _socket;
  Timer? _timer;
  final List<DiscoveredServer> found = <DiscoveredServer>[];
  void Function(DiscoveredServer)? onFound;

  int get port => _socket?.port ?? 0;

  Future<void> start({
    int port = Protocol.udpPort,
    List<String> extraHosts = const <String>[],
  }) async {
    await stop();
    try {
      final RawDatagramSocket s = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
      );
      s.broadcastEnabled = true;
      s.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? dg = s.receive();
        if (dg == null) return;
        _handleReply(dg);
      });
      _socket = s;
      _targetPort = port;
      _extraHosts = extraHosts;
      _timer = Timer.periodic(
        Protocol.discoveryInterval,
        (_) => broadcastNow(),
      );
      await broadcastNow();
    } catch (_) {
      _socket = null;
    }
  }

  int _targetPort = Protocol.udpPort;
  List<String> _extraHosts = const <String>[];

  void _handleReply(Datagram dg) {
    try {
      final Object? raw = jsonDecode(
        utf8.decode(dg.data, allowMalformed: true),
      );
      if (raw is! Map) return;
      final Map<String, dynamic> j = Map<String, dynamic>.from(raw);
      if (j['app'] != Protocol.appId) return;
      final DiscoveredServer server = DiscoveredServer.fromJson(
        j,
        dg.address.address,
      );
      final int index = found.indexWhere(
        (DiscoveredServer s) => s.id == server.id,
      );
      if (index >= 0) {
        found[index] = server;
      } else {
        found.add(server);
      }
      onFound?.call(server);
    } catch (_) {}
  }

  /// Asks the whole local network, plus this machine, whether a secretary
  /// program is running.
  Future<void> broadcastNow() async {
    final RawDatagramSocket? s = _socket;
    if (s == null) return;
    final List<int> magic = utf8.encode(Protocol.discoveryMagic);
    final Set<String> targets = <String>{
      '255.255.255.255',
      '127.0.0.1',
      ..._extraHosts,
    };
    try {
      for (final NetworkInterface ni in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      )) {
        for (final InternetAddress a in ni.addresses) {
          targets.add(a.address);
          final List<String> parts = a.address.split('.');
          if (parts.length == 4) {
            targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
          }
        }
      }
    } catch (_) {}
    for (final String t in targets) {
      try {
        s.send(magic, InternetAddress(t), _targetPort);
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
  }
}
