import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_discovery.dart';

void main() {
  group('the address a person types', () {
    test('a plain address uses the screen port', () {
      expect(TvController.parseAddress('192.168.1.20'), (
        ip: '192.168.1.20',
        port: 47800,
      ));
    });

    test('an address with a port keeps that port', () {
      expect(TvController.parseAddress('192.168.1.20:47800'), (
        ip: '192.168.1.20',
        port: 47800,
      ));
    });

    test('a full URL is read the same way', () {
      expect(TvController.parseAddress('http://192.168.1.20:47800/'), (
        ip: '192.168.1.20',
        port: 47800,
      ));
    });

    test('spaces around it do not matter', () {
      expect(TvController.parseAddress('  10.0.0.7  '), (
        ip: '10.0.0.7',
        port: 47800,
      ));
    });

    test('something that is not an address is refused', () {
      expect(TvController.parseAddress(''), isNull);
      expect(TvController.parseAddress('الشاشة'), isNull);
      expect(TvController.parseAddress('192.168.1'), isNull);
      expect(TvController.parseAddress('192.168.1.999'), isNull);
    });
  });

  group('where the search question goes', () {
    test('the broadcast address and this machine are always asked', () {
      final List<String> targets = TvDiscovery.targetsFor(<String>[]);
      expect(targets, contains('255.255.255.255'));
      expect(targets, contains('127.0.0.1'));
    });

    test('every network this machine is on is asked on its own subnet', () {
      final List<String> targets = TvDiscovery.targetsFor(<String>[
        '192.168.1.40',
        '10.20.30.40',
      ]);
      expect(targets, contains('192.168.1.255'));
      expect(targets, contains('10.20.30.255'));
      expect(targets, contains('192.168.1.40'));
    });
  });
}
