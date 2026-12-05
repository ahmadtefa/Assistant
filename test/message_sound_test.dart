import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/sounds.dart';

void main() {
  setUp(MessageSound.reset);

  test('the first message of a burst makes the sound', () {
    final DateTime t = DateTime(2026, 12, 6, 9);
    expect(MessageSound.shouldPlay(t), isTrue);
  });

  test('four more messages in the same three seconds stay silent', () {
    final DateTime t = DateTime(2026, 12, 6, 9);
    expect(MessageSound.shouldPlay(t), isTrue);
    expect(MessageSound.shouldPlay(t.add(const Duration(milliseconds: 400))),
        isFalse);
    expect(MessageSound.shouldPlay(t.add(const Duration(seconds: 1))), isFalse);
    expect(MessageSound.shouldPlay(t.add(const Duration(seconds: 2))), isFalse);
    expect(
        MessageSound.shouldPlay(t.add(const Duration(milliseconds: 2900))),
        isFalse);
  });

  test('a message after the window makes its own sound', () {
    final DateTime t = DateTime(2026, 12, 6, 9);
    expect(MessageSound.shouldPlay(t), isTrue);
    expect(MessageSound.shouldPlay(t.add(const Duration(seconds: 3))), isTrue);
  });
}
