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
	input_style := Style {
		width   = 100,
		height  = 20,
		padding = 0,
	}

	run_frame :: proc(ctx: ^Context, buf: ^textpkg.Text_Buffer, style: Style) {
		begin(ctx)
		_ = text_input(ctx, buf, style, id = "input")
		end(ctx)
		base.clear_input(ctx.interaction.input)
	}

	// Frame 1: initial render, text starts at x = 0 (no scroll).
	run_frame(ctx, &buf, input_style)
	x0, ok0 := first_text_draw_x(ctx)
	testing.expect(t, ok0, "expected a text draw command")
	testing.expect_value(t, x0, f32(0))

	// Frame 2: click to focus and press End -> caret moves to 150px,
	// viewport scrolls right by 50px so text draws at x = -50.
	_ = base.apply_input_event(
		&env.input,
		base.Mouse_Button_Event{x = 5, y = 5, button = .Left, down = true},
	)
	_ = base.apply_input_event(
		&env.input,
		base.Mouse_Button_Event{x = 5, y = 5, button = .Left, down = false},
	)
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

@(private = "file")
collect_rect_commands :: proc(ctx: ^Context, buf: []Command_Rect) -> []Command_Rect {
	count := 0
	for cmd in draw_commands(ctx) {
		if rect_cmd, ok := cmd.command.(Command_Rect); ok {
			if count < len(buf) {
				buf[count] = rect_cmd
			}
			count += 1
		}
	}
	return buf[:min(count, len(buf))]
}

@(private = "file")
send_mouse_button :: proc(input: ^base.Input, x, y: i32, down: bool) {
	_ = base.apply_input_event(
		input,
		base.Mouse_Button_Event{x = x, y = y, button = .Left, down = down},
	)
}

@(private = "file")
send_mouse_move :: proc(input: ^base.Input, x, y: i32) {
	_ = base.apply_input_event(input, base.Mouse_Motion_Event{x = x, y = y})
}

@(private = "file")
send_key_event :: proc(
	input: ^base.Input,
	key: base.Key,
	down: bool,
	mod: base.Keymod_Set = {},
	repeat: bool = false,
) {
	_ = base.apply_input_event(
		input,
		base.Keyboard_Event{key = key, mod = mod, down = down, repeat = repeat},
	)
}

@(private = "file")
send_key :: proc(input: ^base.Input, key: base.Key, mod: base.Keymod_Set = {}) {
	send_key_event(input, key, true, mod)
	send_key_event(input, key, false, mod)
}

@(private = "file")
run_slider_frame :: proc(
	ctx: ^Context,
	val: ^f32,
	style: Slider_Style,
	axis: base.Axis2 = .X,
	step: f32 = 0,
	id: string = "slider",
) -> Comm {
	begin(ctx)
	comm := slider(ctx, val, 0, 100, axis, style = style, step = step, id = id)
	end(ctx)
	base.clear_input(ctx.interaction.input)
	return comm
}

@(test)
test_slider_fill_tracks_thumb_center_and_hides_at_zero :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	track_bg := base.fill_color(40, 40, 45)
	fill_bg := base.fill_color(60, 140, 230)
	thumb_bg := base.fill_color(240, 240, 240)
	style := Slider_Style {
		root = {width = 200},
		track = {height = 8, bg = track_bg, radius = 4},
		fill = {bg = fill_bg},
		thumb = {width = 20, height = 20, bg = thumb_bg, radius = 10},
	}

	buf: [8]Command_Rect
	val: f32 = 50

	// 50%: draw order is track, fill, thumb. Fill ends at thumb center (x = 100) and inherits track radius.
	run_slider_frame(ctx, &val, style)
	if rects := collect_rect_commands(ctx, buf[:]); testing.expect_value(t, len(rects), 3) {
		testing.expect_value(t, rects[0].fill, track_bg)
		testing.expect_value(t, rects[0].rect, base.Rect{0, 6, 200, 8})
		testing.expect_value(t, rects[1].fill, fill_bg)
		testing.expect_value(t, rects[1].rect, base.Rect{0, 6, 100, 8})
		testing.expect_value(t, rects[1].border_radius, base.Vec4{4, 4, 4, 4})
		testing.expect_value(t, rects[2].fill, thumb_bg)
		testing.expect_value(t, rects[2].rect, base.Rect{90, 0, 20, 20})
	}

	// 0%: no fill command emitted.
	val = 0
	run_slider_frame(ctx, &val, style)
	if rects := collect_rect_commands(ctx, buf[:]); testing.expect_value(t, len(rects), 2) {
		testing.expect_value(t, rects[0].fill, track_bg)
		testing.expect_value(t, rects[1].fill, thumb_bg)
		testing.expect_value(t, rects[1].rect, base.Rect{0, 0, 20, 20})
	}

	// 100%: fill reaches thumb center at x = 190.
	val = 100
	run_slider_frame(ctx, &val, style)
	if rects := collect_rect_commands(ctx, buf[:]); testing.expect_value(t, len(rects), 3) {
		testing.expect_value(t, rects[1].rect, base.Rect{0, 6, 190, 8})
		testing.expect_value(t, rects[2].rect, base.Rect{180, 0, 20, 20})
	}
}

