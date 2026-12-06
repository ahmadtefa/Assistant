import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/tv/kiosk_exit.dart';

void main() {
  test('the password is never kept: only its fingerprint is', () {
    const String password = 'kayan-2026';
    final String stored = kioskExitFingerprint(password);
    expect(stored, isNot(contains(password)));
    expect(stored.length, 64);
    expect(kioskExitMatches(password, stored), isTrue);
    expect(kioskExitMatches('kayan-2027', stored), isFalse);
    expect(kioskExitMatches('', stored), isFalse);
    expect(kioskExitMatches(password, null), isFalse);
  });

  test('a new password says what is wrong before it is saved', () {
    expect(kioskExitProblem('123', '123'), contains('قصيرة'));
    expect(kioskExitProblem('1234', '1235'), contains('مش زي بعض'));
    expect(kioskExitProblem('1234', '1234'), isNull);
  });
}
