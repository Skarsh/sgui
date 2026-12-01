package backend

import "core:mem"
import "core:strings"

import sdl "vendor:sdl2"

import "../base"

sdl_get_perf_counter :: proc() -> u64 {
	return sdl.GetPerformanceCounter()
}

sdl_get_perf_freq :: proc() -> u64 {
	return sdl.GetPerformanceFrequency()
}

@(require_results)
sdl_get_clipboard_text :: proc(allocator: mem.Allocator) -> (string, base.Clipboard_Error) {
	c_str := sdl.GetClipboardText()
	if c_str == nil {
		return "", .Get_Failed
	}
	defer sdl.free(cast(rawptr)c_str)

	str, alloc_err := strings.clone_from_cstring(c_str, allocator)
	if alloc_err != .None {
		return "", alloc_err
	}
	return str, nil
}

// TODO(Thomas): Decide if clipboard procs should take a fixed `scratch: []u8` buffer
// instead of an allocator (currently backed by the up-front frame_arena).
@(require_results)
sdl_set_clipboard_text :: proc(text: string, allocator: mem.Allocator) -> base.Clipboard_Error {
	c_str, alloc_err := strings.clone_to_cstring(text, allocator)

	if alloc_err != .None {
		return alloc_err
	}
	defer delete(c_str, allocator)

	if sdl.SetClipboardText(c_str) != 0 {
		return .Set_Failed
	}

	return nil
}

@(require_results)
sdl_window_init :: proc() -> bool {
	return sdl.Init(sdl.INIT_VIDEO) >= 0
}

sdl_window_deinit :: proc() {
	sdl.Quit()
}

@(require_results)
sdl_create_window :: proc(title: cstring, size: base.Vector2i32) -> (rawptr, bool) {
	window := sdl.CreateWindow(
		title,
		sdl.WINDOWPOS_UNDEFINED,
		sdl.WINDOWPOS_UNDEFINED,
		size.x,
		size.y,
		{.SHOWN, .RESIZABLE, .OPENGL},
	)
	return rawptr(window), window != nil
}

sdl_destroy_window :: proc(handle: rawptr) {
	sdl.DestroyWindow(cast(^sdl.Window)handle)
}

@(require_results)
sdl_create_gl_context :: proc(handle: rawptr) -> (rawptr, bool) {
	gl_context := sdl.GL_CreateContext(cast(^sdl.Window)handle)
	return rawptr(gl_context), gl_context != nil
}

@(require_results)
sdl_make_gl_current :: proc(handle: rawptr, gl_context: rawptr) -> bool {
	return sdl.GL_MakeCurrent(cast(^sdl.Window)handle, cast(sdl.GLContext)gl_context) == 0
}

sdl_set_gl_attribute :: proc(attr: GL_Attribute, value: i32) -> bool {
	sdl_attr: sdl.GLattr
	switch attr {
	case .Context_Profile_Mask:
		sdl_attr = .CONTEXT_PROFILE_MASK
	case .Context_Major_Version:
		sdl_attr = .CONTEXT_MAJOR_VERSION
	case .Context_Minor_Version:
		sdl_attr = .CONTEXT_MINOR_VERSION
	}
	return sdl.GL_SetAttribute(sdl_attr, value) == 0
}

sdl_set_swap_interval :: proc(interval: i32) -> bool {
	return sdl.GL_SetSwapInterval(interval) == 0
}

sdl_swap_window :: proc(handle: rawptr) {
	sdl.GL_SwapWindow(cast(^sdl.Window)handle)
}

sdl_get_gl_proc_address :: proc() -> GL_Set_Proc_Address_Type {
	return sdl.gl_set_proc_address
}

sdl_destroy_gl_context :: proc(gl_context: rawptr) {
	gl_context := sdl.GLContext(gl_context)
	sdl.GL_DeleteContext(gl_context)
}

create_sdl_window_api :: proc() -> Window_API {
	return Window_API {
		init = sdl_window_init,
		deinit = sdl_window_deinit,
		create_window = sdl_create_window,
		destroy_window = sdl_destroy_window,
		create_gl_context = sdl_create_gl_context,
		make_gl_current = sdl_make_gl_current,
		set_gl_attribute = sdl_set_gl_attribute,
		set_swap_interval = sdl_set_swap_interval,
		swap_window = sdl_swap_window,
		get_gl_proc_address = sdl_get_gl_proc_address,
		destroy_gl_context = sdl_destroy_gl_context,
	}
}

create_sdl_platform_api :: proc() -> Platform_API {
	return Platform_API {
		get_perf_counter = sdl_get_perf_counter,
		get_perf_freq = sdl_get_perf_freq,
		get_clipboard_text = sdl_get_clipboard_text,
		set_clipboard_text = sdl_set_clipboard_text,
		poll_events = sdl_poll_events,
	}
}