@(test)
test_slider_hitbox_accepts_clicks_above_thin_track_and_on_fill :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	style := Slider_Style {
		root = {width = 200},
		track = {height = 8},
		thumb = {width = 20, height = 20},
	}

	val: f32 = 50
	testing.expect(t, !run_slider_frame(ctx, &val, style).changed)

	// Click at (145, 1): above the 8px visual track (y = 6..14), inside the 20px root hit-box -> 75%.
	send_mouse_button(&env.input, 145, 1, true)
	testing.expect(t, run_slider_frame(ctx, &val, style).changed)
	testing.expect_value(t, val, f32(75))

	// Holding at the same spot does not report changed again.
	testing.expect(t, !run_slider_frame(ctx, &val, style).changed)

	// Release, then click on the filled track at (55, 10) -> 25%.
	send_mouse_button(&env.input, 145, 1, false)
	testing.expect(t, !run_slider_frame(ctx, &val, style).changed)
	send_mouse_button(&env.input, 55, 10, true)
	testing.expect(t, run_slider_frame(ctx, &val, style).changed)
	testing.expect_value(t, val, f32(25))
}

@(test)
test_slider_vertical_fill_and_transparent_fill_opt_out :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	buf: [8]Command_Rect
	val: f32 = 25
	vert_style := Slider_Style {
		root = {height = 200},
		track = {width = 8},
		thumb = {width = 20, height = 20},
	}

	// Vertical slider is bottom-up: 25% puts thumb at y = 135..155 and fill growing up from y = 200 to 145.
	run_slider_frame(ctx, &val, vert_style, axis = .Y, id = "vert")
	if rects := collect_rect_commands(ctx, buf[:]); testing.expect_value(t, len(rects), 3) {
		testing.expect_value(t, rects[0].rect, base.Rect{6, 0, 8, 200})
		testing.expect_value(t, rects[1].rect, base.Rect{6, 145, 8, 55})
		testing.expect_value(t, rects[2].rect, base.Rect{0, 135, 20, 20})
	}

	// Clicking near the top (y = 55) sets a high value (75%).
	send_mouse_button(&env.input, 10, 55, true)
	testing.expect(t, run_slider_frame(ctx, &val, vert_style, axis = .Y, id = "vert").changed)
	testing.expect_value(t, val, f32(75))

	// Transparent fill (used by scrollbar) omits the fill command entirely.
	run_slider_frame(
		ctx,
		&val,
		{
			root = {width = 200},
			track = {height = 20},
			fill = {bg = base.TRANSPARENT},
			thumb = {width = 20, height = 20},
		},
		id = "no_fill",
	)
	testing.expect_value(t, len(collect_rect_commands(ctx, buf[:])), 2)
}

@(test)
test_null_key_child_does_not_steal_click_from_keyed_parent :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	run_frame :: proc(ctx: ^Context) -> Comm {
		begin(ctx)
		comm := begin_container(
			ctx,
			{width = 100, height = 40, capabilities = Capability_Flags{.Clickable}},
			id = "parent",
		)
		_ = open_element(
			ctx,
			ui_key_null(),
			{
				width = 100,
				height = 40,
				bg = base.fill_color(80, 80, 80),
				capabilities = Capability_Flags{.Clickable, .Hot_Animation},
			},
		)
		close_element(ctx)
		end_container(ctx)
		end(ctx)
		base.clear_input(ctx.interaction.input)
		return comm
	}

	_ = run_frame(ctx)
	send_mouse_button(&env.input, 50, 20, true)
	testing.expect(
		t,
		run_frame(ctx).held,
		"expected keyed parent to receive press through null-key child",
	)
}

@(test)
test_checkbox_reports_changed_on_toggle :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	checked := false
	run_frame :: proc(ctx: ^Context, checked: ^bool) -> Comm {
		begin(ctx)
		comm := checkbox(ctx, checked, Shape_Data{}, id = "cb")
		end(ctx)
		base.clear_input(ctx.interaction.input)
		return comm
	}

	testing.expect(t, !run_frame(ctx, &checked).changed)

	send_mouse_button(&env.input, 10, 10, true)
	testing.expect(t, !run_frame(ctx, &checked).changed)

	send_mouse_button(&env.input, 10, 10, false)
	testing.expect(t, run_frame(ctx, &checked).changed)
	testing.expect(t, checked)

	testing.expect(t, !run_frame(ctx, &checked).changed)
}

