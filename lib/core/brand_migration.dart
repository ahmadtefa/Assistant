import '../app/settings.dart';
import 'models.dart';

/// The name the office is called when nobody chose one.
const String defaultOfficeName = 'سكرتاريا كيان';

/// A name one intermediate build wrote by mistake.
///
/// The brand is Kayan, not Almarwa. An install that ran that build has the
/// wrong name saved, so it is put back to the default here, once.
const List<String> wrongOfficeNames = <String>['سكرتارية المروه'];

/// Puts the office name back where a wrong build changed it.
///
/// Only the wrong default is changed. A name somebody chose himself is left
/// alone, because it is his, not the brand's.
bool repairOfficeName({
  required AppSettings settings,
  required ServerState state,
}) {
  bool changed = false;
  if (wrongOfficeNames.contains(state.secretaryName)) {
    state.secretaryName = defaultOfficeName;
    changed = true;
  }
  if (wrongOfficeNames.contains(settings.name)) {
    settings.name = defaultOfficeName;
    changed = true;
  }
  return changed;
}
