// What the program needs from the system on Windows and Linux: sockets for the companion API,
// file names with any letter, and a message when it cannot go on. tools/tests/pc.sh runs it, in a
// folder with zelda3.ini and zelda3_assets.dat only.
#define ZELDA3_PC
#include <unistd.h>
#ifdef _WIN32
#include <winsock2.h>
#define close closesocket
#else
#include <arpa/inet.h>
#include <sys/socket.h>
#endif
#include <SDL.h>
#include "src/modern.h"
#include "src/variables.h"
#include "pc/files.h"
#include "pc/settings.h"
#include "pc/sync.h"

static int g_failed;

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  g_failed += !ok;
}

static char g_message[256];
int SDLCALL SDL_ShowSimpleMessageBox(Uint32 flags, const char *title, const char *message, SDL_Window *window) {
  snprintf(g_message, sizeof(g_message), "%s", message);
  return 0;
}

static void EachFrame(void);
#define CompanionApi_Poll() (CompanionApi_Poll(), EachFrame())
#include "tools/main_copy.inc"
#undef CompanionApi_Poll

// ---- The companion API, with a client in the same thread: the API takes it at the next poll.

static int Ask(int port, const char *request) {
  struct sockaddr_in to = { .sin_family = AF_INET, .sin_port = htons(port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
  int fd = (int)socket(AF_INET, SOCK_STREAM, 0);
  if (connect(fd, (struct sockaddr *)&to, sizeof(to)) != 0)
    return close(fd), -1;
  send(fd, request, (int)strlen(request), 0);
  return fd;
}

static uint32 g_longest;

// What the API sends in the next polls.
static const char *Answer(int fd) {
  static char text[16384];
  int n = 0;
  for (int i = 0; i < 10; i++) {
    uint32 start = SDL_GetTicks();
    CompanionApi_Poll();
    g_longest = UintMax(g_longest, SDL_GetTicks() - start);
    SDL_Delay(5);
  }
  struct timeval time = { .tv_usec = 100000 };
  for (fd_set set; n < (int)sizeof(text) - 1; n += (int)recv(fd, text + n, (int)sizeof(text) - 1 - n, 0)) {
    char more;
    FD_ZERO(&set);
    FD_SET(fd, &set);
    if (select(fd + 1, &set, NULL, NULL, &time) != 1 || recv(fd, &more, 1, MSG_PEEK) <= 0)
      break;
  }
  text[n] = 0;
  return text;
}

static void CheckApi(void) {
  enum { kPort = 48173 };
  main_module_index = 9, link_x_coord = 1234, link_y_coord = 2345;
  CompanionApi_Init(kPort);
  int page = Ask(kPort, "GET / HTTP/1.1\r\n\r\n"), state = Ask(kPort, "GET /state HTTP/1.1\r\n\r\n");
  int none = Ask(kPort, "GET /none HTTP/1.1\r\n\r\n"), idle = Ask(kPort, "GET /sta");
  Check(page >= 0 && idle >= 0, "a client on this computer gets a connection");
  Check(strstr(Answer(page), "200 OK") && strstr(Answer(page), "</html>") == NULL, "the live page comes once");
  Check(strstr(Answer(state), "\"link\":{\"x\":1234,\"y\":2345"), "/state tells where Link is");
  Check(strstr(Answer(none), "404 Not Found") != NULL, "an unknown address gets an answer");
  Check(!*Answer(idle), "a request that is not whole gets none");
  int events = Ask(kPort, "GET /events HTTP/1.1\r\n\r\n");
  Check(strstr(Answer(events), "\"x\":1234") && !*Answer(events), "/events tells it once");
  link_x_coord = 1300;
  Check(strstr(Answer(events), "\"x\":1300") != NULL, "and again after a step");
  close(page), close(state), close(none), close(idle), close(events);
  CompanionApi_Shutdown();
  CompanionApi_Init(kPort);
  state = Ask(kPort, "GET /state HTTP/1.1\r\n\r\n");
  Check(strstr(Answer(state), "\"x\":1300") != NULL, "it serves again after a new start of the game");
  close(state);
  CompanionApi_Shutdown();
  Check(Ask(kPort, "") < 0, "and not after the end");
  Check(g_longest < 100, "the game never waits for a client");
}

// ---- The stick. GCC warns about the way that its angle is made (-fno-strict-aliasing in the Makefile).

static void CheckStick(void) {
  static const uint8 kWays[8] = { 0x10, 0x90, 0x80, 0xa0, 0x20, 0x60, 0x40, 0x50 };  // up, right and up, right, ...
  static const short kX[8] = { 0, 23000, 32000, 23000, 0, -23000, -32000, -23000 };
  bool ok = true;
  for (int i = 0; i < 8; i++) {
    HandleGamepadAxisInput(0, SDL_CONTROLLER_AXIS_LEFTX, kX[i]);
    HandleGamepadAxisInput(0, SDL_CONTROLLER_AXIS_LEFTY, -kX[(i + 2) & 7]);
    ok &= g_gamepad_buttons == kWays[i];
  }
  Check(ok, "the stick has 8 directions");
}

// ---- The mouse pointer: none over a full-screen game.

static int g_frames, g_pointer_full, g_pointer_window;

static void EachFrame(void) {
  if (++g_frames == 5) {
    g_pointer_full = SDL_ShowCursor(SDL_QUERY);
    HandleCommand(kKeys_Fullscreen, true);
    g_pointer_window = SDL_ShowCursor(SDL_QUERY);
    SDL_PushEvent(&(SDL_Event) { SDL_QUIT });
  }
}

static void CheckPointer(void) {
  SDL_setenv("SDL_VIDEODRIVER", "dummy", 1);
  Settings_WriteFirst();
  Settings_Set(Settings_Find("Sound", "EnableAudio"), "0");
  Settings_Set(Settings_Find("Graphics", "OutputMethod"), "SDL-Software");
  int result = zelda3_sdl_main(1, (char *[]) { "zelda3", NULL });
  Check(result == 0 && g_pointer_full == SDL_DISABLE, "a game that starts in full screen has no mouse pointer");
  Check(g_pointer_window == SDL_ENABLE, "in a window it has one");
}

// ---- Names of files

static void CheckNames(void) {
  static const char kSave[] = "Zélda ゼルダ/saves/save0.sav";
  FILE *f = fopen("plain.txt", "wb");
  fputs("text", f), fclose(f);
  Check(Files_Copy("plain.txt", kSave) && Files_Exist(kSave), "a folder and a file can have any letters");
  Check(Files_IsFolder("Zélda ゼルダ") && Sync_HasSaves("Zélda ゼルダ"), "the sync folder too");
  Sync_Choose("Zélda ゼルダ", kSync_Newest);
  Check(Sync_Works() && Files_Exist("saves/save0.sav"), "and its save comes");
}

static void AtExit(void) {
  Check(strstr(g_message, "The end") != NULL, "a program that cannot go on tells the player why");
  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  fflush(stdout);
  _exit(g_failed != 0);
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  Settings_Load();
  LoadAssets();
  CheckStick();
  CheckPointer();
  CheckNames();
  CheckApi();
  atexit(AtExit);
  Die("The end");
}
