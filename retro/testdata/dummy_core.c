/* Minimal libretro core for loader tests. Compile-time switches:
 *   -DDUMMY_API_VERSION=n        report another API version
 *   -DDUMMY_OMIT_UNSERIALIZE     do not export retro_unserialize
 *   -DDUMMY_OMIT_CONTROLLER_PORT do not export retro_set_controller_port_device
 *   -DDUMMY_LOAD_FAILS           retro_load_game / retro_load_game_special return false
 *   -DDUMMY_SPECIAL_OK           retro_load_game_special succeeds */
#include <string.h>
#include "libretro.h"

#ifndef DUMMY_API_VERSION
#define DUMMY_API_VERSION RETRO_API_VERSION
#endif
#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT __attribute__((visibility("default")))
#endif

/* State the test reads back with dlsym. */
EXPORT int dummy_inited, dummy_deinit_count, dummy_loaded, dummy_frames, dummy_resets;
EXPORT int dummy_pixel_format = -1, dummy_input_sum, dummy_cheat_index = -1;
EXPORT int dummy_unload_count, dummy_special_count, dummy_env_ok, dummy_log_calls;
EXPORT char dummy_option_value[16];

static retro_environment_t env;
static retro_video_refresh_t video;
static retro_audio_sample_t audio;
static retro_audio_sample_batch_t audio_batch;
static retro_input_poll_t poll_input;
static retro_input_state_t input_state;
static unsigned int pixels[4 * 2];

EXPORT unsigned retro_api_version(void) { return DUMMY_API_VERSION; }
EXPORT void retro_init(void) { dummy_inited = 1; }
EXPORT void retro_deinit(void) { dummy_inited = 0; dummy_deinit_count++; }

EXPORT void retro_get_system_info(struct retro_system_info *info)
{
   memset(info, 0, sizeof(*info));
   info->library_name = "Dummy";
   info->library_version = "1.0";
   info->valid_extensions = "bin";
}

EXPORT void retro_get_system_av_info(struct retro_system_av_info *info)
{
   memset(info, 0, sizeof(*info));
   info->geometry.base_width = info->geometry.max_width = 4;
   info->geometry.base_height = info->geometry.max_height = 2;
   info->geometry.aspect_ratio = 2.0f;
   info->timing.fps = 60.0;
   info->timing.sample_rate = 44100.0;
}

EXPORT void retro_set_environment(retro_environment_t cb) { env = cb; }
EXPORT void retro_set_video_refresh(retro_video_refresh_t cb) { video = cb; }
EXPORT void retro_set_audio_sample(retro_audio_sample_t cb) { audio = cb; }
EXPORT void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) { audio_batch = cb; }
EXPORT void retro_set_input_poll(retro_input_poll_t cb) { poll_input = cb; }
EXPORT void retro_set_input_state(retro_input_state_t cb) { input_state = cb; }
#ifndef DUMMY_OMIT_CONTROLLER_PORT
EXPORT void retro_set_controller_port_device(unsigned port, unsigned device) { (void)port; (void)device; }
#endif

EXPORT void retro_reset(void) { dummy_resets++; }

EXPORT void retro_run(void)
{
   int16_t samples[4] = {1, -1, 2, -2};
   unsigned i;
   dummy_frames++;
   poll_input();
   dummy_input_sum += input_state(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_B);
   for (i = 0; i < 8; i++)
      pixels[i] = 0xff000000u | (unsigned)(dummy_frames * 16 + i);
   video(pixels, 4, 2, 4 * sizeof(unsigned int));
   audio(samples[0], samples[1]);
   audio_batch(samples, 2);
}

EXPORT size_t retro_serialize_size(void) { return sizeof(int); }
EXPORT bool retro_serialize(void *data, size_t size)
{
   if (size < sizeof(int)) return false;
   memcpy(data, &dummy_frames, sizeof(int));
   return true;
}
#ifndef DUMMY_OMIT_UNSERIALIZE
EXPORT bool retro_unserialize(const void *data, size_t size)
{
   if (size < sizeof(int)) return false;
   memcpy(&dummy_frames, data, sizeof(int));
   return true;
}
#endif

EXPORT void retro_cheat_reset(void) { dummy_cheat_index = -1; }
EXPORT void retro_cheat_set(unsigned index, bool enabled, const char *code)
{
   if (enabled && code) dummy_cheat_index = (int)index;
}

/* Calls environment commands with real structs so the tests check the callback and struct ABI end to end. */
static void exercise_environment(void)
{
   struct retro_variable defs[2] = {{"opt", "Option; a|b"}, {NULL, NULL}};
   struct retro_variable get = {"opt", NULL};
   struct retro_game_geometry geo = {0};
   struct retro_log_callback log = {0};
   int ok = 0;
   ok += env(RETRO_ENVIRONMENT_SET_VARIABLES, defs) ? 1 : 0;
   if (env(RETRO_ENVIRONMENT_GET_VARIABLE, &get) && get.value) {
      strncpy(dummy_option_value, get.value, sizeof(dummy_option_value) - 1);
      ok += 1;
   }
   geo.base_width = 320; geo.base_height = 240; geo.max_width = 640; geo.max_height = 480; geo.aspect_ratio = 4.0f / 3.0f;
   ok += env(RETRO_ENVIRONMENT_SET_GEOMETRY, &geo) ? 1 : 0;
   if (env(RETRO_ENVIRONMENT_GET_LOG_INTERFACE, &log) && log.log) {
      log.log(RETRO_LOG_INFO, "x=%d\n", 7);
      ok += 1;
   }
   dummy_env_ok = ok;
}

EXPORT bool retro_load_game(const struct retro_game_info *game)
{
   enum retro_pixel_format fmt = RETRO_PIXEL_FORMAT_XRGB8888;
   if (!game || !dummy_inited) return false;
#ifdef DUMMY_LOAD_FAILS
   return false;
#endif
   if (!env(RETRO_ENVIRONMENT_SET_PIXEL_FORMAT, &fmt)) return false;
   dummy_pixel_format = (int)fmt;
   exercise_environment();
   dummy_loaded = 1;
   return true;
}
EXPORT bool retro_load_game_special(unsigned type, const struct retro_game_info *info, size_t num)
{
   (void)type; (void)info;
#if defined(DUMMY_SPECIAL_OK) && !defined(DUMMY_LOAD_FAILS)
   dummy_special_count = (int)num;
   dummy_loaded = 1;
   return true;
#else
   (void)num;
   return false;
#endif
}
EXPORT void retro_unload_game(void) { dummy_loaded = 0; dummy_unload_count++; }
EXPORT unsigned retro_get_region(void) { return RETRO_REGION_NTSC; }
EXPORT void *retro_get_memory_data(unsigned id) { return id == RETRO_MEMORY_SYSTEM_RAM ? (void *)&dummy_frames : NULL; }
EXPORT size_t retro_get_memory_size(unsigned id) { return id == RETRO_MEMORY_SYSTEM_RAM ? sizeof(int) : 0; }
