package retro

import "core:fmt"
import "core:os"
import "core:testing"

THIRD_PARTY :: #directory + "../third_party"
TESTDATA :: #directory + "testdata"

LIB_EXT :: ".dll" when ODIN_OS == .Windows else ".dylib" when ODIN_OS == .Darwin else ".so"
EXE_EXT :: ".exe" when ODIN_OS == .Windows else ""

// Fixtures are normally compiled here with the system C compiler. If RETRO_FIXTURES names a folder
// (see tools/build_c_fixtures.py), prebuilt abi_<name>.exe programs and dummy core libraries from
// there are used instead: that is how the tests run on Windows and under Wine, where no C compiler
// is called from the test.
fixtures_dir :: proc() -> (dir: string, ok: bool) {
	dir = os.get_env("RETRO_FIXTURES", context.temp_allocator)
	return dir, dir != ""
}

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

// can_build_c is false when the tests cannot get C fixtures at all (they then skip).
can_build_c :: proc() -> bool {
	if _, prebuilt := fixtures_dir(); prebuilt {return true}
	_, found := find_cc()
	return found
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

// c_run runs the generated C program testdata/abi_<name>.c (compiled now, or prebuilt) and
// returns its stdout. ok is false when no fixture can be produced (the caller skips).
c_run :: proc(t: ^testing.T, name: string) -> (stdout: string, ok: bool) {
	if dir, prebuilt := fixtures_dir(); prebuilt {
		return run_cmd(t, {fmt.tprintf("%s/abi_%s%s", dir, name, EXE_EXT)})
	}
	cc := find_cc() or_return
	tmp, derr := os.make_directory_temp("", "retro_abi_*", context.temp_allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {return}
	defer os.remove_all(tmp)
	bin := fmt.tprintf("%s/abi%s", tmp, EXE_EXT)
	run_cmd(t, {cc, "-I", THIRD_PARTY, "-o", bin, fmt.tprintf("%s/abi_%s.c", TESTDATA, name)}) or_return
	return run_cmd(t, {bin})
}

Dummy_Variant :: enum {
	Default,
	Omit_Unserialize,
	API_2,
	Omit_Controller_Port,
	Load_Fails,
	Special_OK,
}

// File names (without extension) of the prebuilt dummy cores; tools/build_c_fixtures.py uses the same.
@(rodata)
DUMMY_FIXTURE_NAMES := [Dummy_Variant]string {
	.Default              = "dummy",
	.Omit_Unserialize     = "dummy_omit_unserialize",
	.API_2                = "dummy_api2",
	.Omit_Controller_Port = "dummy_omit_controller_port",
	.Load_Fails           = "dummy_load_fails",
	.Special_OK           = "dummy_special_ok",
}

@(rodata)
DUMMY_DEFINES := [Dummy_Variant]string {
	.Default              = "",
	.Omit_Unserialize     = "-DDUMMY_OMIT_UNSERIALIZE",
	.API_2                = "-DDUMMY_API_VERSION=2",
	.Omit_Controller_Port = "-DDUMMY_OMIT_CONTROLLER_PORT",
	.Load_Fails           = "-DDUMMY_LOAD_FAILS",
	.Special_OK           = "-DDUMMY_SPECIAL_OK",
}

// build_dummy_core returns the path of the dummy core library: the prebuilt one, or a fresh build
// of testdata/dummy_core.c into dir.
build_dummy_core :: proc(t: ^testing.T, dir: string, variant := Dummy_Variant.Default) -> (path: string, ok: bool) {
	if fx, prebuilt := fixtures_dir(); prebuilt {
		return fmt.tprintf("%s/%s%s", fx, DUMMY_FIXTURE_NAMES[variant], LIB_EXT), true
	}
	cc := find_cc() or_return
	path = fmt.tprintf("%s/libdummy_core%s", dir, LIB_EXT)
	cmd := make([dynamic]string, context.temp_allocator)
	append(&cmd, cc, "-shared", "-fPIC", "-I", THIRD_PARTY, "-o", path)
	if DUMMY_DEFINES[variant] != "" {append(&cmd, DUMMY_DEFINES[variant])}
	append(&cmd, fmt.tprintf("%s/dummy_core.c", TESTDATA))
	run_cmd(t, cmd[:]) or_return
	return path, true
}
