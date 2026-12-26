// "Zelda3 Launcher.exe" in the download: it starts the launcher, whose many files are in the folder
// launcher. On a Steam Deck, or when the launcher cannot start, it starts the game.
#include <wchar.h>
#include <windows.h>
#include "pc/launcher/console.h"

static HANDLE Start(const wchar_t *folder, const wchar_t *program) {
  wchar_t path[1200];
  STARTUPINFOW info = { sizeof(info) };
  PROCESS_INFORMATION process;
  lstrcpyW(path, folder), lstrcatW(path, program);
  if (!CreateProcessW(path, NULL, NULL, NULL, FALSE, 0, NULL, folder, &info, &process))
    return NULL;
  CloseHandle(process.hThread);
  return process.hProcess;
}

int WINAPI WinMain(HINSTANCE self, HINSTANCE unused, char *args, int show) {
  wchar_t folder[1000];
  GetModuleFileNameW(NULL, folder, ARRAYSIZE(folder));
  *(wcsrchr(folder, L'\\') + 1) = 0;
  HANDLE launcher = Launcher_IsConsole("") ? NULL : Start(folder, L"launcher\\Zelda3Launcher.exe");
  DWORD code = 0;
  // A launcher that cannot run here, for example on an old Windows, ends at once with an error.
  bool runs = launcher && (WaitForSingleObject(launcher, 5000) == WAIT_TIMEOUT || (GetExitCodeProcess(launcher, &code) && !code));
  if (!runs && !Start(folder, L"zelda3.exe"))
    MessageBoxW(NULL, L"zelda3.exe is missing. Copy the whole folder of the download.", L"Zelda3", MB_ICONERROR);
  return 0;
}
