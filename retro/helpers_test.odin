package retro

import "core:testing"

@(test)
environment_command_strips_flags :: proc(t: ^testing.T) {
	testing.expect_value(t, environment_command(ENVIRONMENT_GET_SENSOR_INTERFACE), 25)
	testing.expect_value(t, environment_command(ENVIRONMENT_SET_PIXEL_FORMAT), ENVIRONMENT_SET_PIXEL_FORMAT)
	testing.expect_value(t, environment_command(7 | ENVIRONMENT_PRIVATE), 7)
}

@(test)
pixel_format_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, pixel_format_bytes(.RGB1555), 2)
	testing.expect_value(t, pixel_format_bytes(.RGB565), 2)
	testing.expect_value(t, pixel_format_bytes(.XRGB8888), 4)
	testing.expect_value(t, pixel_format_bytes(.HDR10_2101010), 4)
	testing.expect_value(t, pixel_format_bytes(Pixel_Format(99)), 0)
}
