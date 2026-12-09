import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/sounds.dart';
import 'package:kayan_assistant/core/models.dart';

ChatMessage _message(String from, String to) => ChatMessage(
  id: 'm-$from-$to',
  conversationId: to == announcementsId
      ? announcementsId
      : conversationIdFor(from, to),
  fromId: from,
  fromName: from,
  text: 'نص',
  at: '2026-12-06T09:00:00',
);

void main() {
  setUp(MessageSound.reset);

  test('the first message of a burst makes the sound', () {
    final DateTime t = DateTime(2026, 12, 6, 9);
    expect(MessageSound.shouldPlay(t), isTrue);
  });

  test('four more messages in the same three seconds stay silent', () {
    final DateTime t = DateTime(2026, 12, 6, 9);
    expect(MessageSound.shouldPlay(t), isTrue);
    expect(
      MessageSound.shouldPlay(t.add(const Duration(milliseconds: 400))),
      isFalse,
    );
    expect(MessageSound.shouldPlay(t.add(const Duration(seconds: 1))), isFalse);
    expect(MessageSound.shouldPlay(t.add(const Duration(seconds: 2))), isFalse);
    expect(
      MessageSound.shouldPlay(t.add(const Duration(milliseconds: 2900))),
      isFalse,
    );
  });

  test('a message after the window makes its own sound', () {
    final DateTime t = DateTime(2026, 12, 6, 9);
    expect(MessageSound.shouldPlay(t), isTrue);
    expect(MessageSound.shouldPlay(t.add(const Duration(seconds: 3))), isTrue);
  });

  // The secretary program relays every message, so the event reaches its own
  // screen. Only a message this device is part of is a message for it.

  test('a message between two managers stays silent on the secretary', () {
    expect(
      MessageSound.shouldRingFor(
        _message('manager-1', 'manager-2'),
        selfId: 'secretary',
      ),
      isFalse,
    );
  });

  test('a message sent to the secretary rings on the secretary', () {
    expect(
      MessageSound.shouldRingFor(
        _message('manager-1', 'secretary'),
        selfId: 'secretary',
      ),
      isTrue,
    );
  });

  test('the secretary does not ring for its own message', () {
    expect(
      MessageSound.shouldRingFor(
        _message('secretary', 'manager-1'),
        selfId: 'secretary',
      ),
      isFalse,
    );
  });

  test('a message in the conversation open on screen stays silent', () {
    final ChatMessage m = _message('manager-1', 'secretary');
    expect(
      MessageSound.shouldRingFor(
        m,
        selfId: 'secretary',
        openConversationId: m.conversationId,
      ),
      isFalse,
    );
  });

  test('a message between two other managers rings on no third manager', () {
    expect(
      MessageSound.shouldRingFor(
        _message('manager-1', 'manager-2'),
        selfId: 'manager-3',
      ),
      isFalse,
    );
  });

  test('a device with no identity yet rings for nothing', () {
    expect(
      MessageSound.shouldRingFor(
        _message('manager-1', 'manager-2'),
        selfId: '',
      ),
      isFalse,
    );
  });

  test('a manager rings for the message that was sent to it', () {
    expect(
      MessageSound.shouldRingFor(
        _message('manager-1', 'manager-2'),
        selfId: 'manager-2',
      ),
      isTrue,
    );
  });

  test('an announcement rings on every device, the secretary included', () {
    expect(
      MessageSound.shouldRingFor(
        _message('manager-1', announcementsId),
        selfId: 'secretary',
      ),
      isTrue,
    );
  });
}