@(test)
test_slider_step_quantization :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	style := Slider_Style {
		root = {width = 200},
		track = {height = 8},
		thumb = {width = 20, height = 20},
	}

	val: f32 = 50
	_ = run_slider_frame(ctx, &val, style, step = 10)

	// x = 140 -> raw 72.2 -> snaps to 70.
	send_mouse_button(&env.input, 140, 10, true)
	testing.expect(t, run_slider_frame(ctx, &val, style, step = 10).changed)
	testing.expect_value(t, val, f32(70))

	// Drag to x = 143 -> raw 73.9 -> stays snapped at 70, changed is false.
	send_mouse_move(&env.input, 143, 10)
	testing.expect(t, !run_slider_frame(ctx, &val, style, step = 10).changed)
	testing.expect_value(t, val, f32(70))

	// Drag to x = 147 -> raw 76.1 -> snaps to 80, changed is true.
	send_mouse_move(&env.input, 147, 10)
	testing.expect(t, run_slider_frame(ctx, &val, style, step = 10).changed)
	testing.expect_value(t, val, f32(80))
}

@(test)
test_slider_thumb_grab_preserves_offset_without_jumping :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	// 300px root with 100px wide thumb (like a scrollbar) -> travel_len = 200.
	style := Slider_Style {
		root = {width = 300},
		track = {height = 20},
		thumb = {width = 100, height = 20},
	}

	// Start at 25% -> thumb sits at x = 50..150.
	val: f32 = 25
	_ = run_slider_frame(ctx, &val, style)

	// Press off-center inside thumb (x = 130): should NOT jump.
	send_mouse_button(&env.input, 130, 10, true)
	testing.expect(t, !run_slider_frame(ctx, &val, style).changed)
	testing.expect_value(t, val, f32(25))

	// Drag +20px right to x = 150 -> value moves +10% to 35%.
	send_mouse_move(&env.input, 150, 10)
	testing.expect(t, run_slider_frame(ctx, &val, style).changed)
	testing.expect_value(t, val, f32(35))

	// Release, then click outside thumb on track (x = 200) -> jumps thumb center to x = 200 (75%).
	send_mouse_button(&env.input, 150, 10, false)
	_ = run_slider_frame(ctx, &val, style)
	send_mouse_button(&env.input, 200, 10, true)
	testing.expect(t, run_slider_frame(ctx, &val, style).changed)
	testing.expect_value(t, val, f32(75))
}

