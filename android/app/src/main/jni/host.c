// The Android app's half of the game's program. GameActivity.kt has the other half.
// SDL2 runs SDL_main on a thread of its own, so the app's screens run on Android's main
// thread while the game waits for them. ios/Zelda3/main.c is the model.
#include <SDL.h>
#include <jni.h>
#include <stdatomic.h>
#include <stdio.h>
#include <unistd.h>

// The game: src/main.c.
int zelda3_main(int argc, char **argv);
void Zelda3_Autosave(bool load);
bool Zelda3_StartsAgain(void);

// What the main thread tells the game's thread.
static atomic_int g_down, g_pressed;
static atomic_bool g_wants_settings, g_wants_save, g_wants_load;
static _Atomic float g_insets[2];

#define NATIVE(name) JNIEXPORT void JNICALL Java_com_tenneytech_zelda3_GameActivity_##name
#define PAD_NATIVE(name) JNIEXPORT jstring JNICALL Java_com_tenneytech_zelda3_SettingsActivity_##name

// The joypad bits that are down on the on-screen controls.
NATIVE(nativeButtons)(JNIEnv *env, jobject self, jint down) {
  atomic_store(&g_down, down);
  atomic_fetch_or(&g_pressed, down);
}

NATIVE(nativeWantSettings)(JNIEnv *env, jobject self) {
  atomic_store(&g_wants_settings, true);
}

NATIVE(nativeSave)(JNIEnv *env, jobject self) {
  atomic_store(&g_wants_save, true);
}

// A newer save came to the game's folder.
JNIEXPORT void JNICALL Java_com_tenneytech_zelda3_FolderSync_nativeLoad(JNIEnv *env, jobject self) {
  atomic_store(&g_wants_load, true);
}

// The camera's space at the left and the right, in parts of the window's width.
NATIVE(nativeInsets)(JNIEnv *env, jobject self, jfloat left, jfloat right) {
  atomic_store(&g_insets[0], left);
  atomic_store(&g_insets[1], right);
}

// A tap that is shorter than a frame still counts for one frame.
int Host_TouchButtons(void) {
  return atomic_exchange(&g_pressed, 0) | atomic_load(&g_down);
}

// Calls a method of the activity that takes and gives nothing.
static void Call(const char *method) {
  JNIEnv *env = SDL_AndroidGetJNIEnv();
  jobject activity = SDL_AndroidGetActivity();
  jclass type = (*env)->GetObjectClass(env, activity);
  (*env)->CallVoidMethod(env, activity, (*env)->GetMethodID(env, type, method, "()V"));
  (*env)->DeleteLocalRef(env, type);
  (*env)->DeleteLocalRef(env, activity);
}

// Saves, and tells the activity, which syncs the save.
static void Save(void) {
  atomic_store(&g_wants_save, false);
  Zelda3_Autosave(false);
  Call("saved");
}

static void Load(void) {
  if (atomic_exchange(&g_wants_load, false))
    Zelda3_Autosave(true);
}

// The game's loop asks this in each round, also while it stands still.
bool Host_WantsSettings(void) {
  if (atomic_load(&g_wants_save))
    Save();
  Load();
  return atomic_exchange(&g_wants_settings, false);
}

void Host_SideInsets(float insets[2]) {
  for (int i = 0; i < 2; i++)
    insets[i] = atomic_load(&g_insets[i]);
}

void Host_Rumble(float low, float high, double seconds) {
  JNIEnv *env = SDL_AndroidGetJNIEnv();
  jobject activity = SDL_AndroidGetActivity();
  jclass type = (*env)->GetObjectClass(env, activity);
  (*env)->CallVoidMethod(env, activity, (*env)->GetMethodID(env, type, "rumble", "(FFI)V"),
                         low, high, (jint)(seconds * 1000));
  (*env)->DeleteLocalRef(env, type);
  (*env)->DeleteLocalRef(env, activity);
}

// Shows the setup or the settings screen and waits until the player closes it.
static bool ShowScreen(bool setup) {
  JNIEnv *env = SDL_AndroidGetJNIEnv();
  jobject activity = SDL_AndroidGetActivity();
  jclass type = (*env)->GetObjectClass(env, activity);
  bool answer = (*env)->CallBooleanMethod(env, activity, (*env)->GetMethodID(env, type, "showScreen", "(Z)Z"), setup);
  (*env)->DeleteLocalRef(env, type);
  (*env)->DeleteLocalRef(env, activity);
  return answer;
}

