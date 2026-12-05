/// Wire protocol constants shared by the two programs.
///
/// Everything travels as JSON: a full snapshot when a program connects, then
/// small events for every change. The secretary program is the hub: it owns
/// the data and the sockets, and the manager programs are clients.
class Protocol {
  static const String appId = 'kayan.assistant';
  static const int version = 2;

  /// Shown to the user when the two programs are not the same release.
  static const String versionMismatchText =
      'النسخ مختلفة بين الجهازين. نزّل نفس النسخة على الكمبيوتر والموبايل، '
      'وبعدها الاتصال هيرجع لوحده.';

  /// TCP port the secretary program listens on for manager programs.
  static const int tcpPort = 47821;

  /// UDP port used to find the secretary program on the local network.
  static const int udpPort = 47822;

  /// A datagram carrying exactly this text asks "is a secretary program here?".
  static const String discoveryMagic = 'KAYAN_ASSISTANT_DISCOVER_V1';

  /// The secretary is not a manager device, so messages use this id for her.
  static const String secretaryId = 'secretary';

  /// How often a manager program repeats its search on the network.
  static const Duration discoveryInterval = Duration(seconds: 2);

  /// How long a manager program waits before trying to reconnect.
  static const Duration reconnectDelay = Duration(seconds: 2);
}
