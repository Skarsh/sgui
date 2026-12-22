package base

import "core:testing"

@(private = "file")
Expected_Input :: struct {
	mouse_pos:      Vector2i32,
	mouse_delta:    Vector2i32,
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
expect_input :: proc(
	t: ^testing.T,
	input: ^Input,
	expected: Expected_Input,
	loc := #caller_location,
) {
	actual := Expected_Input {
		mouse_pos      = input.mouse_pos,
		mouse_delta    = input.mouse_delta,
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
	expect_input(t, &input, expected, loc = loc)
}

@(test)
test_apply_input_event_mouse :: proc(t: ^testing.T) {
	// First motion sets mouse_pos without an initial jump in mouse_delta.
	check_input(t, {Mouse_Motion_Event{10, 20}}, {mouse_pos = {10, 20}, mouse_delta = {0, 0}})

	// Subsequent motions accumulate mouse_delta across events in the same frame.
	check_input(
		t,
		{Mouse_Motion_Event{10, 20}, Mouse_Motion_Event{25, 15}, Mouse_Motion_Event{30, 20}},
		{mouse_pos = {30, 20}, mouse_delta = {20, 0}},
	)

	check_input(
		t,
		{Mouse_Button_Event{30, 40, .Left, true}},
		{mouse_pos = {30, 40}, mouse_down = {.Left}, mouse_pressed = {.Left}},
	)

	// Press + release
	check_input(
		t,
		{Mouse_Button_Event{30, 40, .Left, true}, Mouse_Button_Event{35, 45, .Left, false}},
		{
			mouse_pos = {35, 45},
			mouse_delta = {5, 5},
			mouse_pressed = {.Left},
			mouse_released = {.Left},
		},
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
test_clear_input_resets_per_frame_state :: proc(t: ^testing.T) {
	input: Input
	events := []Event {
		Keyboard_Event{key = .Backspace, down = true, repeat = true},
		Mouse_Motion_Event{100, 100},
		Mouse_Motion_Event{115, 90},
	}
	for event in events {
		_ = apply_input_event(&input, event)
	}
	testing.expect(t, !is_key_pressed(input, .Backspace))
	testing.expect(t, is_key_repeated(input, .Backspace))
	testing.expect(t, is_key_pressed_or_repeated(input, .Backspace))
	expect_input(
		t,
		&input,
		{
			mouse_pos = {115, 90},
			mouse_delta = {15, -10},
			key_down = {.Backspace},
			key_repeated = {.Backspace},
		},
	)

	// Per-frame flags and mouse_delta clear, held state and mouse_pos survive.
	clear_input(&input)
	testing.expect(t, !is_key_pressed_or_repeated(input, .Backspace))
	expect_input(t, &input, {mouse_pos = {115, 90}, key_down = {.Backspace}})

	// Next frame's motion computes delta relative to the preserved mouse_pos.
	_ = apply_input_event(&input, Mouse_Motion_Event{120, 95})
	expect_input(t, &input, {mouse_pos = {120, 95}, mouse_delta = {5, 5}, key_down = {.Backspace}})
}