// True when the settings file changed. Android can end the app while the screen shows, and the
// game's thread waits then, so the autosave comes first.
bool Host_Settings(void) {
  Save();
  bool changed = ShowScreen(false);
  // The game stood still. Another save now would write over a newer one that came from the folder.
  atomic_store(&g_wants_save, false);
  Load();
  return changed;
}

// The controller button that is down, by its name in [GamepadMap]. "" when none is down, null when
// no controller is connected. The settings screen asks on the main thread while the game waits.
PAD_NATIVE(controllerButton)(JNIEnv *env, jobject self) {
  // In the order of SDL_GameControllerButton.
  static const char *const kNames[] = { "A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3", "Lb", "Rb",
                                        "DpadUp", "DpadDown", "DpadLeft", "DpadRight" };
  const char *name = NULL;
  SDL_GameControllerUpdate();
  for (int i = 0; i < SDL_NumJoysticks(); i++) {
    // The game opens a new controller in its loop, which stands still now.
    SDL_GameController *pad = SDL_GameControllerFromInstanceID(SDL_JoystickGetDeviceInstanceID(i));
    if (!pad && !(pad = SDL_GameControllerOpen(i)))
      continue;
    name = "";
    for (int b = 0; b < SDL_arraysize(kNames) && !*name; b++)
      if (SDL_GameControllerGetButton(pad, b))
        name = kNames[b];
    // The game takes a trigger as a button from this point on (HandleGamepadAxisInput in src/main.c).
    if (!*name && SDL_GameControllerGetAxis(pad, SDL_CONTROLLER_AXIS_TRIGGERLEFT) >= 16000)
      name = "L2";
    if (!*name && SDL_GameControllerGetAxis(pad, SDL_CONTROLLER_AXIS_TRIGGERRIGHT) >= 16000)
      name = "R2";
    if (*name)
      break;
  }
  return name ? (*env)->NewStringUTF(env, name) : NULL;
}

// The first controller's name, or null. It starts with "N:" when the controller has Nintendo's
// letters (A at the right and X at the top), and with "X:" when it does not.
PAD_NATIVE(controllerName)(JNIEnv *env, jobject self) {
  SDL_GameControllerUpdate();  // the game's loop stands still, so SDL2 looks for controllers here only
  for (int i = 0; i < SDL_NumJoysticks(); i++) {
    if (!SDL_IsGameController(i))
      continue;
    SDL_GameControllerType type = SDL_GameControllerTypeForIndex(i);
    bool nintendo = type == SDL_CONTROLLER_TYPE_NINTENDO_SWITCH_PRO || type == SDL_CONTROLLER_TYPE_NINTENDO_SWITCH_JOYCON_PAIR;
    const char *name = SDL_GameControllerNameForIndex(i);
    char text[128];
    SDL_snprintf(text, sizeof(text), "%c:%s", nintendo ? 'N' : 'X', name ? name : "Controller");
    return (*env)->NewStringUTF(env, text);
  }
  return NULL;
}

// SDL2 calls this on the game's thread before it stops the thread: the app leaves the screen.
static int SDLCALL OnEvent(void *data, SDL_Event *event) {
  if (event->type == SDL_APP_WILLENTERBACKGROUND)
    Save();
  return 0;
}

int SDL_main(int argc, char **argv) {
  // The game reads and writes its files in the current folder. Android drops what a program
  // prints, so that goes in a file.
  if (chdir(SDL_AndroidGetInternalStoragePath()) == 0 && freopen("log.txt", "w", stderr)) {
    setvbuf(stderr, NULL, _IOLBF, 0);
    dup2(fileno(stderr), fileno(stdout));
    setvbuf(stdout, NULL, _IOLBF, 0);
  }
  int result = 0;
  if (access("zelda3_assets.dat", R_OK) == 0 || access("zelda3.sfc", R_OK) == 0 || ShowScreen(true)) {
    char *args[] = { argv[0], NULL };
    Call("syncFirst");
    // The settings screen ends the game to start it again with the new settings.
    do {
      // SDL_Quit clears both. [GamepadMap] names a button by its place, as ios/Zelda3/main.c says.
      SDL_SetHint(SDL_HINT_GAMECONTROLLER_USE_BUTTON_LABELS, "0");
      SDL_AddEventWatch(OnEvent, NULL);
      result = zelda3_main(1, args);
    } while (Zelda3_StartsAgain());
  }
  // Android keeps the process, with the game's old state in it. The next start needs a new one.
  fflush(NULL);
  _exit(result);
}
