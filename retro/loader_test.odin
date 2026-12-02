package retro

import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:testing"

@(test)
load_missing_library :: proc(t: ^testing.T) {
	core, err := load_core("/nonexistent/libnope_core.so")
	testing.expect_value(t, err, Load_Error.Library_Not_Found)
	testing.expect(t, core.__handle == nil)
}

@(test)
unload_zero_core_is_safe :: proc(t: ^testing.T) {
	core: Core
	unload_core(&core)
	unload_core(&core)
}

Frame_Log :: struct {
	frames, polls, audio_samples, batch_frames: int,
	last_w, last_h:                            c.uint,
	last_pixel:                                u32,
	pixel_format:                              c.int,
}

@(private = "file")
log_: Frame_Log

@(private = "file")
env_cb :: proc "c" (cmd: c.uint, data: rawptr) -> bool {
	if cmd == ENVIRONMENT_SET_PIXEL_FORMAT {
		log_.pixel_format = (^c.int)(data)^
		return true
	}
	return false
}
@(private = "file")
video_cb :: proc "c" (data: rawptr, width, height: c.uint, pitch: c.size_t) {
	log_.frames += 1
	log_.last_w, log_.last_h = width, height
	log_.last_pixel = (^u32)(data)^
}
@(private = "file")
audio_cb :: proc "c" (left, right: i16) {log_.audio_samples += 1}
@(private = "file")
batch_cb :: proc "c" (data: [^]i16, frames: c.size_t) -> c.size_t {
	log_.batch_frames += int(frames)
	return frames
}
@(private = "file")
poll_cb :: proc "c" () {log_.polls += 1}
@(private = "file")
input_cb :: proc "c" (port, device, index, id: c.uint) -> i16 {
	return 1 if device == DEVICE_JOYPAD && id == DEVICE_ID_JOYPAD_B else 0
}

@(private = "file")
dummy_int :: proc(handle: dynlib.Library, name: string) -> ^c.int {
	return (^c.int)(dynlib.symbol_address(handle, name) or_else nil)
}

