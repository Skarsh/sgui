package base

import "core:mem"

Clipboard_Platform_Error :: enum {
	None,
	Get_Failed,
	Set_Failed,
}

Clipboard_Error :: union #shared_nil {
	mem.Allocator_Error,
	Clipboard_Platform_Error,
}

Get_Clipboard_Text_Proc :: proc(allocator: mem.Allocator) -> (string, Clipboard_Error)
Set_Clipboard_Text_Proc :: proc(text: string, allocator: mem.Allocator) -> Clipboard_Error

Clipboard_Text_Procs :: struct {
	get_clipboard_text_proc: Get_Clipboard_Text_Proc,
	set_clipboard_text_proc: Set_Clipboard_Text_Proc,
}

Event :: union {
	Mouse_Motion_Event,
	Mouse_Button_Event,
	Mouse_Wheel_Event,
	Keyboard_Event,
	Text_Input_Event,
	Quit_Event,
	Window_Event,
}

Mouse_Motion_Event :: struct {
	x: i32,
	y: i32,
}

Mouse_Button_Event :: struct {
	x:      i32,
	y:      i32,
	button: Mouse_Button,
	down:   bool,
}

Mouse_Wheel_Event :: struct {
	x: i32,
	y: i32,
}

Keyboard_Event :: struct {
	key:    Key,
	mod:    Keymod_Set,
	down:   bool,
	repeat: bool,
}

TEXT_INPUT_EVENT_TEXT_SIZE :: 32
Text_Input_Event :: struct {
	text: [TEXT_INPUT_EVENT_TEXT_SIZE]u8,
}

Window_Event :: struct {
	size_x: i32,
	size_y: i32,
}

Quit_Event :: struct {}

Mouse_Button :: enum u32 {
	Unknown,
	Left,
	Right,
	Middle,
}

Mouse_Set :: distinct bit_set[Mouse_Button;u32]

Keymod_Flag :: enum u16 {
	LSHIFT   = 0x0,
	RSHIFT   = 0x1,
	LCTRL    = 0x6,
	RCTRL    = 0x7,
	LALT     = 0x8,
	RALT     = 0x9,
	LGUI     = 0xa,
	RGUI     = 0xb,
	NUM      = 0xc,
	CAPS     = 0xd,
	MODE     = 0xe,
	RESERVED = 0xf,
}

Keymod_Set :: distinct bit_set[Keymod_Flag;u16]

KMOD_NONE :: Keymod_Set{}
KMOD_LSHIFT :: Keymod_Set{.LSHIFT}
KMOD_RSHIFT :: Keymod_Set{.RSHIFT}
KMOD_LCTRL :: Keymod_Set{.LCTRL}
KMOD_RCTRL :: Keymod_Set{.RCTRL}
KMOD_LALT :: Keymod_Set{.LALT}
KMOD_RALT :: Keymod_Set{.RALT}
KMOD_LGUI :: Keymod_Set{.LGUI}
KMOD_RGUI :: Keymod_Set{.RGUI}
KMOD_NUM :: Keymod_Set{.NUM}
KMOD_CAPS :: Keymod_Set{.CAPS}
KMOD_MODE :: Keymod_Set{.MODE}
KMOD_RESERVED :: Keymod_Set{.RESERVED}
KMOD_CTRL :: Keymod_Set{.LCTRL, .RCTRL}
KMOD_SHIFT :: Keymod_Set{.LSHIFT, .RSHIFT}
KMOD_ALT :: Keymod_Set{.LALT, .RALT}
KMOD_GUI :: Keymod_Set{.LGUI, .RGUI}


