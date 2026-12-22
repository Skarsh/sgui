package backend

import "core:mem"
import "core:strings"

import sdl "vendor:sdl2"

import "../base"

@(require_results)
sdl_get_perf_counter :: proc() -> u64 {
	return sdl.GetPerformanceCounter()
}

@(require_results)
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

@(private = "file")
SDL_Key_Mapping :: struct {
	sdl_key: sdl.Keycode,
	ui_key:  base.Key,
}

// Matches base.Key, omitting SDL3-only keys without SDL2 Keycode entries
// (Left_Brace, Pipe, Right_Brace, Tilde, Plus_Minus).
@(private = "file", rodata)
sdl_key_table := [?]SDL_Key_Mapping {
	{.RETURN, .Return},
	{.ESCAPE, .Escape},
	{.BACKSPACE, .Backspace},
	{.TAB, .Tab},
	{.SPACE, .Space},
	{.EXCLAIM, .Exclaim},
	{.QUOTEDBL, .Dbl_Apostrophe},
	{.HASH, .Hash},
	{.DOLLAR, .Dollar},
	{.AMPERSAND, .Ampersand},
	{.QUOTE, .Apostrophe},
	{.LEFTPAREN, .Left_Paren},
	{.RIGHTPAREN, .Right_Paren},
	{.ASTERISK, .Asterisk},
	{.PLUS, .Plus},
	{.COMMA, .Comma},
	{.MINUS, .Minus},
	{.PERIOD, .Period},
	{.SLASH, .Slash},
	{.NUM0, .Num_0},
	{.NUM1, .Num_1},
	{.NUM2, .Num_2},
	{.NUM3, .Num_3},
	{.NUM4, .Num_4},
	{.NUM5, .Num_5},
	{.NUM6, .Num_6},
	{.NUM7, .Num_7},
	{.NUM8, .Num_8},
	{.NUM9, .Num_9},
	{.COLON, .Colon},
	{.SEMICOLON, .Semicolon},
	{.LESS, .Less},
	{.EQUALS, .Equals},
	{.GREATER, .Greater},
	{.QUESTION, .Question},
	{.AT, .At},
	{.LEFTBRACKET, .Left_Bracket},
	{.BACKSLASH, .Back_Slash},
	{.RIGHTBRACKET, .Right_Bracket},
	{.CARET, .Caret},
	{.UNDERSCORE, .Underscore},
	{.BACKQUOTE, .Grave},
	{.A, .A},
	{.B, .B},
	{.C, .C},
	{.D, .D},
	{.E, .E},
	{.F, .F},
	{.G, .G},
	{.H, .H},
	{.I, .I},
	{.J, .J},
	{.K, .K},
	{.L, .L},
	{.M, .M},
	{.N, .N},
	{.O, .O},
	{.P, .P},
	{.Q, .Q},
	{.R, .R},
	{.S, .S},
	{.T, .T},
	{.U, .U},
	{.V, .V},
	{.W, .W},
	{.X, .X},
	{.Y, .Y},
	{.Z, .Z},
	{.DELETE, .Delete},
	{.CAPSLOCK, .Capslock},
	{.F1, .F1},
	{.F2, .F2},
	{.F3, .F3},
	{.F4, .F4},
	{.F5, .F5},
	{.F6, .F6},
	{.F7, .F7},
	{.F8, .F8},
	{.F9, .F9},
	{.F10, .F10},
	{.F11, .F11},
	{.F12, .F12},
	{.PRINTSCREEN, .Print_Screen},
	{.SCROLLLOCK, .Scroll_Lock},
	{.PAUSE, .Pause},
	{.INSERT, .Insert},
	{.HOME, .Home},
	{.PAGEUP, .Page_Up},
	{.END, .End},
	{.PAGEDOWN, .Page_Down},
	{.RIGHT, .Right},
	{.LEFT, .Left},
	{.DOWN, .Down},
	{.UP, .Up},
	{.LCTRL, .Left_Ctrl},
	{.LSHIFT, .Left_Shift},
	{.LALT, .Left_Alt},
	{.LGUI, .Left_GUI},
	{.RCTRL, .Right_Ctrl},
	{.RSHIFT, .Right_Shift},
	{.RALT, .Right_Alt},
	{.RGUI, .Right_GUI},
}

sdl_key_to_ui_key :: proc(sdl_key: sdl.Keycode) -> base.Key {
	key := base.Key.Unknown
	for entry in sdl_key_table {
		if entry.sdl_key == sdl_key {
			key = entry.ui_key
			break
		}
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
				key    = key,
				mod    = mod,
				down   = (sdl_event.type == .KEYDOWN),
				repeat = sdl_event.key.repeat != 0,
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
