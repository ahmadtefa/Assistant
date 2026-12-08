import '../app/settings.dart';
import 'models.dart';

/// The name the office is called when nobody chose one.
const String defaultOfficeName = 'سكرتارية المروه';

/// The names the office used to be called, on installs that already exist.
///
/// They stay here on purpose: they are what an old install has saved, and the
/// upgrade has to recognise them to change them.
const List<String> oldOfficeNames = <String>[
  'سكرتاريا كيان',
  'سكرتارية كيان',
];

/// The office changed its name, and an install that already exists still has
/// the old one saved.
///
/// Only the old default is changed. A name somebody chose himself is left
/// alone, because it is his, not the brand's.
bool migrateOfficeName({required AppSettings settings, required ServerState state}) {
  bool changed = false;
  if (oldOfficeNames.contains(state.secretaryName)) {
    state.secretaryName = defaultOfficeName;
    changed = true;
  }
  if (oldOfficeNames.contains(settings.name)) {
    settings.name = defaultOfficeName;
    changed = true;
  }
  return changed;
}
