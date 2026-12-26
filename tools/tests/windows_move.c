// Linked into pc_run on Windows (windows.sh pc): when OPENGL32.DLL goes, this takes its place in the
// memory, so that the game's next start gets it in another one. Windows does so now and then. A
// driver that stays loaded still calls the old place, and the game ended there.
#include <windows.h>

static DWORD WINAPI Take(LPVOID unused) {
  for (HMODULE at = NULL, now;; Sleep(1)) {
    if ((now = GetModuleHandleA("OPENGL32.DLL")))
      at = now;
    else if (at && VirtualAlloc(at, 0x10000, MEM_RESERVE, PAGE_NOACCESS))
      return 0;
  }
}

__attribute__((constructor)) static void Start(void) { CreateThread(NULL, 0, Take, NULL, 0, NULL); }
