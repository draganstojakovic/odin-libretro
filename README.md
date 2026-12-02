# odin-libretro

Odin bindings for [libretro](https://www.libretro.com/) (`libretro.h`, API v1) and a small
`core:dynlib` loader that opens a core (`.so` / `.dylib` / `.dll`) and drives it.

Package `retro` lives in `retro/`. Naming: types are `Ada_Case` with acronyms upper-cased (`HW_Render_Callback`,
`HDR_Metadata`); enum members upper-case acronym tokens and any token containing a digit (`HW_Context_Type.OPENGLES2`, `.OPENGL_Core`,
`Message_Target.OSD`); `Key` and `Key_Mod` members are fully upper-case; struct fields keep the C names, lower-cased. The deliberate renames are `refresh_min_mHz`/`refresh_max_mHz`, which become
`refresh_min_millihz`/`refresh_max_millihz` (the unit is millihertz), and a trailing underscore on names that are Odin
keywords or builtins (`map_`, `len_`). Prefixes are dropped: `retro_system_info` is `retro.System_Info`,
`RETRO_ENVIRONMENT_SET_PIXEL_FORMAT` is `retro.ENVIRONMENT_SET_PIXEL_FORMAT`, callback types end in `_Proc`.

```odin
import retro "odin-libretro:retro" // build with -collection:odin-libretro=/path/to/odin-libretro
// or, without a collection: import retro "../odin-libretro/retro" (path relative to your file)

core, err := retro.load_core("./genesis_plus_gx_libretro.so")
defer retro.unload_core(&core) // after a failed load it frees core.error
if err != .None {
	// which field is set depends on err: error, missing or api_version_got (see below)
	fmt.eprintln("load failed:", err, core.error, core.missing, core.api_version_got)
	return
}

core.set_environment(my_environment) // all six callbacks must be set before core_init / core_load_game
core.set_video_refresh(my_video)
core.set_audio_sample(my_audio)
core.set_audio_sample_batch(my_audio_batch)
core.set_input_poll(my_poll)
core.set_input_state(my_input)
retro.core_init(&core)
// Fill data/size with the file's bytes unless the core's System_Info.need_fullpath is set.
game := retro.Game_Info{path = "game.bin"}
retro.core_load_game(&core, &game)
core.run()
```

Loader errors: `Library_Not_Found` (path with a directory part, no such file), `Library_Load_Failed` (linker message in
`core.error`), `Missing_Symbol` (name in `core.missing`), `Bad_API_Version` (the core's version in `core.api_version_got`).
Pass a failed `Core` to `unload_core` to free `core.error`.
`retro_set_controller_port_device` is optional, so `core.set_controller_port_device` may be nil.
`unload_core` calls `retro_unload_game` (if `core_load_game` succeeded) and `retro_deinit` (if `core_init` ran), then closes the library.

## Layout and regeneration

`constants.odin`, `enums.odin`, `callbacks.odin` and `structs.odin` are generated from the vendored
header by `python3 tools/gen.py`. Hand-written code: `helpers.odin`, `loader.odin`.
`third_party/libretro.h` is the upstream RetroArch header (`RETRO_API_VERSION` 1) at
commit `325b5cc96bdfe1ff67b184f95dd8c43c2638ebb2` of `libretro-common/include/libretro.h`; see `third_party/README.md`.

## Platforms

Linux (x86-64) and Windows (x64) are tested. macOS is not a target (the code is OS-neutral but nothing is run there).
32-bit builds are untested. Layouts are compared against the C ABI of the platform the tests run on.

## Tests

Renames of generated identifiers are breaking changes: the package is pre-1.0 and has no compatibility aliases.
`make gen-check` fails if the committed generated files differ from `tools/gen.py` output.

```
make test    # odin test retro -define:ODIN_TEST_THREADS=1 -vet-unused-imports
make check
```

On Linux the tests compile C with `cc`/`gcc`/`clang` (skipped if none is installed). On Windows no compiler is called by the
tests: `python tools/build_c_fixtures.py --windows --out DIR --cc clang` builds the C programs and the dummy core DLLs, and
`RETRO_FIXTURES=DIR` points the tests at them (this is what CI does). `tools/wine_test.sh` does the same on Linux: it
cross-builds the Windows test exe and runs it in a fresh Wine prefix (see the script for what it needs). They compare every constant,
enum value, struct size, alignment and field offset against `libretro.h`, and load a compiled dummy core
(`retro/testdata/dummy_core.c`) through its full lifecycle.

## License

MIT, see `LICENSE`. `third_party/libretro.h` is MIT too (copyright The RetroArch team, see `third_party/LIBRETRO.txt`).
Cores you load keep their own licenses.
