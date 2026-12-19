package ui

import "core:testing"

import base "../base"
import textpkg "../text"

// TODO(Thomas): Widget and interaction tests in this file might/should be
// covered by the upcoming deterministic simulation and replay system.

@(private = "file")
first_text_draw_x :: proc(ctx: ^Context) -> (x: f32, found: bool) {
	for cmd in draw_commands(ctx) {
		if text_cmd, ok := cmd.command.(Command_Text); ok {
			return text_cmd.x, true
		}
	}
	return 0, false
}

@(test)
test_text_input_scrolls_horizontally_to_keep_caret_in_view :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	storage: [64]u8
	buf := textpkg.make_fixed_text_buffer(storage[:], "012345678901234")
	input_style := Style{width = 100, height = 20, padding = 0}

	run_frame :: proc(ctx: ^Context, buf: ^textpkg.Text_Buffer, style: Style) {
		begin(ctx)
		_ = text_input(ctx, buf, style, id = "input")
		end(ctx)
	}

	// Frame 1: initial render, text starts at x = 0 (no scroll).
	run_frame(ctx, &buf, input_style)
	x0, ok0 := first_text_draw_x(ctx)
	testing.expect(t, ok0, "expected a text draw command")
	testing.expect_value(t, x0, f32(0))

	// Frame 2: click to focus and press End -> caret moves to 150px,
	// viewport scrolls right by 50px so text draws at x = -50.
	_ = base.apply_input_event(&env.input, base.Mouse_Button_Event{x = 5, y = 5, button = .Left, down = true})
	_ = base.apply_input_event(&env.input, base.Mouse_Button_Event{x = 5, y = 5, button = .Left, down = false})
	_ = base.apply_input_event(&env.input, base.Keyboard_Event{key = .End, down = true})
	run_frame(ctx, &buf, input_style)
	x1, ok1 := first_text_draw_x(ctx)
	testing.expect(t, ok1, "expected a text draw command")
	testing.expect_value(t, x1, f32(-50))

	// Frame 3: press Home -> caret returns to 0px, viewport scrolls back to x = 0.
	_ = base.apply_input_event(&env.input, base.Keyboard_Event{key = .Home, down = true})
	run_frame(ctx, &buf, input_style)
	x2, ok2 := first_text_draw_x(ctx)
	testing.expect(t, ok2, "expected a text draw command")
	testing.expect_value(t, x2, f32(0))
}
