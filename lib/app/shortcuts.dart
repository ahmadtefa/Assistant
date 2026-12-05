import 'dart:convert';
import 'dart:io';

/// Keeps the desktop shortcut honest after the office was renamed.
///
/// The program used to be called something else, and the shortcut on the
/// desktop still points at the old file name. On the first run of a new
/// build, the program removes that shortcut and makes the new one itself,
/// so nobody has to notice and fix it by hand.
class AppShortcuts {
  static Future<void> ensure(String name) async {
    if (!Platform.isWindows) return;
    File? script;
    try {
      final String exe = Platform.resolvedExecutable;
      if (exe.isEmpty) return;
      script = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'kayan_shortcut_${DateTime.now().microsecondsSinceEpoch}.ps1',
      );
      // A byte-order mark, because Windows PowerShell reads a file without
      // one in the machine's own encoding and the Arabic name would break.
      final List<int> bytes = <int>[0xEF, 0xBB, 0xBF];
      bytes.addAll(utf8.encode(_script(name, exe)));
      await script.writeAsBytes(bytes, flush: true);
      await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          script.path,
        ],
        runInShell: true,
      );
    } catch (_) {
      // A locked-down machine may refuse to run PowerShell. The program still
      // works; only the shortcut is left as it was.
    } finally {
      try {
        await script?.delete();
      } catch (_) {}
    }
  }

  static String _script(String name, String exe) {
    String q(String s) => "'${s.replaceAll("'", "''")}'";
    final String dir = File(exe).parent.path;
    return '''
\$ErrorActionPreference = 'SilentlyContinue'
\$exe = ${q(exe)}
\$name = ${q(name)}
\$ws = New-Object -ComObject WScript.Shell
\$places = @(
  [Environment]::GetFolderPath('Desktop'),
  (Join-Path ([Environment]::GetFolderPath('StartMenu')) 'Programs')
)
foreach (\$place in \$places) {
  if (-not (Test-Path \$place)) { continue }
  Get-ChildItem -Path \$place -Filter *.lnk -Recurse | ForEach-Object {
    \$s = \$ws.CreateShortcut(\$_.FullName)
    \$t = \$s.TargetPath
    if (\$t -and ((\$t -like '*Kayan-Secretary.exe') -or (\$t -like '*Kayan-Manager.exe'))) {
      Remove-Item \$_.FullName -Force
    }
  }
}
\$linkPath = Join-Path ([Environment]::GetFolderPath('Desktop')) (\$name + '.lnk')
\$link = \$ws.CreateShortcut(\$linkPath)
\$link.TargetPath = \$exe
\$link.WorkingDirectory = ${q(dir)}
\$link.Save()
''';
  }
}
