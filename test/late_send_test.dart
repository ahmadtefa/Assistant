import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/format.dart';
import 'package:kayan_assistant/core/models.dart';

ChatMessage _message({String? queuedAt, required String at}) => ChatMessage(
      id: 'm1',
      conversationId: 'c1',
      fromId: 'dev-1',
      fromName: 'أحمد',
      text: 'حاضر',
      at: at,
      queuedAt: queuedAt,
    );

void main() {
  test('a message that left within half an hour carries no note', () {
    final ChatMessage m = _message(
      queuedAt: '2026-12-06T10:00:00.000',
      at: '2026-12-06T10:20:00.000',
    );
    expect(wasSentLate(m), isFalse);
  });

  test('a message that waited longer than half an hour says it was late', () {
    final ChatMessage m = _message(
      queuedAt: '2026-12-06T10:00:00.000',
      at: '2026-12-06T10:45:00.000',
    );
    expect(wasSentLate(m), isTrue);
  });

  test('a message with no queued time is never called late', () {
    final ChatMessage m = _message(at: '2026-12-06T10:45:00.000');
    expect(wasSentLate(m), isFalse);
  });

  test('the queued time survives being written and read back', () {
    final ChatMessage m = _message(
      queuedAt: '2026-12-06T10:00:00.000',
      at: '2026-12-06T11:30:00.000',
    );
    final ChatMessage back =
        ChatMessage.fromJson(Map<String, dynamic>.from(m.toJson()));
    expect(back.queuedAt, '2026-12-06T10:00:00.000');
    expect(wasSentLate(back), isTrue);
  });
}
