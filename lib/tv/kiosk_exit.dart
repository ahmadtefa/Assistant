import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The kiosk exit password belongs to the manager program on the office
/// network, not to the screen. The password is typed here, checked here, and
/// only the command travels to the screen: the screen does what it is told
/// without asking anybody anything.
///
/// What is kept on the device is the fingerprint, never the password itself.

/// The shortest exit password accepted. A single digit would be guessed by
/// anybody standing at the screen.
const int kioskExitMinLength = 4;

String kioskExitFingerprint(String password) {
  return sha256.convert(utf8.encode('kayan-kiosk-exit:$password')).toString();
}

/// True when the typed password is the one this device set.
bool kioskExitMatches(String typed, String? stored) {
  if (stored == null || stored.isEmpty || typed.isEmpty) return false;
  return kioskExitFingerprint(typed) == stored;
}

/// What is wrong with a new exit password, or null when it is usable.
String? kioskExitProblem(String password, String again) {
  if (password.length < kioskExitMinLength) {
    return 'كلمة السر قصيرة. خليها $kioskExitMinLength حروف أو أرقام على '
        'الأقل، وبعدها الحفظ.';
  }
  if (password != again) {
    return 'الكلمتين مش زي بعض. اكتب نفس كلمة السر في الخانتين.';
  }
  return null;
}
