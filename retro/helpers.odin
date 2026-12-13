package retro

import "core:c"

// RETRO_DEVICE_SUBCLASS(base, id)
device_subclass :: #force_inline proc "contextless" (base, id: c.uint) -> c.uint {
	return ((id + 1) << DEVICE_TYPE_SHIFT) | base
}

// RETRO_SENSOR_INDEX / BASE / SUBDEVICE
sensor_index :: #force_inline proc "contextless" (id: c.uint) -> c.uint {return id >> SENSOR_INDEX_SHIFT}
sensor_base :: #force_inline proc "contextless" (id: c.uint) -> c.uint {return id & SENSOR_INDEX_MASK}
sensor_subdevice :: #force_inline proc "contextless" (index, id: c.uint) -> c.uint {
	return (index << SENSOR_INDEX_SHIFT) | id
}

// RETRO_HW_FRAME_BUFFER_VALID is ((void*)-1): cast it with rawptr(HW_FRAME_BUFFER_VALID) at runtime.
HW_FRAME_BUFFER_VALID :: ~uintptr(0)

// environment_command strips the EXPERIMENTAL and PRIVATE flags from an environment command id.
environment_command :: #force_inline proc "contextless" (cmd: c.uint) -> c.uint {
	return cmd &~ (ENVIRONMENT_EXPERIMENTAL | ENVIRONMENT_PRIVATE)
}

// pixel_format_bytes is the size of one pixel in bytes (video pitch / width), 0 for an unknown format.
pixel_format_bytes :: proc "contextless" (format: Pixel_Format) -> int {
	#partial switch format {
	case .RGB1555, .RGB565:
		return 2
	case .XRGB8888, .XRGB2101010, .HDR10_2101010:
		return 4
	}
	return 0
}
