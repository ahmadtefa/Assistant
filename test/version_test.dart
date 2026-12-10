import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/version.dart';

void main() {
  test('the number the program shows is the number in pubspec', () {
    final List<String> lines = File('pubspec.yaml').readAsLinesSync();
    final String version = lines
        .firstWhere((String l) => l.startsWith('version:'))
        .split(':')[1]
        .trim();
    expect(
      version.split('+').first,
      kayanVersion,
      reason: 'bump both together: pubspec.yaml and lib/app/version.dart',
    );
  });
}
