import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/app/settings.dart';
import 'package:kayan_assistant/core/brand_migration.dart';
import 'package:kayan_assistant/core/models.dart';

/// The office is called Almarwa now. An install that was set up before keeps
/// the old name in its own files, so the upgrade changes it once.
void main() {
  test('an old default name is changed on upgrade', () {
    final AppSettings settings =
        AppSettings(deviceId: 'd1', name: 'سكرتاريا كيان');
    final ServerState state = ServerState(
      serverId: 'srv-1',
      secretaryName: 'سكرتاريا كيان',
    );
    expect(migrateOfficeName(settings: settings, state: state), isTrue);
    expect(state.secretaryName, defaultOfficeName);
    expect(settings.name, defaultOfficeName);
  });

  test('the newer spelling of the old name is changed too', () {
    final AppSettings settings =
        AppSettings(deviceId: 'd1', name: 'سكرتارية كيان');
    final ServerState state =
        ServerState(serverId: 'srv-1', secretaryName: 'سكرتارية كيان');
    expect(migrateOfficeName(settings: settings, state: state), isTrue);
    expect(state.secretaryName, defaultOfficeName);
  });

  test('a name the person chose himself is left alone', () {
    final AppSettings settings = AppSettings(deviceId: 'd1', name: 'منى');
    final ServerState state =
        ServerState(serverId: 'srv-1', secretaryName: 'منى');
    expect(migrateOfficeName(settings: settings, state: state), isFalse);
    expect(state.secretaryName, 'منى');
    expect(settings.name, 'منى');
  });
}
