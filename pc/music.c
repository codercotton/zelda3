#ifdef _WIN32
#include <windows.h>  // before types.h, which has its own WORD and DWORD
#else
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
extern char **environ;
#endif
#include "music.h"
#include <SDL.h>
#include <ctype.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "files.h"
#include "settings.h"
#include "sync.h"
#include "third_party/stb/stb_image.h"

enum {
  kMaxTracks = 200,
  kMaxTrackSize = 256 << 20,
  kCurl_Stopped = -1,
  kCurl_Missing = -2,
  kCurl_CannotWrite = 23,
};
static const char kPart[] = "music-pack.part", kPage[] = "music-page.part";
static const char kNoMusic[] = "This file has no tracks of an MSU-1 music pack. Drop the zip of a pack.";
static const char kDamaged[] = "This zip is not complete. Get it again.";
static const char kCannotWrite[] = "The tracks cannot be written here. Is the disk full?";
static const char kStopped[] = "";

typedef struct Track {
  char name[12];  // as 21.pcm
  bool deflated;
  uint32 crc, packed, size, header;
} Track;

// The thread has all of it until |done|, but not the thread's own field.
static struct {
  SDL_Thread *thread;
  SDL_atomic_t stop, done, size, unpacks;
  char zip[1024];                // the player's own, or nothing: the pack from the web
  char stem[kFiles_FolderSize];  // MSUPath, how the path of each track starts
  const char *problem;
} g;

const char *Music_Page(void) {
  const char *other = SDL_getenv("ZELDA3_MUSIC_PAGE");  // for the checks
  return other ? other : "https://www.mediafire.com/file/9mcvsoalqxloxzf/Link_to_the_Past_Orchestral_2023_by_JUD6MENT.zip/file";
}

// ---- The zip

static uint32 Number(const uint8 *p, int bytes) {
  uint32 n = 0;
  while (bytes--)
    n = n << 8 | p[bytes];
  return n;
}

static bool ReadAt(SDL_RWops *f, uint32 at, void *data, size_t size) {
  return SDL_RWseek(f, at, RW_SEEK_SET) == at && SDL_RWread(f, data, 1, size) == size;
}

// Only the number and the kind come from the zip, never a path. A Mac's zip can also have
// `__MACOSX/._name` for a file.
static bool TrackName(const char *path, char *out, int size) {
  const char *slash = strrchr(path, '/'), *name = slash ? slash + 1 : path, *dash = strrchr(name, '-');
  size_t digits = dash ? strspn(dash + 1, "0123456789") : 0;
  if (*name == '.' || !dash || dash == name || !digits || digits > 4)
    return false;
  const char *kind = dash + 1 + digits;
  bool opus = !SDL_strcasecmp(kind, ".opuz");
  snprintf(out, size, "%d%s", atoi(dash + 1), opus ? ".opuz" : ".pcm");
  return opus || !SDL_strcasecmp(kind, ".pcm");
}

// Reads the list at the end of the zip. Returns how many tracks it has.
static int ReadList(SDL_RWops *f, Track *tracks) {
  int count = 0;
  Sint64 all = f ? SDL_RWsize(f) : 0;
  uint32 tail_size = (uint32)SDL_min(all, 65557);  // the end record and its longest comment
  uint8 *tail = malloc(tail_size + 1), *list = NULL;
  if (all < 22 || all > UINT_MAX || !ReadAt(f, (uint32)all - tail_size, tail, tail_size))
    goto end;
  int at = tail_size - 22;
  while (at >= 0 && memcmp(tail + at, "PK\5\6", 4))
    at--;
  if (at < 0)
    goto end;
  uint32 left = Number(tail + at + 10, 2), size = Number(tail + at + 12, 4), start = Number(tail + at + 16, 4);
  if (size > all || start > all - size || !(list = malloc(size + 1)) || !ReadAt(f, start, list, size))
    goto end;
  for (const uint8 *p = list, *end = list + size; left-- && end - p >= 46; ) {
    uint32 length = Number(p + 28, 2), method = Number(p + 10, 2);
    if (length > end - p - 46)
      break;
    char path[65536];
    memcpy(path, p + 46, length);
    path[length] = 0;
    Track t = { .deflated = method == 8, .crc = Number(p + 16, 4), .packed = Number(p + 20, 4), .size = Number(p + 24, 4), .header = Number(p + 42, 4) };
    bool take = TrackName(path, t.name, sizeof(t.name)) && !(p[8] & 1) && (method == 0 || method == 8) && count < kMaxTracks;
    for (int i = 0; i < count; i++)
      take &= strcmp(tracks[i].name, t.name) != 0;
    if (take)
      tracks[count++] = t;
    uint32 next = 46 + length + Number(p + 30, 2) + Number(p + 32, 2);
    if (next > end - p)
      break;
    p += next;
  }
end:
  free(tail), free(list);
  return count;
}

