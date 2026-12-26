// Fog of war (key FogOfWar): outdoors, land that Link has not been near is dark. A circle around
// him is clear: Config.fog_tiles tiles, and dark kFog_Edge pixels further out. Walls do not block
// it. Land that was clear once stays clear, per save slot and world (ModernSlot_FogCells), and so
// does land that the player's map knew before the key was on (ModernSlotData.visited).
//
// The PPU darkens the picture itself (its fog fields), so the HUD and text stay as they are. In
// the dark it leaves out the sprites, but not shots, and the lock-on takes nothing there
// (Fog_HidesSprite). Special areas (the Master Sword's grove, Zora's Domain) have no fog.
#include <string.h>
#include "zelda_rtl.h"
#include "variables.h"
#include "features.h"
#include "modern.h"
#include "modern_slot.h"
#include "config.h"
#include "sprite.h"
#include "snes/ppu.h"

enum {
  kFog_Cell = kModernSlot_FogCellSize,
  kFog_Side = kModernSlot_FogSide,
  kFog_Edge = 48,
  kFog_Clear = 256,
  kFog_GridCols = kPpuXPixels / kFog_Cell + 3,
  kFog_GridRows = (224 + 2 * kPpuExtraTopMax) / kFog_Cell + 3,
};

// The clear value (0 dark to kFog_Clear) in the middle of each cell around the view.
static int16 g_fog_grid[kFog_GridRows][kFog_GridCols];
static int g_fog_col, g_fog_row;    // the first cell of the grid
static int g_fog_x, g_fog_y;        // the world place of the SNES screen's pixel (0, 0)

static int Fog_World(void) {
  return overworld_screen_index >> 6 & 1;
}

bool Fog_Active(void) {
  int mod = main_module_index == 14 ? saved_module_for_menu : main_module_index;
  return (enhanced_features1 & kFeatures1_FogOfWar) && !player_is_indoors &&
         BYTE(overworld_screen_index) < 0x80 && (mod == 9 || (mod >= 15 && mod <= 18));
}

// The middle of the clear circle.
static int Fog_LinkX(void) { return link_x_coord + 8; }
static int Fog_LinkY(void) { return link_y_coord + 12; }

int Fog_CellClear(int world, int cx, int cy) {
  // The mean of the cell and its neighbors gives the soft edge. Past the end of the world the
  // last cell goes on.
  int n = 0;
  for (int y = cy - 1; y <= cy + 1; y++) {
    for (int x = cx - 1; x <= cx + 1; x++)
      n += ModernSlot_FogClear(world, IntMin(IntMax(x, 0), kFog_Side - 1), IntMin(IntMax(y, 0), kFog_Side - 1));
  }
  return n * kFog_Clear / 9;
}

// How clear the circle makes a place whose distance from Link squared is |d2|.
static int Fog_CircleClear(int d2) {
  int r0 = g_config.fog_tiles * 16, r1 = r0 + kFog_Edge;
  r0 *= r0, r1 *= r1;
  return d2 <= r0 ? kFog_Clear : d2 >= r1 ? 0 : (r1 - d2) * kFog_Clear / (r1 - r0);
}

// Dark, 0 to 255, from clear: an S curve, so the edge has no line at its start and end.
static uint8 Fog_Dark(int clear) {
  int t = kFog_Clear - clear;
  return IntMin(t * t * (3 * 256 - 2 * t) >> 16, 255);
}

void Fog_AfterFrame(void) {
  if (!Fog_Active() || main_module_index != 9 || submodule_index != 0)
    return;
  // The marks end halfway in the circle's edge: their own soft edge then lies in the circle's.
  int r = g_config.fog_tiles * 16 + kFog_Edge / 2, x = Fog_LinkX(), y = Fog_LinkY();
  for (int cy = IntMax(y - r, 0) / kFog_Cell; cy <= (y + r) / kFog_Cell && cy < kFog_Side; cy++) {
    for (int cx = IntMax(x - r, 0) / kFog_Cell; cx <= (x + r) / kFog_Cell && cx < kFog_Side; cx++) {
      int dx = cx * kFog_Cell + kFog_Cell / 2 - x, dy = cy * kFog_Cell + kFog_Cell / 2 - y;
      if (dx * dx + dy * dy <= r * r)
        ModernSlot_MarkFog(Fog_World(), cx, cy);
    }
  }
}

