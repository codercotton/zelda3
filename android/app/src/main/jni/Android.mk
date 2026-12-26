# The game for Android: SDL2, and libmain.so with the game and host.c.
zelda3_jni := $(call my-dir)
zelda3_root := $(zelda3_jni)/../../../../..

include $(zelda3_root)/build/deps/SDL2-2.32.10/Android.mk

LOCAL_PATH := $(zelda3_root)
include $(CLEAR_VARS)
LOCAL_MODULE := main
# Every source of the Makefile but the OpenGL renderer: Android has OpenGL ES only, and the
# SDL renderer draws.
zelda3_src := $(filter-out %/opengl.c %/glsl_shader.c, $(wildcard $(zelda3_root)/src/*.c $(zelda3_root)/snes/*.c))
LOCAL_SRC_FILES := $(patsubst $(zelda3_root)/%, %, $(zelda3_src)) \
	third_party/opus-1.3.1-stripped/opus_decoder_amalgam.c \
	android/app/src/main/jni/host.c
LOCAL_C_INCLUDES := $(zelda3_root)
LOCAL_CFLAGS := -O2 -Werror -DSYSTEM_VOLUME_MIXER_AVAILABLE=0 -DZELDA3_MAIN=zelda3_main
LOCAL_SHARED_LIBRARIES := SDL2
include $(BUILD_SHARED_LIBRARY)
