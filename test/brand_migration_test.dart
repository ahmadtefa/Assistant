import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/settings.dart';
import 'package:kayan_assistant/core/brand_migration.dart';
import 'package:kayan_assistant/core/models.dart';

/// The brand is Kayan. One intermediate build wrote another name into the
/// office's own files, so that name is put back to the default once.
void main() {
  test('the wrong name left by that build is put back', () {
    final AppSettings settings = AppSettings(
      deviceId: 'd1',
      name: 'سكرتارية المروه',
    );
    final ServerState state = ServerState(
      serverId: 'srv-1',
      secretaryName: 'سكرتارية المروه',
    );
    expect(repairOfficeName(settings: settings, state: state), isTrue);
    expect(state.secretaryName, defaultOfficeName);
    expect(settings.name, defaultOfficeName);
    expect(defaultOfficeName, 'سكرتاريا كيان');
  });

  test('a name the person chose himself is left alone', () {
    final AppSettings settings = AppSettings(deviceId: 'd1', name: 'منى');
    final ServerState state = ServerState(
      serverId: 'srv-1',
      secretaryName: 'منى',
    );
    expect(repairOfficeName(settings: settings, state: state), isFalse);
    expect(state.secretaryName, 'منى');
    expect(settings.name, 'منى');
  });

  test('an office that never had the wrong name is untouched', () {
    final AppSettings settings = AppSettings(
      deviceId: 'd1',
      name: 'سكرتاريا كيان',
    );
    final ServerState state = ServerState(
      serverId: 'srv-1',
      secretaryName: 'سكرتاريا كيان',
    );
    expect(repairOfficeName(settings: settings, state: state), isFalse);
    expect(state.secretaryName, 'سكرتاريا كيان');
  });
}
