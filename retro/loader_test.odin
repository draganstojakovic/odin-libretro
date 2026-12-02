package retro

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
