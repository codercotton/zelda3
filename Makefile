TARGET_EXEC:=zelda3
SRCS:=$(wildcard src/*.c snes/*.c) third_party/gl_core/gl_core_3_1.c third_party/opus-1.3.1-stripped/opus_decoder_amalgam.c
OBJS=$(SRCS:%.c=%.o)
PYTHON:=/usr/bin/env python3
CFLAGS:=$(if $(CFLAGS),$(CFLAGS),-O2 -Werror) -I .
CFLAGS:=${CFLAGS} $(shell sdl2-config --cflags) -DSYSTEM_VOLUME_MIXER_AVAILABLE=0

# Windows and Linux have the setup and the settings screen in the program (pc/). The Mac has the
# launcher: there `make WITH_PC=1` builds this one, in a copy of the repository, for a look at it.
ifneq ($(filter Windows_NT Linux,$(OS) $(shell uname -s)),)
    WITH_PC:=1
endif
ifdef WITH_PC
    SRCS+=$(wildcard pc/*.c)
    # The game reads its memory as numbers of other sizes. GCC may break that without the flag.
    CFLAGS+=-DZELDA3_PC -DZELDA3_MAIN=zelda3_main -fno-strict-aliasing
endif

ifeq (${OS},Windows_NT)
    WINDRES:=windres
    RES:=zelda3.res
    SDLFLAGS:=-Wl,-Bstatic $(shell sdl2-config --static-libs) -lws2_32
else
    SDLFLAGS:=$(shell sdl2-config --libs) -lm
endif

.PHONY: all clean clean_obj clean_gen

all: $(TARGET_EXEC) zelda3_assets.dat
$(TARGET_EXEC): $(OBJS) $(RES)
	$(CC) $^ -o $@ $(LDFLAGS) $(SDLFLAGS)
%.o : %.c
	$(CC) -c $(CFLAGS) $< -o $@

$(RES): src/platform/win32/zelda3.rc
	@echo "Generating Windows resources"
	@$(WINDRES) $< -O coff -o $@

# The game builds its assets from zelda3.sfc (src/extract.c). The Python tool in assets/
# makes the same file: $(PYTHON) assets/restool.py --extract-from-rom
zelda3_assets.dat: | $(TARGET_EXEC)
	@echo "Extracting game resources"
	./$(TARGET_EXEC) --extract-assets

clean: clean_obj clean_gen
clean_obj:
	@$(RM) $(OBJS) $(TARGET_EXEC)
clean_gen:
	@$(RM) $(RES) zelda3_assets.dat assets/zelda3_assets.dat assets/*.txt tables/*.png assets/sprites/*.png assets/*.yaml
	@rm -rf assets/__pycache__ assets/dungeon assets/img assets/overworld assets/sound