// These are taken from SDL3 keycodes https://wiki.libsdl.org/SDL3/SDL_Keycode
Key :: enum u32 {
	Unknown,
	Return,
	Escape,
	Backspace,
	Tab,
	Space,
	Exclaim,
	Dbl_Apostrophe,
	Hash,
	Dollar,
	Ampersand,
	Apostrophe,
	Left_Paren,
	Right_Paren,
	Asterisk,
	Plus,
	Comma,
	Minus,
	Period,
	Slash,
	Num_0,
	Num_1,
	Num_2,
	Num_3,
	Num_4,
	Num_5,
	Num_6,
	Num_7,
	Num_8,
	Num_9,
	Colon,
	Semicolon,
	Less,
	Equals,
	Greater,
	Question,
	At,
	Left_Bracket,
	Back_Slash,
	Right_Bracket,
	Caret,
	Underscore,
	Grave,
	A,
	B,
	C,
	D,
	E,
	F,
	G,
	H,
	I,
	J,
	K,
	L,
	M,
	N,
	O,
	P,
	Q,
	R,
	S,
	T,
	U,
	V,
	W,
	X,
	Y,
	Z,
	Left_Brace,
	Pipe,
	Right_Brace,
	Tilde,
	Delete,
	Plus_Minus,
	Capslock,
	F1,
	F2,
	F3,
	F4,
	F5,
	F6,
	F7,
	F8,
	F9,
	F10,
	F11,
	F12,
	Print_Screen,
	Scroll_Lock,
	Pause,
	Insert,
	Home,
	Page_Up,
	End,
	Page_Down,
	Right,
	Left,
	Down,
	Up,
	Left_Ctrl,
	Left_Shift,
	Left_Alt,
	Left_GUI,
	Right_Ctrl,
	Right_Shift,
	Right_Alt,
	Right_GUI,
	// Continue here
}

// TODO(Thomas): This has a limitation of only being able to represent 128 keys,
// since 128-bits is the highest number of bits an integer value can have in Odin.
// If we want to use a bit_set for a more complete Key enumeration, we would have
// go for another solution (e.g. core:container/bit_array?), but this works for now.
Key_Set :: distinct bit_set[Key]

Text_Input_Buffer :: struct {
	data: [256]u8,
	len:  int,
}

Input :: struct {
	// Mouse
	mouse_pos:            Vector2i32,
	mouse_delta:          Vector2i32,
	has_mouse_pos:        bool,
	scroll_delta:         Vector2i32,
	mouse_down_bits:      Mouse_Set,
	mouse_pressed_bits:   Mouse_Set,
	mouse_released_bits:  Mouse_Set,
	// Keys
	key_down_bits:        Key_Set,
	key_pressed_bits:     Key_Set,
	key_repeated_bits:    Key_Set,
	key_released_bits:    Key_Set,
	keymod_down_bits:     Keymod_Set,
	// Text input
	text_input:           Text_Input_Buffer,
	// Clipboard
	clipboard_text_procs: Clipboard_Text_Procs,
}

handle_mouse_move :: proc(input: ^Input, x, y: i32) {
	new_pos := Vector2i32{x, y}
	if input.has_mouse_pos {
		input.mouse_delta += new_pos - input.mouse_pos
	}
	input.mouse_pos = new_pos
	input.has_mouse_pos = true
}

handle_mouse_down :: proc(input: ^Input, x, y: i32, btn: Mouse_Button) {
	handle_mouse_move(input, x, y)
	input.mouse_down_bits += {btn}
	input.mouse_pressed_bits += {btn}
}

handle_scroll :: proc(input: ^Input, x, y: i32) {
	input.scroll_delta.x += x
	input.scroll_delta.y += y
}

handle_mouse_up :: proc(input: ^Input, x, y: i32, btn: Mouse_Button) {
	handle_mouse_move(input, x, y)
	input.mouse_down_bits -= {btn}
	input.mouse_released_bits += {btn}
}

set_keymods :: proc(input: ^Input, keymod: Keymod_Set) {
	input.keymod_down_bits = keymod
}

handle_key_down :: proc(input: ^Input, key: Key, repeat := false) {
	if repeat {
		input.key_repeated_bits += {key}
	} else {
		input.key_pressed_bits += {key}
	}
	input.key_down_bits += {key}
}

handle_key_up :: proc(input: ^Input, key: Key) {
	input.key_down_bits -= {key}
	input.key_released_bits += {key}
}

