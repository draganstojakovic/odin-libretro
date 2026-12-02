package retro

import "core:c"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:testing"

// parse_kv turns "name value" lines into a map.
parse_kv :: proc(out: string) -> map[string]i64 {
	m := make(map[string]i64, allocator = context.temp_allocator)
	it := out
	for line in strings.split_lines_iterator(&it) {
		sp := strings.last_index_byte(line, ' ')
		if sp < 0 {continue}
		v, _ := strconv.parse_i64(line[sp + 1:])
		m[line[:sp]] = v
	}
	return m
}

@(test)
constants_match_c :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprint(&b, "int main(void){\n")
	for c in CONSTANT_CASES {
		fmt.sbprintf(&b, "printf(\"%s %%lld\\n\", (long long)(%s));\n", c.c_name, c.c_name)
	}
	fmt.sbprint(&b, "printf(\"SUBCLASS %lld\\n\", (long long)RETRO_DEVICE_SUBCLASS(1, 2));\n")
	fmt.sbprint(&b, "printf(\"SENSOR %lld\\n\", (long long)RETRO_SENSOR_SUBDEVICE(3, 5));\n")
	fmt.sbprint(&b, "printf(\"SIDX %lld\\n\", (long long)(RETRO_SENSOR_INDEX(0x305) * 1000 + RETRO_SENSOR_BASE(0x305)));\n")
	fmt.sbprint(&b, "printf(\"HWFB %lld\\n\", (long long)((uintptr_t)RETRO_HW_FRAME_BUFFER_VALID == (uintptr_t)-1));\n")
	fmt.sbprint(&b, "return 0;}\n")

	out, ok := c_run(t, strings.to_string(b))
	if !ok {
		fmt.println("no C compiler; skipping")
		return
	}
	got := parse_kv(out)
	for c in CONSTANT_CASES {
		v, found := got[c.c_name]
		testing.expectf(t, found && v == c.value, "%s: C=%d odin=%d", c.c_name, v, c.value)
	}
	testing.expect_value(t, got["SUBCLASS"], i64(device_subclass(1, 2)))
	testing.expect_value(t, got["SENSOR"], i64(sensor_subdevice(3, 5)))
	testing.expect_value(t, got["SIDX"], i64(sensor_index(0x305) * 1000 + sensor_base(0x305)))
	testing.expect_value(t, got["HWFB"], i64(1))
	testing.expect_value(t, HW_FRAME_BUFFER_VALID, ~uintptr(0))
}

@(test)
enums_match_c :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprint(&b, "int main(void){\n")
	for c in ENUM_SIZE_CASES {
		fmt.sbprintf(&b, "printf(\"%s %%lld\\n\", (long long)(%s));\n", c.c_name, c.c_name)
	}
	for c in ENUM_VALUE_CASES {
		fmt.sbprintf(&b, "printf(\"%s %%lld\\n\", (long long)(%s));\n", c.c_name, c.c_name)
	}
	fmt.sbprint(&b, "return 0;}\n")

	out, ok := c_run(t, strings.to_string(b))
	if !ok {
		fmt.println("no C compiler; skipping")
		return
	}
	got := parse_kv(out)
	for c in ENUM_SIZE_CASES {
		testing.expectf(t, got[c.c_name] == c.value, "%s: C=%d odin=%d", c.c_name, got[c.c_name], c.value)
	}
	for c in ENUM_VALUE_CASES {
		v, found := got[c.c_name]
		testing.expectf(t, found && v == c.value, "%s: C=%d odin=%d", c.c_name, v, c.value)
	}
}

@(test)
structs_match_c :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprint(&b, "int main(void){\n")
	for s in STRUCT_CASES {
		fmt.sbprintf(&b, "printf(\"%s|#size %%lld\\n\", (long long)sizeof(%s));\n", s.c_name, s.c_name)
		fmt.sbprintf(&b, "printf(\"%s|#align %%lld\\n\", (long long)_Alignof(%s));\n", s.c_name, s.c_name)
		for f in s.fields {
			fmt.sbprintf(&b, "printf(\"%s|%s %%lld\\n\", (long long)offsetof(%s, %s));\n", s.c_name, f.name, s.c_name, f.name)
		}
	}
	fmt.sbprint(&b, "return 0;}\n")

	out, ok := c_run(t, strings.to_string(b))
	if !ok {
		fmt.println("no C compiler; skipping")
		return
	}
	got := parse_kv(out)
	for s in STRUCT_CASES {
		testing.expectf(t, got[fmt.tprintf("%s|#size", s.c_name)] == i64(s.size), "%s size: C=%d odin=%d", s.c_name, got[fmt.tprintf("%s|#size", s.c_name)], s.size)
		testing.expectf(t, got[fmt.tprintf("%s|#align", s.c_name)] == i64(s.align), "%s align: C=%d odin=%d", s.c_name, got[fmt.tprintf("%s|#align", s.c_name)], s.align)
		for f in s.fields {
			key := fmt.tprintf("%s|%s", s.c_name, f.name)
			testing.expectf(t, got[key] == i64(f.offset), "%s.%s offset: C=%d odin=%d", s.c_name, f.name, got[key], f.offset)
		}
	}
}

// Every struct defined in the vendored header must be in STRUCT_CASES.
@(test)
struct_table_covers_header :: proc(t: ^testing.T) {
	data, err := os.read_entire_file(THIRD_PARTY + "/libretro.h", context.temp_allocator)
	if !testing.expect(t, err == nil) {return}
	n := 0
	rest := string(data)
	for line in strings.split_lines_iterator(&rest) {
		if strings.has_prefix(line, "struct retro_") && strings.has_suffix(strings.trim_space(line), "{") ||
		   strings.has_prefix(line, "struct retro_") && !strings.contains(line, ";") && !strings.contains(line, "(") {
			n += 1
		}
	}
	testing.expectf(t, n <= len(STRUCT_CASES), "header has %d struct definitions, table has %d", n, len(STRUCT_CASES))
}

// Compile-time proof that single-value out-params are plain pointers.
@(test)
callback_signatures_compile :: proc(t: ^testing.T) {
	stat: VFS_Stat_Proc = proc "c" (path: cstring, size: ^i32) -> c.int {return 0}
	step: VFS_Copy_Step_Proc = proc "c" (h: ^VFS_Copy_Handle, max: i64, done: ^i64, total: ^i64) -> c.int {return 0}
	midi: MIDI_Read_Proc = proc "c" (byte: ^u8) -> bool {return false}
	pos: Location_Get_Position_Proc = proc "c" (lat, lon, h, v: ^f64) -> bool {return false}
	testing.expect(t, stat != nil && step != nil && midi != nil && pos != nil)
}
