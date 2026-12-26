// The music download of Windows and Linux (pc/music.c): a pack from a page and from a zip, with a
// small server in here. It never asks the real page. tools/tests/pc.sh runs it, in a game folder
// with zelda3_assets.dat.
//
// usage: pc_music <folder of music_zips.py> <folder for the picture>
//        pc_music serve <zip> <port>    only the server, slow, for windows_scenes.py
#ifdef _WIN32
#include <winsock2.h>  // before types.h, which has its own WORD and DWORD
#else
#include <arpa/inet.h>
#include <signal.h>
#include <sys/socket.h>
#include <unistd.h>
#define closesocket close
#endif
#include <dirent.h>
#include "tools/main_copy.inc"
#include "pc/files.h"
#include "pc/music.h"
#include "pc/screen.h"
#include "pc/settings.h"
#include "pc/sync.h"

static int g_failed;

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  fflush(stdout);
  g_failed += !ok;
}

int SDLCALL SDL_ShowSimpleMessageBox(Uint32 flags, const char *title, const char *message, SDL_Window *window) { return 0; }

// ---- The server. Each visit of the page has a new link, and the older links end.

static struct {
  int socket, port;
  char *zip;
  size_t size;
  size_t cut;             // the connection breaks at this byte, once
  size_t hold;            // the server sends no more after this byte, and the connection stays
  bool no_button, slow;
  int visits, heads, gets;
  size_t from[8];         // where each GET starts
} s;

static void Send(int c, const char *data, size_t size) {
  for (int n; size && (n = (int)send(c, data, (int)IntMin((int)size, 1 << 16), 0)) > 0; data += n, size -= n)
    if (s.slow)
      SDL_Delay(100);
}

static void Answer(int c) {
  char ask[4096] = "", head[512], text[1024], path[32], *range;
  for (int n = 0, got; !strstr(ask, "\r\n\r\n"); ask[n += got] = 0)
    if ((got = (int)recv(c, ask + n, sizeof(ask) - 1 - n, 0)) <= 0)
      return;
  if (strstr(ask, " /page ")) {
    s.visits++;
    snprintf(text, sizeof(text), "<html><a href=\"http://127.0.0.1:%d/wrong\" id=\"other\">Another</a>\n<a class=\"input\"\n  "
             "href=\"http://127.0.0.1:%d/file-%d\"\n id=\"%s\" rel=\"nofollow\">Download</a></html>", s.port, s.port, s.visits, s.no_button ? "gone" : "downloadButton");
    snprintf(head, sizeof(head), "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n", (int)strlen(text));
    Send(c, head, strlen(head)), Send(c, text, strlen(text));
    return;
  }
  snprintf(path, sizeof(path), " /file-%d ", s.visits);
  if (!strstr(ask, path)) {
    Send(c, "HTTP/1.1 404 Gone\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", 60);
    return;
  }
  size_t from = (range = strstr(ask, "Range: bytes=")) ? strtoul(range + 13, NULL, 10) : 0;
  snprintf(head, sizeof(head), "HTTP/1.1 %s\r\nContent-Length: %d\r\n", range ? "206 Partial Content" : "200 OK", (int)(s.size - from));
  if (range)
    snprintf(head + strlen(head), 200, "Content-Range: bytes %d-%d/%d\r\n", (int)from, (int)s.size - 1, (int)s.size);
  strcat(head, "Connection: close\r\n\r\n");
  Send(c, head, strlen(head));
  if (!strncmp(ask, "HEAD", 4)) {
    s.heads++;
    return;
  }
  s.from[s.gets++ % countof(s.from)] = from;
  size_t end = s.cut ? s.cut : s.hold ? s.hold : s.size;
  s.cut = 0;
  if (end > from)
    Send(c, s.zip + from, end - from);
  if (s.hold)
    recv(c, ask, 1, 0);  // until the player stops
}

static int SDLCALL Serve(void *unused) {
  for (;;) {
    int c = (int)accept(s.socket, NULL, NULL);
    Answer(c);
    closesocket(c);
  }
  return 0;
}

