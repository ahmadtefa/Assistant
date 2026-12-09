import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/discovery.dart';
import 'package:kayan_assistant/core/protocol.dart';

void main() {
  test(
    'a manager program finds the secretary program with no address typed',
    () async {
      final DiscoveryResponder responder = DiscoveryResponder();
      final bool bound = await responder.start(
        port: 47991,
        info: () => <String, dynamic>{
          'app': Protocol.appId,
          'version': Protocol.version,
          'id': 'srv-test',
          'name': 'السكرتاريا',
          'port': 47821,
          'secretary': 'منى',
          'status': 'available',
        },
      );
      expect(bound, isTrue, reason: 'الردّاد لازم يفتح المنفذ');

      final DiscoveryScanner scanner = DiscoveryScanner();
      final List<DiscoveredServer> found = <DiscoveredServer>[];
      scanner.onFound = found.add;
      await scanner.start(port: 47991, extraHosts: <String>['127.0.0.1']);

      final DateTime end = DateTime.now().add(const Duration(seconds: 8));
      while (found.isEmpty && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      await scanner.stop();
      responder.stop();

      expect(found, isNotEmpty);
      expect(found.first.id, 'srv-test');
      expect(found.first.secretaryName, 'منى');
      expect(found.first.port, 47821);
    },
  );
}
