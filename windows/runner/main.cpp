#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cstdio>
#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Gives this program a console of its own, hidden.
//
// Flutter's window is not a console program, so when the packaged program
// starts its API server with Dart's Process.start, Windows has no console to
// give the child and creates one that is *visible* - a black window appearing
// behind the program, which is exactly what this feature exists to avoid.
// Allocating a hidden console here means every child process has somewhere to
// write and nothing appears on screen.
//
// When the program is started from a terminal (a developer running the exe by
// hand, or `flutter run`), the terminal's console is used instead, so the
// server's output stays where a developer expects to read it.
//
// See dart-lang/sdk#39945 for the behaviour this works around.
void AttachOrCreateConsole() {
  if (::AttachConsole(ATTACH_PARENT_PROCESS)) return;
  if (!::AllocConsole()) return;
  ::ShowWindow(::GetConsoleWindow(), SW_HIDE);

  FILE* stream = nullptr;
  freopen_s(&stream, "CONOUT$", "w", stdout);
  freopen_s(&stream, "CONOUT$", "w", stderr);
  freopen_s(&stream, "CONIN$", "r", stdin);
}

// Ties every process this program starts to its own lifetime.
//
// The API server is a child process. If the program is closed normally, the
// shell stops the server politely (see LocalBackend.shutdown in the client).
// If the program is killed - Task Manager, a crash, a power cut on the machine
// - the child would otherwise keep running and hold the database open. A job
// object with KILL_ON_JOB_CLOSE makes Windows end the whole family when the
// program's last handle closes, and children inherit membership automatically.
//
// Best effort: if the program is already inside a job that forbids nesting,
// the call fails and the polite shutdown path above is still there.
void JoinKillOnCloseJob() {
  HANDLE job = ::CreateJobObjectW(nullptr, nullptr);
  if (job == nullptr) return;

  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  if (!::SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits,
                                 sizeof(limits))) {
    ::CloseHandle(job);
    return;
  }

  if (!::AssignProcessToJobObject(job, ::GetCurrentProcess())) {
    ::CloseHandle(job);
    return;
  }
  // The handle is deliberately left open for the life of the program: closing
  // it is what triggers the kill, and that happens when Windows ends this
  // process.
}


// The folder this program was started from. Everything the program needs sits
// beside it, so a folder that was only half unpacked is caught here instead of
// the program closing without a word.
std::wstring ExeFolder() {
  wchar_t buffer[MAX_PATH] = {};
  const DWORD length = ::GetModuleFileNameW(nullptr, buffer, MAX_PATH);
  if (length == 0 || length == static_cast<DWORD>(MAX_PATH)) return std::wstring();
  const std::wstring path(buffer, length);
  const std::wstring::size_type cut = path.find_last_of(L"\\/");
  if (cut == std::wstring::npos) return std::wstring();
  return path.substr(0, cut);
}

bool FileExists(const std::wstring& path) {
  const DWORD attributes = ::GetFileAttributesW(path.c_str());
  return attributes != INVALID_FILE_ATTRIBUTES &&
         (attributes & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

// Where the startup log goes: beside the program when that folder can be
// written to, otherwise the user's own local app data. A read-only folder such
// as Program Files is normal and must not cost us the log.
std::wstring LogPath(const std::wstring& exe_folder) {
  if (!exe_folder.empty()) {
    const std::wstring beside = exe_folder + L"\\kayan-startup.log";
    HANDLE probe = ::CreateFileW(beside.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ,
                                 nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (probe != INVALID_HANDLE_VALUE) {
      ::CloseHandle(probe);
      return beside;
    }
  }
  wchar_t local[MAX_PATH] = {};
  const DWORD length = ::GetEnvironmentVariableW(L"LOCALAPPDATA", local, MAX_PATH);
  if (length == 0 || length >= static_cast<DWORD>(MAX_PATH)) return std::wstring();
  const std::wstring folder = std::wstring(local) + L"\\KayanAssistant";
  ::CreateDirectoryW(folder.c_str(), nullptr);
  return folder + L"\\startup.log";
}

// The time, so two starts in the same log are told apart.
std::wstring NowText() {
  SYSTEMTIME now;
  ::GetLocalTime(&now);
  wchar_t buffer[80] = {};
  swprintf_s(buffer, L"%04d-%02d-%02d %02d:%02d:%02d", now.wYear, now.wMonth,
             now.wDay, now.wHour, now.wMinute, now.wSecond);
  return std::wstring(buffer);
}

void WriteLog(const std::wstring& path, const std::wstring& text) {
  if (path.empty()) return;
  const std::string line = Utf8FromUtf16(text.c_str()) + "\r\n";
  HANDLE file = ::CreateFileW(path.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ,
                              nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  DWORD written = 0;
  ::WriteFile(file, line.data(), static_cast<DWORD>(line.size()), &written, nullptr);
  ::CloseHandle(file);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // A console for this program and for the processes it starts, without a
  // window: see AttachOrCreateConsole above.
  AttachOrCreateConsole();

  // Any process this program starts ends with it, even if it is killed.
  JoinKillOnCloseJob();

  // From here on every start and every failure leaves a line in the log, so a
  // program that closes on a machine we cannot see still says why.
  const std::wstring exe_folder = ExeFolder();
  const std::wstring log = LogPath(exe_folder);
  WriteLog(log, NowText() + L"  start  " + exe_folder);

  // The program is useless without the files that sit beside it. Checking them
  // here turns a folder that was not fully unpacked into a sentence the person
  // can act on, instead of a window that opens and closes.
  const wchar_t* const required[] = {L"flutter_windows.dll", L"data\\icudtl.dat",
                                     L"data\\app.so"};
  std::wstring missing;
  for (const wchar_t* const name : required) {
    if (!FileExists(exe_folder + L"\\" + name)) {
      if (!missing.empty()) missing += L"\n";
      missing += name;
    }
  }
  if (!missing.empty()) {
    WriteLog(log, NowText() + L"  missing: " + missing);
    const std::wstring message =
        L"الحزمة ناقصة، والبرنامج ما يقدرش يفتح من غيرها.\n\n"
        L"الملفات الناقصة:\n" + missing +
        L"\n\nفك ضغط ملف الـZIP كله في فولدر واحد، وبعدها شغّل البرنامج من "
        L"جوه الفولدر ده. ما تشغّلوش من جوه الـZIP نفسه.";
    ::MessageBoxW(nullptr, message.c_str(), L"كيان - الحزمة ناقصة",
                  MB_OK | MB_ICONERROR);
    return EXIT_FAILURE;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1200, 820);
  if (!window.Create(L"\u0643\u064a\u0627\u0646", origin, size)) {
    WriteLog(log, NowText() + L"  the window could not be created");
    ::MessageBoxW(nullptr,
                  L"البرنامج ما قدرش يفتح النافذة. الملف kayan-startup.log "
                  L"اللي جنب البرنامج فيه سبب المشكلة.",
                  L"كيان", MB_OK | MB_ICONERROR);
    return EXIT_FAILURE;
  }
  WriteLog(log, NowText() + L"  window open");
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  WriteLog(log, NowText() + L"  closed");
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
