import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/ticker_preview.dart';

/// The strip in the manager's preview has to start where the screen starts:
/// at the first letter, whole, and at the edge the words come in from.
void main() {
  double startPhase(double stripWidth, double textWidth) =>
      (textWidth / (stripWidth + textWidth)).clamp(0.0, 0.999);

  test('a short line starts whole at the right edge', () {
    const double strip = 800;
    const double text = 200;
    final double offset = tickerOffset(
      rightToLeft: true,
      stripWidth: strip,
      textWidth: text,
      phase: startPhase(strip, text),
    );
    // The right edge of the words sits on the right edge of the strip, so the
    // first letter of an Arabic line is complete from the first frame.
    expect(offset + text, closeTo(strip, 0.01));
  });

  test('a line longer than the strip still starts at its beginning', () {
    const double strip = 800;
    const double text = 2000;
    final double offset = tickerOffset(
      rightToLeft: true,
      stripWidth: strip,
      textWidth: text,
      phase: startPhase(strip, text),
    );
    expect(offset + text, closeTo(strip, 0.01));
    // Most of a long line hangs off the left, and that is right: the words
    // come in from the right and travel left.
    expect(offset, lessThan(0));
  });

  test('the other direction starts at its own edge', () {
    const double strip = 800;
    const double text = 200;
    final double offset = tickerOffset(
      rightToLeft: false,
      stripWidth: strip,
      textWidth: text,
      phase: startPhase(strip, text),
    );
    expect(offset, closeTo(0, 0.01));
  });

  test('the phase moves on with time and comes back round', () {
    expect(
      tickerPhase(elapsedSeconds: 0, speed: 100, distance: 1000),
      0,
    );
    expect(
      tickerPhase(elapsedSeconds: 5, speed: 100, distance: 1000),
      closeTo(0.5, 1e-9),
    );
    expect(
      tickerPhase(elapsedSeconds: 10, speed: 100, distance: 1000),
      closeTo(0, 1e-9),
    );
    expect(
      tickerPhase(elapsedSeconds: 0, speed: 100, distance: 1000, start: 0.25),
      closeTo(0.25, 1e-9),
    );
  });

  test('a pipe or a line break splits the strip the way the screen does', () {
    expect(tickerSegments('عروض الأسبوع | خصم 20%'), <String>[
      'عروض الأسبوع',
      'خصم 20%',
    ]);
    expect(tickerSegments('سطر أول\nسطر تاني\r\nسطر تالت'), <String>[
      'سطر أول',
      'سطر تاني',
      'سطر تالت',
    ]);
    expect(tickerSegments('  كلام  '), <String>['كلام']);
    expect(tickerSegments('||'), <String>['||']);
  });
}
