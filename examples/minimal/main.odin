// Minimal frontend: load a core, hand it a game, run three frames.
// Build with -collection:odin-libretro=<repo>, run: minimal <core.so> [game]
package main

import "core:c"
import "core:fmt"
import "core:os"
import "core:strings"
import retro "odin-libretro:retro"

pixel_format := retro.Pixel_Format.RGB1555 // libretro's default until the core says otherwise

environment :: proc "c" (cmd: c.uint, data: rawptr) -> bool {
	switch retro.environment_command(cmd) {
	case retro.ENVIRONMENT_SET_PIXEL_FORMAT:
		pixel_format = (^retro.Pixel_Format)(data)^
		return true
	}
	return false // unsupported commands must answer false
}

video_refresh :: proc "c" (data: rawptr, width, height: c.uint, pitch: c.size_t) {
	// data may be nil (frame duplicated) or retro.HW_FRAME_BUFFER_VALID (hardware rendering)
}
audio_sample :: proc "c" (left, right: i16) {}
audio_sample_batch :: proc "c" (data: [^]i16, frames: c.size_t) -> c.size_t {return frames}
input_poll :: proc "c" () {}
input_state :: proc "c" (port, device, index, id: c.uint) -> i16 {return 0}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: minimal <core> [game]")
		os.exit(2)
	}
	core, err := retro.load_core(os.args[1])
	defer retro.unload_core(&core) // also frees core.error after a failed load
	if err != .None {
		fmt.eprintln("load failed:", err, core.error, core.missing, core.api_version_got)
		os.exit(1)
	}

	// Copy what you need from System_Info now: its strings die with unload_core.
	info: retro.System_Info
	core.get_system_info(&info)
	fmt.println("core:", info.library_name, info.library_version)

	// Callbacks go in before init / load_game.
	retro.core_set_environment(&core, environment)
	core.set_video_refresh(video_refresh)
	core.set_audio_sample(audio_sample)
	core.set_audio_sample_batch(audio_sample_batch)
	core.set_input_poll(input_poll)
	core.set_input_state(input_state)
	if init_err := retro.core_init(&core); init_err != .None {
		fmt.eprintln("init failed:", init_err)
		return
	}

	// The path and data must stay valid while the game is loaded.
	game: retro.Game_Info
	if len(os.args) > 2 {
		game.path = strings.clone_to_cstring(os.args[2])
		if !info.need_fullpath { 	// otherwise the core opens the file itself
			rom, rerr := os.read_entire_file(os.args[2], context.allocator)
			if rerr != nil {
				fmt.eprintln("cannot read game:", rerr)
				os.exit(1)
			}
			game.data, game.size = raw_data(rom), len(rom)
		}
	}
	if !retro.core_load_game(&core, &game) {
		fmt.eprintln("core rejected the game")
		os.exit(1)
	}
	av: retro.System_AV_Info
	core.get_system_av_info(&av)
	fmt.println("fps:", av.timing.fps, "format:", pixel_format, "bytes/pixel:", retro.pixel_format_bytes(pixel_format))
	for _ in 0 ..< 3 {core.run()}
}