static const char *WriteTrack(SDL_RWops *f, const Track *t, const char *path) {
  uint8 head[30];
  if (t->size > kMaxTrackSize || t->packed > kMaxTrackSize || !ReadAt(f, t->header, head, sizeof(head)) || memcmp(head, "PK\3\4", 4))
    return kDamaged;
  // stb reads some bytes past the end, where a PNG has its check sum.
  enum { kPast = 8 };
  uint8 *packed = calloc(t->packed + kPast, 1), *data = t->deflated ? malloc(t->size + 1) : packed;
  bool ok = packed && data && ReadAt(f, t->header + 30 + Number(head + 26, 2) + Number(head + 28, 2), packed, t->packed);
  if (ok && t->deflated)
    ok = stbi_zlib_decode_noheader_buffer((char *)data, t->size, (char *)packed, t->packed + kPast) == (int)t->size;
  ok = ok && (t->deflated || t->packed == t->size) && SDL_crc32(0, data, t->size) == t->crc;
  const char *problem = ok ? NULL : kDamaged;
  if (ok) {
    SDL_RWops *out = SDL_RWFromFile(path, "wb");
    ok = out && SDL_RWwrite(out, data, 1, t->size) == t->size;
    if (!out || SDL_RWclose(out) || !ok)
      problem = kCannotWrite;
  }
  if (data != packed)
    free(data);
  free(packed);
  return problem;
}

// All tracks of the zip come, or none.
static const char *Unpack(const char *zip) {
  static Track tracks[kMaxTracks];
  char path[kFiles_FolderSize + 20], part[kFiles_FolderSize + 20];
  SDL_RWops *f = SDL_RWFromFile(zip, "rb");
  int count = ReadList(f, tracks), written = 0;
  const char *problem = count ? NULL : kNoMusic;
  SDL_AtomicSet(&g.unpacks, 1);
  Files_MakeFolders(g.stem);
  while (!problem && written < count) {
    snprintf(part, sizeof(part), "%s%s.new", g.stem, tracks[written].name);
    problem = SDL_AtomicGet(&g.stop) ? kStopped : WriteTrack(f, &tracks[written++], part);
  }
  if (f)
    SDL_RWclose(f);
  for (int i = 0; i < written; i++) {
    snprintf(part, sizeof(part), "%s%s.new", g.stem, tracks[i].name);
    snprintf(path, sizeof(path), "%s%s", g.stem, tracks[i].name);
    if (!problem)
      remove(path);
    if (problem ? remove(part) && false : rename(part, path) != 0)
      problem = kCannotWrite;
  }
  return problem;
}

// ---- The download. The system's own curl gets the files: Windows 10 has it, and so have most
// Linux systems.

