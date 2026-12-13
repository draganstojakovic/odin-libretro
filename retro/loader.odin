package retro

import "base:runtime"
import "core:c"
import "core:dynlib"
import "core:os"
import "core:strings"

// Core is a dynamically loaded libretro core. Field `x` binds the exported symbol `retro_x`.
Core :: struct {
	__handle:                   dynlib.Library,
	api_version:                proc "c" () -> c.uint,
	init:                       proc "c" (),
	deinit:                     proc "c" (),
	get_system_info:            proc "c" (info: ^System_Info),
	get_system_av_info:         proc "c" (info: ^System_AV_Info),
	set_environment:            proc "c" (cb: Environment_Proc),
	set_video_refresh:          proc "c" (cb: Video_Refresh_Proc),
	set_audio_sample:           proc "c" (cb: Audio_Sample_Proc),
	set_audio_sample_batch:     proc "c" (cb: Audio_Sample_Batch_Proc),
	set_input_poll:             proc "c" (cb: Input_Poll_Proc),
	set_input_state:            proc "c" (cb: Input_State_Proc),
	reset:                      proc "c" (),
	run:                        proc "c" (),
	serialize_size:             proc "c" () -> c.size_t,
	serialize:                  proc "c" (data: rawptr, size: c.size_t) -> bool,
	unserialize:                proc "c" (data: rawptr, size: c.size_t) -> bool,
	cheat_reset:                proc "c" (),
	cheat_set:                  proc "c" (index: c.uint, enabled: bool, code: cstring),
	load_game:                  proc "c" (game: ^Game_Info) -> bool,
	load_game_special:          proc "c" (game_type: c.uint, info: [^]Game_Info, num_info: c.size_t) -> bool,
	unload_game:                proc "c" (),
	get_region:                 proc "c" () -> c.uint,
	get_memory_data:            proc "c" (id: c.uint) -> rawptr,
	get_memory_size:            proc "c" (id: c.uint) -> c.size_t,
	// Optional: some old cores do not export it.
	set_controller_port_device: proc "c" (port, device: c.uint),

	// Failure details, set by load_core (see Load_Error):
	missing:                    string, // Missing_Symbol: the first required symbol that was not exported
	error:                      string, // Library_Load_Failed: the dynamic linker's message; freed by unload_core
	api_version_got:            c.uint, // Bad_API_Version: the version the core reported
	allocator:                  runtime.Allocator, // owns `error`
	environment_set:            bool, // core_set_environment was called
	initialized:                bool, // core_init was called and deinit is still pending
	game_loaded:                bool, // core_load_game succeeded and unload_game is still pending
}

Load_Error :: enum {
	None,
	Library_Not_Found, // path has a directory part and no such file exists
	Library_Load_Failed, // the library could not be opened: see Core.error
	Missing_Symbol, // see Core.missing
	Bad_API_Version,
}