@(test)
dummy_core_lifecycle :: proc(t: ^testing.T) {
	if !can_build_c() {
		fmt.println("no C fixtures; skipping")
		return
	}
	dir, derr := os.make_directory_temp("", "retro_core_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(dir)
	lib, built := build_dummy_core(t, dir)
	if !built {return}

	log_ = {}
	core, err := load_core(lib)
	if !testing.expect_value(t, err, Load_Error.None) {return}
	defer unload_core(&core)

	// A second handle keeps the library mapped after unload_core, so its counters stay readable.
	keep, kerr := dynlib.load_library(lib)
	if !testing.expect(t, kerr) {return}
	defer dynlib.unload_library(keep)
	inited, loaded := dummy_int(keep, "dummy_inited"), dummy_int(keep, "dummy_loaded")
	frames, deinits := dummy_int(keep, "dummy_frames"), dummy_int(keep, "dummy_deinit_count")
	input_sum := dummy_int(keep, "dummy_input_sum")
	if !testing.expect(t, inited != nil && loaded != nil && frames != nil && deinits != nil && input_sum != nil) {return}

	testing.expect_value(t, core.api_version(), c.uint(API_VERSION))
	info: System_Info
	core.get_system_info(&info)
	testing.expect_value(t, info.library_name, cstring("Dummy"))
	testing.expect_value(t, info.valid_extensions, cstring("bin"))

	core.set_environment(env_cb)
	core.set_video_refresh(video_cb)
	core.set_audio_sample(audio_cb)
	core.set_audio_sample_batch(batch_cb)
	core.set_input_poll(poll_cb)
	core.set_input_state(input_cb)

	testing.expect_value(t, inited^, 0)
	core_init(&core)
	testing.expect_value(t, inited^, 1)

	av: System_AV_Info
	core.get_system_av_info(&av)
	testing.expect_value(t, av.geometry.base_width, 4)
	testing.expect_value(t, av.timing.fps, 60.0)

	rom := [?]u8{1, 2, 3, 4}
	game := Game_Info {
		path = "dummy.bin",
		data = &rom[0],
		size = len(rom),
	}
	testing.expect(t, core_load_game(&core, &game))
	testing.expect_value(t, loaded^, 1)
	testing.expect_value(t, log_.pixel_format, c.int(Pixel_Format.XRGB8888))
	testing.expect(t, !core.load_game_special(1, &game, 1))

	for _ in 0 ..< 3 {core.run()}
	testing.expect_value(t, frames^, 3)
	testing.expect_value(t, log_.frames, 3)
	testing.expect_value(t, log_.polls, 3)
	testing.expect_value(t, log_.audio_samples, 3)
	testing.expect_value(t, log_.batch_frames, 6)
	testing.expect_value(t, input_sum^, 3)
	testing.expect_value(t, log_.last_w, 4)
	testing.expect_value(t, log_.last_h, 2)
	testing.expect_value(t, log_.last_pixel, 0xff000000 | 3 * 16)

	// Save state, run on, restore: the frame counter returns to the saved value.
	buf: [8]u8
	testing.expect_value(t, core.serialize_size(), 4)
	testing.expect(t, core.serialize(&buf[0], len(buf)))
	core.run()
	testing.expect_value(t, frames^, 4)
	testing.expect(t, core.unserialize(&buf[0], len(buf)))
	testing.expect_value(t, frames^, 3)
	testing.expect_value(t, core.get_memory_size(MEMORY_SYSTEM_RAM), 4)
	testing.expect(t, core.get_memory_data(MEMORY_SYSTEM_RAM) == rawptr(frames))
	testing.expect(t, core.get_memory_data(MEMORY_SAVE_RAM) == nil)
	testing.expect_value(t, core.get_region(), c.uint(REGION_NTSC))

	core.reset()
	core.cheat_set(7, true, "code")
	testing.expect_value(t, dummy_int(keep, "dummy_resets")^, 1)
	testing.expect_value(t, dummy_int(keep, "dummy_cheat_index")^, 7)
	core.cheat_reset()
	testing.expect_value(t, dummy_int(keep, "dummy_cheat_index")^, -1)
	core.set_controller_port_device(0, DEVICE_JOYPAD)

	// unload_core must run retro_unload_game, then retro_deinit exactly once.
	testing.expect_value(t, loaded^, 1)
	testing.expect_value(t, deinits^, 0)
	unload_core(&core)
	testing.expect_value(t, loaded^, 0)
	unload_core(&core)
	testing.expect_value(t, deinits^, 1)
	testing.expect_value(t, inited^, 0)
	testing.expect(t, core.__handle == nil && !core.initialized)
}

@(test)
dummy_core_missing_symbol :: proc(t: ^testing.T) {
	if !can_build_c() {
		fmt.println("no C fixtures; skipping")
		return
	}
	dir, derr := os.make_directory_temp("", "retro_core_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(dir)
	lib, built := build_dummy_core(t, dir, .Omit_Unserialize)
	if !built {return}

	core, err := load_core(lib)
	testing.expect_value(t, err, Load_Error.Missing_Symbol)
	testing.expect_value(t, core.missing, "unserialize")
	testing.expect(t, core.__handle == nil && core.run == nil)
}

@(test)
dummy_core_bad_api_version :: proc(t: ^testing.T) {
	if !can_build_c() {
		fmt.println("no C fixtures; skipping")
		return
	}
	dir, derr := os.make_directory_temp("", "retro_core_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(dir)
	lib, built := build_dummy_core(t, dir, .API_2)
	if !built {return}

	core, err := load_core(lib)
	testing.expect_value(t, err, Load_Error.Bad_API_Version)
	testing.expect_value(t, core.api_version_got, 2)
	testing.expect(t, core.__handle == nil && core.run == nil && core.api_version == nil)
}

@(test)
dummy_core_optional_controller_port :: proc(t: ^testing.T) {
	if !can_build_c() {
		fmt.println("no C fixtures; skipping")
		return
	}
	dir, derr := os.make_directory_temp("", "retro_core_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(dir)
	lib, built := build_dummy_core(t, dir, .Omit_Controller_Port)
	if !built {return}

	core, err := load_core(lib)
	testing.expect_value(t, err, Load_Error.None)
	testing.expect(t, core.set_controller_port_device == nil)
	unload_core(&core)
}

@(test)
load_non_library_file :: proc(t: ^testing.T) {
	dir, derr := os.make_directory_temp("", "retro_core_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(dir)
	path := fmt.tprintf("%s/libgarbage%s", dir, LIB_EXT)
	if !testing.expect(t, os.write_entire_file(path, "this is not an ELF file") == nil) {return}

	core, err := load_core(path)
	testing.expect_value(t, err, Load_Error.Library_Load_Failed)
	testing.expect(t, len(core.error) > 0)
	testing.expect(t, core.__handle == nil && core.run == nil)
	unload_core(&core)
	testing.expect_value(t, core.error, "")

	// A bare name is resolved by the dynamic linker: failures there carry the linker text too.
	core, err = load_core(fmt.tprintf("libretro_test_no_such_core%s", LIB_EXT))
	testing.expect_value(t, err, Load_Error.Library_Load_Failed)
	testing.expect(t, len(core.error) > 0)
	unload_core(&core)
}

@(test)
unloaded_core_has_no_procs :: proc(t: ^testing.T) {
	if !can_build_c() {
		fmt.println("no C fixtures; skipping")
		return
	}
	dir, derr := os.make_directory_temp("", "retro_core_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(dir)
	lib, built := build_dummy_core(t, dir)
	if !built {return}

	core, err := load_core(lib)
	if !testing.expect_value(t, err, Load_Error.None) {return}
	core.set_environment(env_cb)
	core_init(&core)
	game := Game_Info{path = "g.bin"}
	testing.expect(t, core_load_game(&core, &game))
	testing.expect(t, core_load_game(&core, &game)) // a second load unloads the first
	unload_core(&core)
	testing.expect(t, core.run == nil && core.init == nil && core.__handle == nil)
	core_init(&core) // must be a harmless no-op now
	testing.expect(t, !core.initialized)
	testing.expect(t, !core_load_game(&core, &game))
}