static int Fog_Blend(int a, int b, int t) {
  return a + ((b - a) * t >> 4);
}

// The clear value at a world place, from the four cells around it.
static int Fog_LandClear(int x, int y) {
  int cx = (x - kFog_Cell / 2) >> 4, cy = (y - kFog_Cell / 2) >> 4, w = Fog_World();
  int tx = (x - kFog_Cell / 2) & 15, ty = (y - kFog_Cell / 2) & 15;
  return Fog_Blend(Fog_Blend(Fog_CellClear(w, cx, cy), Fog_CellClear(w, cx + 1, cy), tx),
                   Fog_Blend(Fog_CellClear(w, cx, cy + 1), Fog_CellClear(w, cx + 1, cy + 1), tx), ty);
}

bool Fog_HidesSprite(int k) {
  if (!Fog_Active() || LockOn_IsShot(k))
    return false;
  int x = Sprite_GetX(k) + 8, y = Sprite_GetY(k) + 8, dx = x - Fog_LinkX(), dy = y - Fog_LinkY();
  return Fog_Dark(IntMax(Fog_CircleClear(dx * dx + dy * dy), Fog_LandClear(x, y))) >= kPpuFogHides;
}

// Line |line| of the SNES screen for the PPU: how dark each pixel is.
static void Fog_Line(int line, uint8 *dark) {
  Ppu *ppu = g_zenv.ppu;
  int left = -ppu->extraLeftRight, right = 256 + ppu->extraLeftRight;
  int y = g_fog_y + line, v = y - kFog_Cell / 2 - g_fog_row * kFog_Cell, dy = y - Fog_LinkY();
  const int16 *up = g_fog_grid[v >> 4], *down = g_fog_grid[(v >> 4) + 1];
  int cells[kFog_GridCols];
  for (int i = 0; i < kFog_GridCols; i++)
    cells[i] = Fog_Blend(up[i], down[i], v & 15);
  for (int sx = left; sx < right; sx++) {
    int x = g_fog_x + sx, u = x - kFog_Cell / 2 - g_fog_col * kFog_Cell, dx = x - Fog_LinkX();
    int clear = Fog_Blend(cells[u >> 4], cells[(u >> 4) + 1], u & 15);
    if (clear < kFog_Clear)
      clear = IntMax(clear, Fog_CircleClear(dx * dx + dy * dy));
    dark[sx + kPpuExtraLeftRight] = Fog_Dark(clear);
  }
}

void Fog_ConfigurePpu(void) {
  Ppu *ppu = g_zenv.ppu;
  ppu->fogLine = NULL;
  // The game over screens show no land, and the game's own map is mode 7.
  if (!Fog_Active() || ppu->mode != 1 || !(TM_copy & 3) || !(ppu->renderFlags & kPpuRenderFlags_NewRenderer))
    return;
  // The PPU's BG2 scroll (with a shake) in the world.
  g_fog_x = BG2HOFS_copy2 + ((int16)((ppu->bgLayer[1].hScroll - BG2HOFS_copy2) << 6) >> 6);
  g_fog_y = BG2VOFS_copy2 + ((int16)((ppu->bgLayer[1].vScroll - BG2VOFS_copy2) << 6) >> 6);
  g_fog_col = (g_fog_x - ppu->extraLeftRight - kFog_Cell / 2) >> 4;
  g_fog_row = (g_fog_y - ppu->extraTop - kFog_Cell / 2) >> 4;
  bool all = true;
  for (int r = 0; r < kFog_GridRows; r++) {
    for (int c = 0; c < kFog_GridCols; c++)
      all &= (g_fog_grid[r][c] = Fog_CellClear(Fog_World(), g_fog_col + c, g_fog_row + r)) == kFog_Clear;
  }
  if (!all)
    ppu->fogLine = Fog_Line;
}