// Gets |link| into the file |out|, with one more option. Returns curl's answer: 0 is good.
static int Curl(const char *out, const char *option, const char *value, const char *link) {
  // Never from a page that is safe to a link that is not.
  const char *kinds = strncmp(Music_Page(), "https:", 6) ? "=http,https" : "=https";
  const char *args[] = { "curl", "-q", "-sLg", "--fail", "--proto", kinds, "--proto-redir", kinds, "--connect-timeout", "30",
                         "--speed-limit", "1", "--speed-time", "30", "-o", out, option, value, link, NULL };
  int code = kCurl_Missing;
#ifdef _WIN32
  char program[MAX_PATH], line[4096] = "";
  for (int i = 0; args[i]; i++)  // no argument has a quote
    snprintf(line + strlen(line), sizeof(line) - strlen(line), "\"%s\" ", args[i]);
  GetSystemDirectoryA(program, MAX_PATH - 10);
  strcat(program, "\\curl.exe");
  STARTUPINFOA start = { .cb = sizeof(start) };
  PROCESS_INFORMATION process;
  if (!CreateProcessA(program, line, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &start, &process))
    return code;
  while (WaitForSingleObject(process.hProcess, 50) == WAIT_TIMEOUT)
    if (SDL_AtomicGet(&g.stop))
      TerminateProcess(process.hProcess, 1);
  DWORD answer = 1;
  GetExitCodeProcess(process.hProcess, &answer);
  CloseHandle(process.hThread), CloseHandle(process.hProcess);
  code = answer;
#else
  pid_t pid;
  int answer = 0;
  if (posix_spawnp(&pid, "curl", NULL, NULL, (char **)args, environ))
    return code;
  while (waitpid(pid, &answer, WNOHANG) == 0) {
    if (SDL_AtomicGet(&g.stop))
      kill(pid, SIGKILL);
    SDL_Delay(50);
  }
  code = !WIFEXITED(answer) ? 1 : WEXITSTATUS(answer) == 127 ? kCurl_Missing : WEXITSTATUS(answer);
#endif
  return SDL_AtomicGet(&g.stop) ? kCurl_Stopped : code;
}

// Not with SDL: on Windows it cannot open a file while curl writes it.
static Sint64 Size(const char *path) {
  FILE *f = fopen(path, "rb");
  Sint64 size = f && fseek(f, 0, SEEK_END) == 0 ? ftell(f) : 0;
  if (f)
    fclose(f);
  return size;
}

// The link of the page's button. It is a new one for each visit, and it ends.
static bool FindLink(char *page, char *link, int size) {
  char *id = page ? strstr(page, "id=\"downloadButton\"") : NULL, *tag = id;
  while (tag && tag > page && *tag != '<' && *tag != '>')
    tag--;
  if (!id || strncmp(tag, "<a", 2) || !isspace((uint8)tag[2]))
    return false;
  tag[strcspn(tag, ">")] = 0;
  char *from = strstr(tag, "href=\"");
  int n = from ? (int)strcspn(from += 6, "\"") : 0;
  // It goes to another program, so it has only the signs of a link.
  for (int i = 0; i < n; i++)
    if ((uint8)from[i] > 126 || (!isalnum((uint8)from[i]) && !strchr("-._~:/?#[]@!$&()*+,;=%", from[i])))
      return false;
  snprintf(link, size, "%.*s", n, from);
  return n < size && (!strncmp(link, "https://", 8) || !strncmp(link, "http://", 7));
}

// Goes on with the part of the pack that is here. Returns curl's answer. |problem|: another try cannot help.
static int Fetch(const char **problem) {
  char link[2000], *text;
  int code = Curl(kPage, "--max-filesize", "4000000", Music_Page());
  if (code)
    return code;
  bool found = FindLink(text = SDL_LoadFile(kPage, NULL), link, sizeof(link));
  SDL_free(text);
  if (!found) {
    *problem = "The page of the tracks gives no file now. Try again later.";
    return 1;
  }
  if ((code = Curl(kPage, "--head", "--no-progress-meter", link)))
    return code;
  Sint64 size = 0;
  text = SDL_LoadFile(kPage, NULL);
  for (char *line = text; line; line = strchr(line, '\n'), line += line != NULL)
    if (!SDL_strncasecmp(line, "Content-Length:", 15))
      size = strtoll(line + 15, NULL, 10);
  SDL_free(text);
  if (size <= 0 || size > INT_MAX)
    return 1;
  SDL_AtomicSet(&g.size, (int)size);
  if (Size(kPart) > size)
    remove(kPart);
  // The server gives no date and no tag for the file. Its size is the only thing to compare.
  if (Size(kPart) < size)
    code = Curl(kPart, "-C", "-", link);
  return code ? code : Size(kPart) != size;
}