static void StartServer(const char *zip, int port) {
#ifdef _WIN32
  WSADATA data;
  WSAStartup(MAKEWORD(2, 2), &data);
#else
  signal(SIGPIPE, SIG_IGN);
#endif
  struct sockaddr_in at = { .sin_family = AF_INET, .sin_port = htons(port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
  int size = sizeof(at);
  s.zip = SDL_LoadFile(zip, &s.size);
  s.socket = (int)socket(AF_INET, SOCK_STREAM, 0);
  if (!s.zip || bind(s.socket, (struct sockaddr *)&at, sizeof(at)) || listen(s.socket, 8) || getsockname(s.socket, (struct sockaddr *)&at, (void *)&size))
    Die("The server does not start");
  s.port = ntohs(at.sin_port);
  SDL_DetachThread(SDL_CreateThread(Serve, "server", NULL));
}

// ---- What the player has

static bool Same(const char *a, const char *b) {
  size_t n = 0, m = 0;
  void *x = SDL_LoadFile(a, &n), *y = SDL_LoadFile(b, &m);
  bool same = x && y && n == m && !memcmp(x, y, n);
  SDL_free(x), SDL_free(y);
  return same;
}

static int Count(void) {
  bool opus;
  return Files_Tracks(&opus);
}

static const char *g_zips;
static const char *Zip(const char *name) {
  static char path[1024];
  snprintf(path, sizeof(path), "%s/%s", g_zips, name);
  return path;
}

// The five tracks of the pack, and no other file in the folder.
static bool HasPack(void) {
  static const int kNumbers[] = { 1, 2, 3, 7, 21 };
  int files = 0;
  for (int i = 0; i < countof(kNumbers); i++) {
    char mine[64], theirs[64];
    snprintf(mine, sizeof(mine), "msu/alttp_msu-%d.pcm", kNumbers[i]);
    snprintf(theirs, sizeof(theirs), "tracks/alttp_msu-%d.pcm", kNumbers[i]);
    if (!Same(mine, Zip(theirs)))
      return false;
  }
  DIR *dir = opendir("msu");
  for (struct dirent *e; dir && (e = readdir(dir)); )
    files += e->d_name[0] != '.';
  if (dir)
    closedir(dir);
  return files == countof(kNumbers) && !Files_Exist("music-pack.part") && !Files_Exist("music-page.part");
}

static void Clear(const char *folder) {
  char path[400];
  DIR *dir = opendir(folder);
  for (struct dirent *e; dir && (e = readdir(dir)); ) {
    snprintf(path, sizeof(path), "%s/%s", folder, e->d_name);
    remove(path);
  }
  if (dir)
    closedir(dir);
  remove("music-pack.part");
}

static bool Is(const char *key, const char *value) { return !strcmp(Settings_Get(Settings_Find("Sound", key)), value); }
static bool Says(const char *text) {
  const char *status = Music_Status();
  bool same = status && strstr(status, text);
  if (!same)
    printf("        it says: %s\n", status ? status : "nothing");
  return same;
}

// Waits until the work ends. False after 20 seconds.
static bool Ends(void) {
  int i = 0;
  for (; i < 2000 && (Music_Status(), Music_IsBusy()); i++)
    SDL_Delay(10);
  return i < 2000;
}

static void Turn(bool on) { Files_TurnMusic(on), Music_Check(); }

static void Press(SDL_Keycode sym) {
  SDL_Event e = { .key = { .type = SDL_KEYDOWN, .state = SDL_PRESSED, .keysym = { .sym = sym } } };
  PcScreen_Event(&e, 0, 0);
}
static bool On(const char *label) {
  char value[256];
  return !strcmp(PcScreen_Row(value, sizeof(value)), label);
}
static void Go(const char *label) {
  for (int i = 0; i < 100 && !On(label); i++)
    Press(SDLK_DOWN);
  Check(On(label), label);
}
static void Drop(const char *path) {
  SDL_Event e = { .drop = { .type = SDL_DROPFILE, .file = SDL_strdup(path) } };
  PcScreen_Event(&e, 0, 0);
}

static void Picture(const char *path) {
  enum { kWidth = 1592, kHeight = 896 };
  uint32 *px = calloc(kWidth * kHeight, 4);
  DmapCanvas cv = { px, kWidth, kWidth, kHeight, 0, 0, kWidth, kHeight };
  PcScreen_Draw(&cv);
  SDL_Surface *picture = SDL_CreateRGBSurfaceFrom(px, kWidth, kHeight, 32, kWidth * 4, 0xff0000, 0xff00, 0xff, 0);
  SDL_SaveBMP(picture, path);
  SDL_FreeSurface(picture);
  free(px);
}

static char g_opened[256];
// The page of the tracks opens in the browser (tools/tests/pc.sh renames this one).
int SDLCALL SDL_OpenURL(const char *url) {
  snprintf(g_opened, sizeof(g_opened), "%s", url);
  return 0;
}

#undef main
int main(int argc, char **argv) {
  if (argc == 4 && !strcmp(argv[1], "serve")) {
    s.slow = true;
    StartServer(argv[2], atoi(argv[3]));
    for (;;)
      SDL_Delay(1000);
  }
  if (argc != 3)
    return 2;
  g_zips = argv[1];
  SDL_Init(0);
  Settings_Load();
  Settings_WriteFirst();
  ParseConfigFile(NULL);
  LoadAssets();
  ZeldaInitialize();
  ZeldaSetLanguage(NULL);
  StartServer(Zip("pack.zip"), 0);
  char page[64], picture[1024];
  snprintf(page, sizeof(page), "http://127.0.0.1:%d/page", s.port);

  // No page of ours: the player's zip.
  SDL_setenv("ZELDA3_MUSIC_PAGE", "http://127.0.0.1:1/page", 1);
  static const struct { const char *zip, *says; } kBad[] = {
    { "other.zip", "no tracks" }, { "page.zip", "no tracks" }, { "empty.zip", "no tracks" }, { "cut.zip", "no tracks" },
    { "list.zip", "no tracks" }, { "gone.zip", "no tracks" }, { "hole.zip", "not complete" }, { "sizes.zip", "not complete" }, { "byte.zip", "not complete" },
  };
  for (int i = 0; i < countof(kBad); i++) {
    const char *now = Files_Add(Zip(kBad[i].zip));
    bool ended = Ends();
    char name[128];
    snprintf(name, sizeof(name), "%s gives a message, and nothing changes", kBad[i].zip);
    Check(ended && (strstr(now, kBad[i].says) || Says(kBad[i].says)) && Count() == 0 && !Files_MusicIsOn() && !Files_Exist("msu/alttp_msu-1.pcm.new"), name);
  }
  PcScreen_Open();
  Drop(Zip("pack.zip"));
  Check(Ends() && HasPack(), "the tracks of a zip come to the music folder, and nothing else");
  Check(!Files_Exist("../../outside-7.pcm") && Is("EnableMSU", "true") && Is("AudioFreq", "44100") && !Music_Status(), "the music is on");
  Check(Files_Exist(Zip("pack.zip")), "the player's zip stays");
  Clear("msu");
  Files_Add(Zip("opus.zip"));
  Check(Ends() && Count() == 1 && Is("EnableMSU", "opuz") && Is("AudioFreq", "48000"), "a pack of the other form sets its own sample rate");

  // From the page.
  SDL_setenv("ZELDA3_MUSIC_PAGE", page, 1);
  Turn(true);
  Check(!Music_IsBusy() && s.visits == 0, "with tracks here the switch downloads nothing");
  Clear("msu");
  Turn(false);
  Check(!Music_IsBusy() && s.visits == 0, "nor does it when it is off");
  s.cut = s.size / 2;
  Turn(true);
  Check(Ends() && HasPack() && Is("EnableMSU", "true"), "the switch downloads the tracks");
  Check(s.visits == 2 && s.gets == 2 && s.from[0] == 0 && s.from[1] == s.size / 2, "after a lost connection it goes on, with a new link from the page");

  Clear("msu");
  s.hold = s.size / 4;
  Go("Orchestral music");
  Press(SDLK_LEFT), Press(SDLK_RIGHT);
  for (int i = 0; i < 1000 && !(Music_Status() && strstr(Music_Status(), "25%")); i++)
    SDL_Delay(10);
  Check(Music_IsBusy() && Says("Downloading the tracks: 25% of"), "the row says how far it is");
  snprintf(picture, sizeof(picture), "%s/music.bmp", argv[2]);
  Picture(picture);
  Uint32 before = SDL_GetTicks();
  Press(SDLK_LEFT);
  Check(!Music_IsBusy() && SDL_GetTicks() - before < 2000 && !Music_Status() && !Files_MusicIsOn() && Count() == 0, "off stops it at once");
  Turn(true);
  SDL_Delay(300);
  Music_Stop();
  Check(!Music_IsBusy() && Files_MusicIsOn(), "the end of the program stops it too, and the switch stays on");
  s.hold = 0;
  Music_Check();
  bool all = Ends() && HasPack();
  size_t from = s.from[(s.gets - 1) % countof(s.from)];  // curl's last bytes were not on the disk yet
  Check(all && from > s.size / 5 && from <= s.size / 4, "the next start goes on from there");

  Clear("msu");
  s.hold = s.size / 4;
  Turn(true);
  SDL_Delay(300);
  bool busy = Music_IsBusy();
  Drop(Zip("tracks/alttp_msu-2.pcm"));
  s.hold = 0;
  Check(busy && Ends() && Count() == 1 && Files_MusicIsOn(), "a track of the player's own ends the download, and stays alone");
  Turn(false);

  Clear("msu");
  FILE *f = fopen("music-pack.part", "wb");
  for (size_t i = 0; i < s.size + 9; i++)
    fputc(0, f);
  fclose(f);
  Turn(true);
  Check(Ends() && HasPack(), "a part that is longer than the pack does not stay");

  Clear("msu");
  s.no_button = true;
  Turn(false), Turn(true);
  Check(Ends() && Says("gives no file now") && Count() == 0, "a page with no file gives a message");
  s.no_button = false;
  SDL_setenv("ZELDA3_MUSIC_PAGE", "http://127.0.0.1:1/page", 1);
  Turn(false), Turn(true);
  Check(Ends() && Says("The download stopped"), "no connection gives a message");
  Turn(false);
  Check(!Music_Status(), "off takes the message away");

  // The tracks of the sync folder come first.
  SDL_setenv("ZELDA3_MUSIC_PAGE", page, 1);
  Sync_Choose("far", kSync_Newest);
  s.visits = 0;
  Turn(true);
  Check(!Music_IsBusy() && !s.visits && Says("sync folder"), "with tracks in the sync folder it downloads nothing");
  Sync_Choose("", kSync_Newest);

  Go("The orchestral tracks");
  Press(SDLK_RETURN);
  Check(!strcmp(g_opened, page), "a row opens the page of the tracks");
  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  return g_failed != 0;
}
