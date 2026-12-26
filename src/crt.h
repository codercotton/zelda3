// The CRT filters (crt.c).
#ifndef ZELDA3_CRT_H_
#define ZELDA3_CRT_H_

#include <SDL.h>

enum { kCrt_Off, kCrt_Scanlines, kCrt_Monitor, kCrt_Television, kCrt_Count };

// Draws the part |src| (from the top left corner) of the frame's texture on the whole viewport.
void Crt_Draw(SDL_Renderer *renderer, SDL_Texture *frame, const SDL_Rect *src, int filter);
void Crt_Destroy(void);

#endif  // ZELDA3_CRT_H_