// load_core opens the shared library at path and binds every symbol.
// On error the returned Core has no bound procs; only the failure field for that error is set.
// Pass the failed Core to unload_core to free `error`.
load_core :: proc(path: string, allocator := context.allocator) -> (core: Core, err: Load_Error) {
	if count, _ := dynlib.initialize_symbols(&core, path, "retro_", "__handle"); count < 0 {
		text := dynlib.last_error() // a view into linker state: copy before the next dl call
		if strings.contains_any(path, "/\\") && !os.exists(path) {
			return {}, .Library_Not_Found
		}
		return Core{error = strings.clone(text, allocator), allocator = allocator}, .Library_Load_Failed
	}
	required := [?]struct {
		name:  string,
		bound: bool,
	} {
		{"api_version", core.api_version != nil},
		{"init", core.init != nil},
		{"deinit", core.deinit != nil},
		{"get_system_info", core.get_system_info != nil},
		{"get_system_av_info", core.get_system_av_info != nil},
		{"set_environment", core.set_environment != nil},
		{"set_video_refresh", core.set_video_refresh != nil},
		{"set_audio_sample", core.set_audio_sample != nil},
		{"set_audio_sample_batch", core.set_audio_sample_batch != nil},
		{"set_input_poll", core.set_input_poll != nil},
		{"set_input_state", core.set_input_state != nil},
		{"reset", core.reset != nil},
		{"run", core.run != nil},
		{"serialize_size", core.serialize_size != nil},
		{"serialize", core.serialize != nil},
		{"unserialize", core.unserialize != nil},
		{"cheat_reset", core.cheat_reset != nil},
		{"cheat_set", core.cheat_set != nil},
		{"load_game", core.load_game != nil},
		{"load_game_special", core.load_game_special != nil},
		{"unload_game", core.unload_game != nil},
		{"get_region", core.get_region != nil},
		{"get_memory_data", core.get_memory_data != nil},
		{"get_memory_size", core.get_memory_size != nil},
	}
	for r in required {
		if !r.bound {
			missing := r.name
			unload_core(&core)
			return Core{missing = missing}, .Missing_Symbol
		}
	}
	if got := core.api_version(); got != API_VERSION {
		unload_core(&core)
		return Core{api_version_got = got}, .Bad_API_Version
	}
	return core, .None
}

Init_Error :: enum {
	None,
	Not_Loaded, // the Core has no bound procs (failed load or already unloaded)
	Environment_Not_Set, // core_set_environment must run before core_init
}

// core_set_environment calls retro_set_environment and records it: core_init refuses to run before it.
core_set_environment :: proc(core: ^Core, cb: Environment_Proc) {
	if core.set_environment == nil {return}
	core.set_environment(cb)
	core.environment_set = true
}

// core_init calls retro_init and records it so unload_core runs retro_deinit.
// Fails with Environment_Not_Set (retro_init is not called) unless core_set_environment ran first.
// A second call is a harmless no-op.
@(require_results)
core_init :: proc(core: ^Core) -> Init_Error {
	if core.init == nil {return .Not_Loaded}
	if core.initialized {return .None}
	if !core.environment_set {return .Environment_Not_Set}
	core.init()
	core.initialized = true
	return .None
}

// core_load_game calls retro_load_game and records success so unload_core runs retro_unload_game.
// A game that is still loaded is unloaded first. Returns false if the core has no load_game.
core_load_game :: proc(core: ^Core, game: ^Game_Info) -> bool {
	if core.load_game == nil {return false}
	core_unload_game(core)
	core.game_loaded = core.load_game(game)
	return core.game_loaded
}

// core_load_game_special calls retro_load_game_special and records success so unload_core runs
// retro_unload_game. A game that is still loaded is unloaded first. Returns false if the core has no load_game_special.
core_load_game_special :: proc(core: ^Core, game_type: c.uint, games: []Game_Info) -> bool {
	if core.load_game_special == nil {return false}
	core_unload_game(core)
	core.game_loaded = core.load_game_special(game_type, raw_data(games), c.size_t(len(games)))
	return core.game_loaded
}

// core_unload_game calls retro_unload_game if a game is loaded.
core_unload_game :: proc(core: ^Core) {
	if core.game_loaded {
		core.unload_game()
		core.game_loaded = false
	}
}

// unload_core calls retro_unload_game (if core_load_game succeeded) and retro_deinit (if core_init ran)
// in that order, then closes the library. Safe to call twice.
// Lifetime: every pointer the core handed out (System_Info strings, memory from get_memory_data, ...) points into
// the library image and dangles once this returns: copy what you keep first. Strings and buffers you gave the core
// (Game_Info.path / data, option values) must stay valid until retro_unload_game / retro_deinit has run.
unload_core :: proc(core: ^Core) {
	core_unload_game(core)
	if core.initialized {
		core.deinit()
		core.initialized = false
	}
	if core.__handle != nil {
		dynlib.unload_library(core.__handle)
		core.__handle = nil
	}
	if core.error != "" {
		delete(core.error, core.allocator)
	}
	core^ = {} // no stale procs: later calls see nil instead of unmapped code
}
