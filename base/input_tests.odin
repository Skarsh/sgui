package base

import "core:testing"

@(private = "file")
Expected_Input :: struct {
	mouse_pos:      Vector2i32,
	scroll_delta:   Vector2i32,
	mouse_down:     Mouse_Set,
	mouse_pressed:  Mouse_Set,
	mouse_released: Mouse_Set,
	key_down:       Key_Set,
	key_pressed:    Key_Set,
	key_repeated:   Key_Set,
	key_released:   Key_Set,
	keymod_down:    Keymod_Set,
	text:           string,
}

@(private = "file")
check_input :: proc(
	t: ^testing.T,
	events: []Event,
	expected: Expected_Input,
	loc := #caller_location,
) {
	input: Input
	for event in events {
		testing.expect(t, apply_input_event(&input, event), loc = loc)
	}

	actual := Expected_Input {
		mouse_pos      = input.mouse_pos,
		scroll_delta   = input.scroll_delta,
		mouse_down     = input.mouse_down_bits,
		mouse_pressed  = input.mouse_pressed_bits,
		mouse_released = input.mouse_released_bits,
		key_down       = input.key_down_bits,
		key_pressed    = input.key_pressed_bits,
		key_repeated   = input.key_repeated_bits,
		key_released   = input.key_released_bits,
		keymod_down    = input.keymod_down_bits,
		text           = string(input.text_input.data[:input.text_input.len]),
	}
	testing.expect_value(t, actual, expected, loc = loc)
}

@(test)
test_apply_input_event_mouse :: proc(t: ^testing.T) {
	check_input(t, {Mouse_Motion_Event{10, 20}}, {mouse_pos = {10, 20}})

	check_input(
		t,
		{Mouse_Button_Event{30, 40, .Left, true}},
		{mouse_pos = {30, 40}, mouse_down = {.Left}, mouse_pressed = {.Left}},
	)

	// Press + release
	check_input(
		t,
		{Mouse_Button_Event{30, 40, .Left, true}, Mouse_Button_Event{35, 45, .Left, false}},
		{mouse_pos = {35, 45}, mouse_pressed = {.Left}, mouse_released = {.Left}},
	)

	// Scroll accumulates
	check_input(t, {Mouse_Wheel_Event{0, 2}, Mouse_Wheel_Event{1, -1}}, {scroll_delta = {1, 1}})
}

@(test)
test_apply_input_event_keyboard :: proc(t: ^testing.T) {
	check_input(
		t,
		{Keyboard_Event{key = .A, mod = KMOD_LCTRL, down = true}},
		{key_down = {.A}, key_pressed = {.A}, keymod_down = KMOD_LCTRL},
	)

	// Repeat sets key_repeated + key_down, without setting key_pressed.
	check_input(
		t,
		{Keyboard_Event{key = .A, down = true, repeat = true}},
		{key_down = {.A}, key_repeated = {.A}},
	)

	// Press + release clears down & updates modifiers, keeps pressed & released.
	check_input(
		t,
		{
			Keyboard_Event{key = .A, mod = KMOD_LCTRL, down = true},
			Keyboard_Event{key = .A, mod = KMOD_NONE, down = false},
		},
		{key_pressed = {.A}, key_released = {.A}},
	)
}

@(test)
test_clear_input_resets_per_frame_keys :: proc(t: ^testing.T) {
	input: Input
	_ = apply_input_event(&input, Keyboard_Event{key = .Backspace, down = true, repeat = true})
	testing.expect(t, !is_key_pressed(input, .Backspace))
	testing.expect(t, is_key_repeated(input, .Backspace))
	testing.expect(t, is_key_pressed_or_repeated(input, .Backspace))

	clear_input(&input)
	testing.expect(t, !is_key_repeated(input, .Backspace))
	testing.expect(t, !is_key_pressed_or_repeated(input, .Backspace))
	testing.expect(t, is_key_down(input, .Backspace))
}