@(test)
test_tab_focus_cycling_focus_ring_and_keyboard_controls :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	Form_State :: struct {
		checked:    bool,
		slider_val: f32,
		text_buf:   textpkg.Text_Buffer,
	}
	Form_Comms :: struct {
		btn, cb, sld, txt: Comm,
	}

	text_storage: [32]u8
	state := Form_State {
		slider_val = 50,
		text_buf   = textpkg.make_fixed_text_buffer(text_storage[:], "hi"),
	}

	run_form :: proc(ctx: ^Context, s: ^Form_State) -> Form_Comms {
		begin(ctx)
		begin_container(ctx, {direction = .Column, gap = 8})
		btn := button(ctx, "Go", id = "btn")
		cb := checkbox(ctx, &s.checked, Shape_Data{}, id = "cb")
		sld := slider(
			ctx,
			&s.slider_val,
			0,
			100,
			.X,
			style = {root = {width = 200}},
			step = 5,
			id = "sld",
		)
		txt := text_input(ctx, &s.text_buf, {width = 120, height = 24}, id = "txt")
		end_container(ctx)
		end(ctx)
		base.clear_input(ctx.interaction.input)
		return Form_Comms{btn, cb, sld, txt}
	}

	has_focus_ring :: proc(ctx: ^Context) -> bool {
		for cmd in draw_commands(ctx) {
			if rect_cmd, ok := cmd.command.(Command_Rect); ok {
				if rect_cmd.border_fill == base.Fill(ctx.theme.focus_color) {
					return true
				}
			}
		}
		return false
	}

	// Initial frame has no focus ring.
	_ = run_form(ctx, &state)
	testing.expect(t, !has_focus_ring(ctx))

	// Tab focuses button with ring, Space clicks it.
	send_key(&env.input, .Tab)
	c := run_form(ctx, &state)
	testing.expect(t, c.btn.active)
	testing.expect(t, has_focus_ring(ctx))
	send_key(&env.input, .Space)
	testing.expect(t, run_form(ctx, &state).btn.clicked)

	// Tab focuses checkbox, Return toggles it, Return repeat does not re-toggle.
	send_key(&env.input, .Tab)
	testing.expect(t, run_form(ctx, &state).cb.active)
	send_key_event(&env.input, .Return, true)
	testing.expect(t, run_form(ctx, &state).cb.changed)
	testing.expect(t, state.checked)
	send_key_event(&env.input, .Return, true, repeat = true)
	testing.expect(t, !run_form(ctx, &state).cb.changed)
	testing.expect(t, state.checked)
	send_key_event(&env.input, .Return, false)
	_ = run_form(ctx, &state)

	// Tab focuses slider, arrow/repeat/Home/End keys step its value.
	send_key(&env.input, .Tab)
	testing.expect(t, run_form(ctx, &state).sld.active)

	Slider_Key_Step :: struct {
		key:      base.Key,
		mod:      base.Keymod_Set,
		repeat:   bool,
		expected: f32,
	}
	slider_steps := [?]Slider_Key_Step {
		{.Right, {}, false, 55},
		{.Right, {}, true, 60},
		{.Right, base.KMOD_LSHIFT, false, 100},
		{.Left, {}, false, 95},
		{.Left, {}, true, 90},
		{.Home, {}, false, 0},
		{.End, {}, false, 100},
	}
	for s in slider_steps {
		send_key_event(&env.input, s.key, true, s.mod, s.repeat)
		testing.expect(t, run_form(ctx, &state).sld.changed)
		testing.expect_value(t, state.slider_val, s.expected)
		send_key_event(&env.input, s.key, false)
	}

	// Tab focuses text_input without inserting '\t', repeat Backspace edits text, next Tab wraps to button.
	send_key(&env.input, .Tab)
	c = run_form(ctx, &state)
	testing.expect(t, c.txt.active)
	testing.expect_value(t, c.txt.text, "hi")

	send_key(&env.input, .End)
	_ = run_form(ctx, &state)
	send_key_event(&env.input, .Backspace, true, repeat = true)
	testing.expect_value(t, run_form(ctx, &state).txt.text, "h")

	send_key_event(&env.input, .Tab, true, repeat = true)
	c = run_form(ctx, &state)
	testing.expect(t, c.btn.active)
	testing.expect_value(t, c.txt.text, "h")

	// Shift+Tab wraps back to text_input.
	send_key(&env.input, .Tab, base.KMOD_LSHIFT)
	testing.expect(t, run_form(ctx, &state).txt.active)

	// Mouse click hides the keyboard focus ring.
	send_mouse_button(&env.input, 5, 5, true)
	_ = run_form(ctx, &state)
	testing.expect(t, !has_focus_ring(ctx))
}

@(test)
test_button_keyboard_press_feedback_and_cancel :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	run_buttons :: proc(ctx: ^Context) -> (a, b: Comm) {
		begin(ctx)
		a = button(ctx, "A", id = "a")
		b = button(ctx, "B", id = "b")
		end(ctx)
		base.clear_input(ctx.interaction.input)
		return
	}

	Btn_State :: struct {
		active, held, clicked: bool,
	}
	Step :: struct {
		key:    base.Key,
		down:   bool,
		repeat: bool,
		a, b:   Btn_State,
	}
	steps := [?]Step {
		// Tab focuses button A.
		{.Tab, true, false, {active = true}, {}},
		// Space down holds A with click_color, repeat does not click, release clicks.
		{.Space, true, false, {active = true, held = true}, {}},
		{.Space, true, true, {active = true, held = true}, {}},
		{.Space, false, false, {active = true, clicked = true}, {}},
		// Tabbing away while holding Space cancels the click.
		{.Space, true, false, {active = true, held = true}, {}},
		{.Tab, true, false, {}, {active = true}},
		{.Space, false, false, {}, {active = true}},
		// Return clicks and holds on press, repeat does not re-fire, release clears held.
		{.Return, true, false, {}, {active = true, held = true, clicked = true}},
		{.Return, true, true, {}, {active = true, held = true}},
		{.Return, false, false, {}, {active = true}},
	}

	buf: [8]Command_Rect
	_, _ = run_buttons(ctx)
	for step, i in steps {
		send_key_event(&env.input, step.key, step.down, repeat = step.repeat)
		a, b := run_buttons(ctx)

		actual_a := Btn_State{a.active, a.held, a.clicked}
		actual_b := Btn_State{b.active, b.held, b.clicked}
		testing.expectf(
			t,
			actual_a == step.a,
			"step %d button A: expected %v, got %v",
			i,
			step.a,
			actual_a,
		)
		testing.expectf(
			t,
			actual_b == step.b,
			"step %d button B: expected %v, got %v",
			i,
			step.b,
			actual_b,
		)

		if step.a.held {
			rects := collect_rect_commands(ctx, buf[:])
			testing.expect(t, len(rects) > 0 && rects[0].fill == base.Fill(ctx.theme.click_color))
		}
	}
}