@(require_results)
handle_text :: proc(input: ^Input, text: string) -> (ok: bool) {
	text_input := &input.text_input
	available := len(text_input.data) - text_input.len

	if len(text) <= available {
		copy(text_input.data[text_input.len:], text)
		text_input.len += len(text)
		ok = true
	}

	return
}

@(require_results)
is_mouse_down :: proc(input: Input, mouse: Mouse_Button) -> bool {
	return mouse in input.mouse_down_bits
}

@(require_results)
is_mouse_pressed :: proc(input: Input, mouse: Mouse_Button) -> bool {
	return mouse in input.mouse_pressed_bits
}

@(require_results)
is_mouse_released :: proc(input: Input, mouse: Mouse_Button) -> bool {
	return mouse in input.mouse_released_bits
}

@(require_results)
is_key_down :: proc(input: Input, key: Key) -> bool {
	return key in input.key_down_bits
}

@(require_results)
is_key_pressed :: proc(input: Input, key: Key) -> bool {
	return key in input.key_pressed_bits
}

@(require_results)
is_key_repeated :: proc(input: Input, key: Key) -> bool {
	return key in input.key_repeated_bits
}

@(require_results)
is_key_pressed_or_repeated :: proc(input: Input, key: Key) -> bool {
	return key in (input.key_pressed_bits | input.key_repeated_bits)
}

@(require_results)
is_key_released :: proc(input: Input, key: Key) -> bool {
	return key in input.key_released_bits
}

@(require_results)
is_keymod_down :: proc(keymod_set: Keymod_Set, keymod: Keymod_Flag) -> bool {
	return keymod in keymod_set
}

@(require_results)
is_shift_down :: proc(keymod_set: Keymod_Set) -> bool {
	return is_keymod_down(keymod_set, .LSHIFT) || is_keymod_down(keymod_set, .RSHIFT)
}

@(require_results)
is_ctrl_down :: proc(keymod_set: Keymod_Set) -> bool {
	return is_keymod_down(keymod_set, .LCTRL) || is_keymod_down(keymod_set, .RCTRL)
}

@(require_results)
is_alt_down :: proc(keymod_set: Keymod_Set) -> bool {
	return is_keymod_down(keymod_set, .LALT) || is_keymod_down(keymod_set, .RALT)
}

@(require_results)
is_gui_down :: proc(keymod_set: Keymod_Set) -> bool {
	return is_keymod_down(keymod_set, .LGUI) || is_keymod_down(keymod_set, .RGUI)
}

clear_input :: proc(input: ^Input) {
	input.key_pressed_bits = {}
	input.key_repeated_bits = {}
	input.key_released_bits = {}
	input.mouse_pressed_bits = {}
	input.mouse_released_bits = {}
	input.mouse_delta = {}
	input.scroll_delta = {}
	input.text_input.len = 0
}

set_clipboard_text_procs :: proc(input: ^Input, clipboard_text_procs: Clipboard_Text_Procs) {
	input.clipboard_text_procs = clipboard_text_procs
}

@(require_results)
make_text_input_event :: proc(text: string) -> Text_Input_Event {
	assert(len(text) < TEXT_INPUT_EVENT_TEXT_SIZE)
	event: Text_Input_Event
	copy(event.text[:], text)
	return event
}

@(require_results)
apply_input_event :: proc(input: ^Input, event: Event) -> bool {
	ok := true
	switch e in event {
	case Mouse_Motion_Event:
		handle_mouse_move(input, e.x, e.y)
	case Mouse_Button_Event:
		if e.down {
			handle_mouse_down(input, e.x, e.y, e.button)
		} else {
			handle_mouse_up(input, e.x, e.y, e.button)
		}
	case Mouse_Wheel_Event:
		handle_scroll(input, e.x, e.y)
	case Keyboard_Event:
		set_keymods(input, e.mod)
		if e.down {
			handle_key_down(input, e.key, e.repeat)
		} else {
			handle_key_up(input, e.key)
		}
	case Text_Input_Event:
		text := e.text
		n := 0
		for n < len(text) && text[n] != 0 {
			n += 1
		}
		ok = handle_text(input, string(text[:n]))
	case Window_Event, Quit_Event:
	}

	return ok
}