sdl_key_to_ui_key :: proc(sdl_key: sdl.Keycode) -> base.Key {
	key := base.Key.Unknown
	// TODO(Thomas): Complete more of this switch
	// TODO(Thomas): What about a table instead of a giant switch like this?
	#partial switch sdl_key {
	case .ESCAPE:
		key = base.Key.Escape
	case .TAB:
		key = base.Key.Tab
	case .RETURN:
		key = base.Key.Return
	case .HOME:
		key = base.Key.Home
	case .END:
		key = base.Key.End
	case .PAGEUP:
		key = base.Key.Page_Up
	case .PAGEDOWN:
		key = base.Key.Page_Down
	case .DELETE:
		key = base.Key.Delete
	case .INSERT:
		key = base.Key.Insert
	case .UP:
		key = base.Key.Up
	case .DOWN:
		key = base.Key.Down
	case .LEFT:
		key = base.Key.Left
	case .RIGHT:
		key = base.Key.Right
	case .LSHIFT:
		key = base.Key.Left_Shift
	case .RSHIFT:
		key = base.Key.Right_Shift
	case .BACKSPACE:
		key = base.Key.Backspace
	case .A:
		key = base.Key.A
	case .B:
		key = base.Key.B
	case .C:
		key = base.Key.C
	case .D:
		key = base.Key.D
	case .E:
		key = base.Key.E
	case .F:
		key = base.Key.F
	case .G:
		key = base.Key.G
	case .H:
		key = base.Key.H
	case .I:
		key = base.Key.I
	case .J:
		key = base.Key.J
	case .K:
		key = base.Key.K
	case .L:
		key = base.Key.L
	case .M:
		key = base.Key.M
	case .N:
		key = base.Key.N
	case .O:
		key = base.Key.O
	case .P:
		key = base.Key.P
	case .Q:
		key = base.Key.Q
	case .R:
		key = base.Key.R
	case .S:
		key = base.Key.S
	case .T:
		key = base.Key.T
	case .U:
		key = base.Key.U
	case .V:
		key = base.Key.V
	case .W:
		key = base.Key.W
	case .X:
		key = base.Key.X
	case .Y:
		key = base.Key.Y
	case .Z:
		key = base.Key.Z
	}
	return key
}

sdl_keymod_to_ui_keymod :: proc(sdl_key_mod: sdl.Keymod) -> base.Keymod_Set {
	key_mod := base.KMOD_NONE

	if .LSHIFT in sdl_key_mod {
		key_mod += base.KMOD_LSHIFT
	}
	if .RSHIFT in sdl_key_mod {
		key_mod += base.KMOD_RSHIFT
	}
	if .LCTRL in sdl_key_mod {
		key_mod += base.KMOD_LCTRL
	}
	if .RCTRL in sdl_key_mod {
		key_mod += base.KMOD_RCTRL
	}
	if .LALT in sdl_key_mod {
		key_mod += base.KMOD_LALT
	}
	if .RALT in sdl_key_mod {
		key_mod += base.KMOD_RALT
	}
	if .LGUI in sdl_key_mod {
		key_mod += base.KMOD_LGUI
	}
	if .RGUI in sdl_key_mod {
		key_mod += base.KMOD_RGUI
	}
	if .NUM in sdl_key_mod {
		key_mod += base.KMOD_NUM
	}
	if .CAPS in sdl_key_mod {
		key_mod += base.KMOD_CAPS
	}
	if .MODE in sdl_key_mod {
		key_mod += base.KMOD_MODE
	}

	return key_mod
}

sdl_poll_events :: proc(user_data: rawptr, on_event: proc(data: rawptr, event: base.Event)) {
	sdl_event: sdl.Event
	for sdl.PollEvent(&sdl_event) {
		event: base.Event
		valid := false

		#partial switch sdl_event.type {
		case .MOUSEMOTION:
			event = base.Mouse_Motion_Event {
				x = sdl_event.motion.x,
				y = sdl_event.motion.y,
			}
			valid = true
		case .MOUSEBUTTONDOWN, .MOUSEBUTTONUP:
			btn: base.Mouse_Button
			switch sdl_event.button.button {
			case sdl.BUTTON_LEFT:
				btn = .Left
			case sdl.BUTTON_RIGHT:
				btn = .Right
			case sdl.BUTTON_MIDDLE:
				btn = .Middle
			}
			event = base.Mouse_Button_Event {
				x      = sdl_event.button.x,
				y      = sdl_event.button.y,
				button = btn,
				down   = (sdl_event.type == .MOUSEBUTTONDOWN),
			}
			valid = true
		case .MOUSEWHEEL:
			event = base.Mouse_Wheel_Event {
				x = sdl_event.wheel.x,
				y = sdl_event.wheel.y,
			}
			valid = true
		case .KEYDOWN, .KEYUP:
			key := sdl_key_to_ui_key(sdl_event.key.keysym.sym)
			mod := sdl_keymod_to_ui_keymod(sdl_event.key.keysym.mod)
			event = base.Keyboard_Event {
				key  = key,
				mod  = mod,
				down = (sdl_event.type == .KEYDOWN),
			}
			valid = true
		// TODO(Thomas): Any possible non-copy solution here?
		// TODO(Thomas): This doesn't have the right lifetime
		// TODO(Thomas): Make sure we're dealing with cases of overflow properly
		case .TEXTINPUT:
			event = base.Text_Input_Event {
				text = sdl_event.text.text,
			}
			valid = true
		case .WINDOWEVENT:
			#partial switch sdl_event.window.event {
			case .SIZE_CHANGED:
				event = base.Window_Event {
					size_x = sdl_event.window.data1,
					size_y = sdl_event.window.data2,
				}
				valid = true
			}
		case .QUIT:
			event = base.Quit_Event{}
			valid = true
		}

		if valid {
			on_event(user_data, event)
		}
	}
}