static const char *Download(void) {
  const char *problem = NULL;
  int code;
  Sint64 before = Size(kPart);
  for (int failures = 0; (code = Fetch(&problem)) != 0; ) {
    if (code == kCurl_Stopped)
      return kStopped;
    if (problem)
      return problem;
    if (code == kCurl_Missing)
      return "The download needs the program curl, which is not here. Get the zip from the page of the tracks (below) and drop it on this window.";
    if (code == kCurl_CannotWrite)
      return kCannotWrite;
    Sint64 now = Size(kPart);
    failures = now > before ? 1 : failures + 1;
    before = now;
    if (failures == 5)
      return "The download stopped. Turn this off and on to go on with it.";
    for (int i = 0; i < 20 && !SDL_AtomicGet(&g.stop); i++)
      SDL_Delay(50);
  }
  problem = Unpack(kPart);
  if (problem != kStopped && problem != kCannotWrite)
    remove(kPart);
  return problem;
}

// ---- The work, on a thread of its own

static int SDLCALL Work(void *unused) {
  g.problem = *g.zip ? Unpack(g.zip) : Download();
  remove(kPage);
  if (*g.zip && !g.problem)
    remove(kPart);
  SDL_AtomicSet(&g.done, 1);
  return 0;
}

static void Start(const char *zip) {
  snprintf(g.zip, sizeof(g.zip), "%s", zip);
  snprintf(g.stem, sizeof(g.stem), "%s", Settings_Get(Settings_Find("Sound", "MSUPath")));
  g.problem = NULL;
  SDL_AtomicSet(&g.stop, 0), SDL_AtomicSet(&g.done, 0), SDL_AtomicSet(&g.size, 0), SDL_AtomicSet(&g.unpacks, 0);
  g.thread = SDL_CreateThread(Work, "music", NULL);
}

// The settings belong to the main thread.
static void TakeResult(void) {
  if (!g.thread || !SDL_AtomicGet(&g.done))
    return;
  SDL_WaitThread(g.thread, NULL);
  g.thread = NULL;
  if (!g.problem)
    Files_FitMusic();
  else if (*g.zip)
    Files_TurnMusic(false);  // else the next start downloads the pack, which the player did not ask for
  if (g.problem == kStopped)
    g.problem = NULL;
}

void Music_Stop(void) {
  SDL_AtomicSet(&g.stop, 1);
  while (TakeResult(), g.thread)
    SDL_Delay(10);
}

bool Music_IsBusy(void) { return g.thread != NULL; }

void Music_Check(void) {
  bool opus;
  TakeResult();
  if (!Files_MusicIsOn())
    Music_Stop(), g.problem = NULL;
  else if (!g.thread && !Files_Tracks(&opus) && !Sync_HasMusic())
    Start("");
}

const char *Music_TakeZip(const char *path) {
  Track *tracks = malloc(kMaxTracks * sizeof(Track));
  SDL_RWops *f = SDL_RWFromFile(path, "rb");
  int count = ReadList(f, tracks);
  free(tracks);
  if (f)
    SDL_RWclose(f);
  if (!count)
    return kNoMusic;
  Music_Stop();
  Files_TurnMusic(true);
  Start(path);
  return "The tracks of this zip come to the music folder now, and Orchestral music is on.";
}

const char *Music_Status(void) {
  static char text[100];
  bool opus;
  TakeResult();
  if (!g.thread)
    return g.problem ? g.problem : Files_MusicIsOn() && !Files_Tracks(&opus) && Sync_HasMusic() ? "The tracks come from the sync folder at the next start." : NULL;
  int size = SDL_AtomicGet(&g.size);
  if (SDL_AtomicGet(&g.unpacks))
    return "Unpacking the tracks...";
  if (!size)
    return "Downloading the tracks...";
  snprintf(text, sizeof(text), "Downloading the tracks: %d%% of %d MB", (int)((Size(kPart) * 100 + size / 2) / size), (size + 500000) / 1000000);
  return text;
}
