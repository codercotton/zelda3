// What the C code of pc/ needs from its program, in the library that the launcher calls.
#include <windows.h>

__attribute__((noreturn)) void Die(const char *error) {
  MessageBoxA(NULL, error, "Zelda3", MB_ICONERROR);
  ExitProcess(1);
}
