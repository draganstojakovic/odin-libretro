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
		v, found := got[c.c_name]
		testing.expectf(t, found && v == c.value, "%s: C=%d odin=%d", c.c_name, v, c.value)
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
		sz, sz_ok := got[fmt.tprintf("%s|#size", s.c_name)]
		testing.expectf(t, sz_ok && sz == i64(s.size), "%s size: C=%d odin=%d", s.c_name, sz, s.size)
		al, al_ok := got[fmt.tprintf("%s|#align", s.c_name)]
		testing.expectf(t, al_ok && al == i64(s.align), "%s align: C=%d odin=%d", s.c_name, al, s.align)
		for f in s.fields {
			key := fmt.tprintf("%s|%s", s.c_name, f.name)
			off, off_ok := got[key]
			testing.expectf(t, off_ok && off == i64(f.offset), "%s.%s offset: C=%d odin=%d", s.c_name, f.name, off, f.offset)
		}
	}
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

// ---- exact coverage: the generated tables must match an independent scan of the header ----

strip_comments :: proc(text: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	i := 0
	for i < len(text) {
		if strings.has_prefix(text[i:], "/*") {
			end := strings.index(text[i + 2:], "*/")
			i += 2 + end + 2 if end >= 0 else len(text)
		} else if strings.has_prefix(text[i:], "//") {
			for i < len(text) && text[i] != '\n' {i += 1}
		} else {
			strings.write_byte(&b, text[i])
			i += 1
		}
	}
	return strings.to_string(b)
}

is_ident_byte :: proc(c: u8) -> bool {
	return c == '_' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

read_ident :: proc(text: string, at: int) -> string {
	end := at
	for end < len(text) && is_ident_byte(text[end]) {end += 1}
	return text[at:end]
}

// names_before_brace finds `<marker><ident>` followed (after any whitespace) by '{'.
names_before_brace :: proc(text, marker: string) -> map[string]bool {
	found := make(map[string]bool, allocator = context.temp_allocator)
	for i := 0; i < len(text); i += 1 {
		if !strings.has_prefix(text[i:], marker) || (i > 0 && is_ident_byte(text[i - 1])) {continue}
		name := read_ident(text, i + len(marker))
		j := i + len(marker) + len(name)
		for j < len(text) && strings.is_space(rune(text[j])) {j += 1}
		if j < len(text) && text[j] == '{' {found[name] = true}
	}
	return found
}

// expect_same_set reports every name missing from either side.
expect_same_set :: proc(t: ^testing.T, what: string, header: map[string]bool, table: map[string]bool) {
	for name in header {
		testing.expectf(t, name in table, "%s %q is in libretro.h but not in the generated table", what, name)
	}
	for name in table {
		testing.expectf(t, name in header, "%s %q is in the generated table but not in libretro.h", what, name)
	}
}

@(test)
header_coverage_is_exact :: proc(t: ^testing.T) {
	raw, err := os.read_entire_file(THIRD_PARTY + "/libretro.h", context.temp_allocator)
	if !testing.expect(t, err == nil) {return}
	text := strip_comments(string(raw))

	// #define RETRO_*: every name is a generated constant or listed as hand-written.
	defines := make(map[string]bool, allocator = context.temp_allocator)
	rest := text
	for line in strings.split_lines_iterator(&rest) {
		// tolerate `#  define` and indentation, like the generator does
		l := strings.trim_left_space(line)
		if !strings.has_prefix(l, "#") {continue}
		l = strings.trim_left_space(l[1:])
		if strings.has_prefix(l, "define") {
			l = strings.trim_left_space(l[len("define"):])
			if strings.has_prefix(l, "RETRO_") {defines[read_ident(l, len("RETRO_"))] = true}
		}
	}
	table := make(map[string]bool, allocator = context.temp_allocator)
	for c in CONSTANT_CASES {table[c.c_name[len("RETRO_"):]] = true}
	for name in HEADER_ONLY_DEFINES {table[name] = true}
	expect_same_set(t, "define", defines, table)

	structs := names_before_brace(text, "struct retro_")
	table = make(map[string]bool, allocator = context.temp_allocator)
	for s in STRUCT_CASES {table[s.c_name[len("struct retro_"):]] = true}
	expect_same_set(t, "struct", structs, table)

	enums := names_before_brace(text, "enum retro_")
	table = make(map[string]bool, allocator = context.temp_allocator)
	for name in ENUM_NAMES {table[name[len("retro_"):]] = true}
	expect_same_set(t, "enum", enums, table)

	// typedef'd callbacks: `typedef ... (RETRO_CALLCONV *retro_x_t)(...)`
	procs := make(map[string]bool, allocator = context.temp_allocator)
	rest = text
	for line in strings.split_lines_iterator(&rest) {
		if !strings.contains(line, "typedef") {continue}
		if at := strings.index(line, "RETRO_CALLCONV"); at >= 0 {
			star := strings.index_byte(line[at:], '*')
			if star < 0 {continue}
			k := at + star + 1
			for k < len(line) && line[k] == ' ' {k += 1}
			procs[read_ident(line, k)] = true
		}
	}
	table = make(map[string]bool, allocator = context.temp_allocator)
	for name in PROC_TYPEDEF_NAMES {table[name] = true}
	expect_same_set(t, "callback typedef", procs, table)
}

// The casing rules are part of the public API: pin a few identifiers.
@(test)
naming_rules :: proc(t: ^testing.T) {
	testing.expect_value(t, int(HW_Context_Type.OPENGLES2), 2)
	testing.expect_value(t, int(HW_Context_Type.OPENGL_Core), 3)
	testing.expect_value(t, int(HW_Context_Type.DEKO3D), 12)
	testing.expect_value(t, int(HW_Context_Type.Vulkan), 6)
	testing.expect_value(t, int(Pixel_Format.XRGB8888), 1)
	testing.expect_value(t, int(Key.A), 97)
	testing.expect_value(t, int(Message_Target.OSD), 1)
	testing.expect_value(t, int(HW_Render_Interface_Type.GSKIT_PS2), 5)
	testing.expect_value(t, int(HW_Context_Type.RSX), 11)
	testing.expect_value(t, int(Camera_Buffer.OPENGL_Texture), 0)
	// names must exist with these spellings (compile-time check)
	_ = Display_Geometry{}.refresh_min_mhz
	_ = HDR_Metadata{}.version
	_ = Get_CPU_Features_Proc(nil)
	_ = Camera_Frame_OPENGL_Texture_Proc(nil)
}
