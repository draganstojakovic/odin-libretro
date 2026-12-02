package retro

import "core:os"
import "core:strings"
import "core:testing"

THIRD_PARTY :: #directory + "../third_party"

// find_cc returns the first working C compiler name.
find_cc :: proc() -> (cc: string, ok: bool) {
	for name in ([]string{"cc", "gcc", "clang"}) {
		state, out, errb, err := os.process_exec({command = {name, "--version"}}, context.temp_allocator)
		_, _ = out, errb
		if err == nil && state.exit_code == 0 {
			return name, true
		}
	}
	return "", false
}

// run_cmd runs a command and returns its stdout; fails the test on a non-zero exit.
run_cmd :: proc(t: ^testing.T, cmd: []string) -> (stdout: string, ok: bool) {
	state, out, errb, err := os.process_exec({command = cmd}, context.temp_allocator)
	if err != nil || state.exit_code != 0 {
		testing.expectf(t, false, "%v failed (%v, exit %d): %s", cmd, err, state.exit_code, string(errb))
		return "", false
	}
	return string(out), true
}

// c_run compiles `source` against third_party/libretro.h in a temp dir, runs it, returns stdout.
// ok is false (and the test is skipped) when no C compiler exists.
c_run :: proc(t: ^testing.T, source: string) -> (stdout: string, ok: bool) {
	cc, found := find_cc()
	if !found {
		return "", false
	}
	dir, derr := os.make_directory_temp("", "retro_abi_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(dir)

	c_path := strings.concatenate({dir, "/t.c"}, context.temp_allocator)
	bin := strings.concatenate({dir, "/t"}, context.temp_allocator)
	full := strings.concatenate(
		{"#include <stdio.h>\n#include <stddef.h>\n#include <stdint.h>\n#include <limits.h>\n#include <stdbool.h>\n", "#include \"libretro.h\"\n", source},
		context.temp_allocator,
	)
	if !testing.expect(t, os.write_entire_file(c_path, full) == nil) {return}
	run_cmd(t, {cc, "-I", THIRD_PARTY, "-o", bin, c_path}) or_return
	return run_cmd(t, {bin})
}

// build_dummy_core compiles testdata/dummy_core.c into dir and returns the library path.
build_dummy_core :: proc(t: ^testing.T, dir: string, defines: ..string) -> (path: string, ok: bool) {
	cc := find_cc() or_return
	path = strings.concatenate({dir, "/libdummy_core.so"}, context.temp_allocator)
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, cc, "-shared", "-fPIC", "-I", THIRD_PARTY, "-o", path)
	for d in defines {append(&cmd, d)}
	append(&cmd, #directory + "testdata/dummy_core.c")
	run_cmd(t, cmd[:]) or_return
	return path, true
}
