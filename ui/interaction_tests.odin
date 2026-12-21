package ui

import "core:testing"

import base "../base"
import textpkg "../text"

@(private = "file")
Capture_Expect :: struct {
	mouse:      bool,
	keyboard:   bool,
	text_input: bool,
}

@(private = "file")
Move_To :: distinct base.Vector2i32
@(private = "file")
Mouse_Down :: distinct base.Vector2i32
@(private = "file")
Mouse_Up :: distinct base.Vector2i32
@(private = "file")
Click_At :: distinct base.Vector2i32
@(private = "file")
Press_Key :: distinct base.Key
@(private = "file")
Set_Panel_Visible :: distinct bool

@(private = "file")
Capture_Action :: union {
	Move_To,
	Mouse_Down,
	Mouse_Up,
	Click_At,
	Press_Key,
	Set_Panel_Visible,
}

@(private = "file")
Capture_Step :: struct {
	action: Capture_Action,
	expect: Capture_Expect,
}

@(private = "file")
Arbitration_Scene :: struct {
	show_panel: bool,
	slider_val: f32,
	text_buf:   textpkg.Text_Buffer,
}

@(private = "file")
EMPTY_POS :: base.Vector2i32{380, 180}
@(private = "file")
PANEL_BG_POS :: base.Vector2i32{180, 180}
@(private = "file")
BTN_POS :: base.Vector2i32{20, 20}
@(private = "file")
SLIDER_POS :: base.Vector2i32{20, 60}
@(private = "file")
READONLY_POS :: base.Vector2i32{20, 95}
@(private = "file")
INPUT_POS :: base.Vector2i32{20, 130}

@(private = "file")
run_scene :: proc(ctx: ^Context, s: ^Arbitration_Scene) -> (btn_clicked: bool) {
	begin(ctx)
	if s.show_panel {
		begin_container(
			ctx,
			{
				width     = 200,
				height    = 200,
				direction = .Column,
				padding   = 10,
				gap       = 8,
				bg        = base.fill_color(40, 40, 48),
			},
			id = "panel",
		)
		btn_clicked = button(ctx, "Btn", {width = 160, height = 30}, id = "btn").clicked
		_ = slider(
			ctx,
			&s.slider_val,
			0,
			100,
			.X,
			style = {root = {width = 160, height = 24}},
			step = 5,
			id = "sld",
		)
		text(
			ctx,
			"ReadOnly",
			{width = 160, height = 24, capabilities = {.Selectable}},
			id = "ro",
		)
		_ = text_input(ctx, &s.text_buf, {width = 160, height = 30}, id = "txt")
		end_container(ctx)
	}
	end(ctx)
	base.clear_input(ctx.interaction.input)
	return
}

@(private = "file")
apply_action :: proc(input: ^base.Input, scene: ^Arbitration_Scene, action: Capture_Action) {
	switch a in action {
	case Move_To:
		_ = base.apply_input_event(input, base.Mouse_Motion_Event{x = a.x, y = a.y})
	case Mouse_Down:
		_ = base.apply_input_event(input, base.Mouse_Button_Event{x = a.x, y = a.y, button = .Left, down = true})
	case Mouse_Up:
		_ = base.apply_input_event(input, base.Mouse_Button_Event{x = a.x, y = a.y, button = .Left, down = false})
	case Click_At:
		_ = base.apply_input_event(input, base.Mouse_Button_Event{x = a.x, y = a.y, button = .Left, down = true})
		_ = base.apply_input_event(input, base.Mouse_Button_Event{x = a.x, y = a.y, button = .Left, down = false})
	case Press_Key:
		_ = base.apply_input_event(input, base.Keyboard_Event{key = base.Key(a), down = true})
		_ = base.apply_input_event(input, base.Keyboard_Event{key = base.Key(a), down = false})
	case Set_Panel_Visible:
		scene.show_panel = bool(a)
	}
}

@(private = "file")
check_capture_steps :: proc(t: ^testing.T, steps: []Capture_Step, loc := #caller_location) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)

	storage: [32]u8
	scene := Arbitration_Scene {
		show_panel = true,
		slider_val = 50,
		text_buf   = textpkg.make_fixed_text_buffer(storage[:], "abc"),
	}

	// Frame 1 lays out the panel.
	_ = run_scene(&env.ctx, &scene)

	for step, i in steps {
		apply_action(&env.input, &scene, step.action)
		_ = run_scene(&env.ctx, &scene)

		testing.expectf(
			t,
			wants_mouse(&env.ctx) == step.expect.mouse &&
			wants_keyboard(&env.ctx) == step.expect.keyboard &&
			wants_text_input(&env.ctx) == step.expect.text_input,
			"step %d (%v): expected %v, got {mouse = %v, keyboard = %v, text_input = %v}",
			i,
			step.action,
			step.expect,
			wants_mouse(&env.ctx),
			wants_keyboard(&env.ctx),
			wants_text_input(&env.ctx),
			loc = loc,
		)
	}
}

@(test)
test_wants_mouse_hover_and_drag_outside_panel :: proc(t: ^testing.T) {
	check_capture_steps(
		t,
		{
			{Move_To(EMPTY_POS),     {mouse = false}},
			{Move_To(PANEL_BG_POS),  {mouse = true}},
			{Mouse_Down(SLIDER_POS), {mouse = true}},
			{Move_To(EMPTY_POS),     {mouse = true}}, // dragging outside panel
			{Mouse_Up(EMPTY_POS),    {mouse = true}}, // release frame still consumed
			{nil,                    {mouse = false}},
		},
	)
}

@(test)
test_wants_keyboard_text_and_tab_focus :: proc(t: ^testing.T) {
	check_capture_steps(
		t,
		{
			// Editable text captures keyboard + text_input even after cursor leaves panel.
			{Click_At(INPUT_POS),    {mouse = true, keyboard = true, text_input = true}},
			{Move_To(EMPTY_POS),     {mouse = false, keyboard = true, text_input = true}},
			{Click_At(EMPTY_POS),    {}},

			// Read-only selectable text captures keyboard (copy/select), not text_input.
			{Click_At(READONLY_POS), {mouse = true, keyboard = true, text_input = false}},
			{Move_To(EMPTY_POS),     {mouse = false, keyboard = true, text_input = false}},
			{Click_At(EMPTY_POS),    {}},

			// Tab cycling: button -> slider -> read-only text -> text_input.
			{Press_Key(.Tab),        {keyboard = true, text_input = false}},
			{Press_Key(.Tab),        {keyboard = true, text_input = false}},
			{Press_Key(.Tab),        {keyboard = true, text_input = false}},
			{Press_Key(.Tab),        {keyboard = true, text_input = true}},
		},
	)
}

@(test)
test_stale_focus_and_press_clear_when_panel_hides :: proc(t: ^testing.T) {
	check_capture_steps(
		t,
		{
			// Hiding a panel clears stale text focus on that same frame.
			{Click_At(INPUT_POS),       {mouse = true, keyboard = true, text_input = true}},
			{Move_To(EMPTY_POS),        {mouse = false, keyboard = true, text_input = true}},
			{Set_Panel_Visible(false),  {}},
			{Set_Panel_Visible(true),   {}},

			// Hiding a panel mid-drag clears stale press so next frame drops mouse capture.
			{Mouse_Down(SLIDER_POS),    {mouse = true}},
			{Set_Panel_Visible(false),  {mouse = true}},
			{nil,                       {}},
		},
	)
}

@(test)
test_mouse_click_on_button_or_slider_does_not_enable_keyboard_controls :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)

	storage: [32]u8
	scene := Arbitration_Scene {
		show_panel = true,
		slider_val = 50,
		text_buf   = textpkg.make_fixed_text_buffer(storage[:], "abc"),
	}
	_ = run_scene(&env.ctx, &scene)

	// Mouse-clicking button does not capture keyboard or let Space re-trigger it.
	apply_action(&env.input, &scene, Click_At(BTN_POS))
	_ = run_scene(&env.ctx, &scene)
	testing.expect(t, !wants_keyboard(&env.ctx))

	apply_action(&env.input, &scene, Move_To(EMPTY_POS))
	apply_action(&env.input, &scene, Press_Key(.Space))
	testing.expect(t, !run_scene(&env.ctx, &scene), "mouse-clicked button should not fire on Space")

	// Mouse-clicking slider does not capture keyboard or let arrow keys move it.
	apply_action(&env.input, &scene, Click_At(SLIDER_POS))
	_ = run_scene(&env.ctx, &scene)
	val_after_click := scene.slider_val

	apply_action(&env.input, &scene, Move_To(EMPTY_POS))
	apply_action(&env.input, &scene, Press_Key(.Right))
	_ = run_scene(&env.ctx, &scene)
	testing.expect(t, !wants_keyboard(&env.ctx))
	testing.expect_value(t, scene.slider_val, val_after_click)
}

@(test)
test_end_preserves_caller_input :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)

	_ = base.apply_input_event(&env.input, base.Mouse_Button_Event{x = 10, y = 10, button = .Left, down = true})
	_ = base.apply_input_event(&env.input, base.Keyboard_Event{key = .W, down = true})
	_ = base.apply_input_event(&env.input, base.Mouse_Wheel_Event{x = 0, y = 2})

	begin(&env.ctx)
	end(&env.ctx)

	testing.expect(t, base.is_mouse_pressed(env.input, .Left), "expected ui.end to preserve mouse_pressed_bits")
	testing.expect(t, base.is_key_pressed(env.input, .W), "expected ui.end to preserve key_pressed_bits")
	testing.expect_value(t, env.input.scroll_delta.y, i32(2))
}

@(private = "file")
Mouse_State :: struct {
	held:           bool,
	clicked:        bool,
	right_held:     bool,
	right_clicked:  bool,
	middle_held:    bool,
	middle_clicked: bool,
	double_clicked: bool,
	drag_delta:     base.Vec2,
	wants_mouse:    bool,
	wants_keyboard: bool,
}

@(private = "file")
Mouse_Step :: struct {
	events: []base.Event,
	expect: Mouse_State,
}

@(private = "file")
run_two_buttons :: proc(ctx: ^Context) -> (a, b: Comm) {
	begin(ctx)
	begin_container(ctx, {direction = .Column, gap = 10})
	a = button(ctx, "A", {width = 120, height = 40}, id = "a")
	b = button(ctx, "B", {width = 120, height = 40}, id = "b")
	end_container(ctx)
	end(ctx)
	base.clear_input(ctx.interaction.input)
	return
}

@(private = "file")
check_mouse_steps :: proc(t: ^testing.T, steps: []Mouse_Step, loc := #caller_location) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)

	_, _ = run_two_buttons(&env.ctx)
	for step, i in steps {
		for ev in step.events {
			_ = base.apply_input_event(&env.input, ev)
		}
		a, _ := run_two_buttons(&env.ctx)
		actual := Mouse_State {
			held           = a.held,
			clicked        = a.clicked,
			right_held     = a.right_held,
			right_clicked  = a.right_clicked,
			middle_held    = a.middle_held,
			middle_clicked = a.middle_clicked,
			double_clicked = a.double_clicked,
			drag_delta     = a.drag_delta,
			wants_mouse    = wants_mouse(&env.ctx),
			wants_keyboard = wants_keyboard(&env.ctx),
		}
		testing.expectf(
			t,
			actual == step.expect,
			"step %d: expected %v, got %v",
			i,
			step.expect,
			actual,
			loc = loc,
		)
	}
}

@(test)
test_right_and_middle_mouse_buttons :: proc(t: ^testing.T) {
	// Press -> drag outside -> release back on target -> move away.
	check_mouse_steps(
		t,
		{
			{{base.Mouse_Button_Event{20, 20, .Right, true}},  {right_held = true, wants_mouse = true}},
			{{base.Mouse_Motion_Event{300, 200}},              {right_held = true, drag_delta = {280, 180}, wants_mouse = true}},
			{{base.Mouse_Button_Event{20, 20, .Right, false}}, {right_clicked = true, wants_mouse = true}},
			{{base.Mouse_Motion_Event{300, 200}},              {}},
		},
	)

	check_mouse_steps(
		t,
		{
			{{base.Mouse_Button_Event{20, 20, .Middle, true}},  {middle_held = true, wants_mouse = true}},
			{{base.Mouse_Motion_Event{300, 200}},               {middle_held = true, drag_delta = {280, 180}, wants_mouse = true}},
			{{base.Mouse_Button_Event{20, 20, .Middle, false}}, {middle_clicked = true, wants_mouse = true}},
			{{base.Mouse_Motion_Event{300, 200}},               {}},
		},
	)
}

@(test)
test_double_click_deterministic :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)

	Step :: struct {
		time_ns: u64,
		pos:     base.Vector2i32,
		expect:  [2]bool, // {a.double_clicked, b.double_clicked}
	}

	A :: base.Vector2i32{20, 20}
	B :: base.Vector2i32{20, 70}

	steps := [?]Step {
		{100_000_000,   A,        {false, false}}, // 1st click on A
		{350_000_000,   {24, 22}, {true,  false}}, // within 400ms & <= 5px -> double-click
		{450_000_000,   {24, 22}, {false, false}}, // 3rd rapid click starts a fresh pair
		{900_000_000,   {24, 22}, {false, false}}, // > 400ms -> too slow
		{1_000_000_000, {60, 22}, {false, false}}, // > 5px -> too far
		{500_000_000,   {60, 22}, {false, false}}, // clock moved backwards
		{600_000_000,   B,        {false, false}}, // different element
		{800_000_000,   B,        {false, true}},  // 2nd click on B -> double-click
	}

	_, _ = run_two_buttons(&env.ctx)
	for step, i in steps {
		env.ctx.total_ns = step.time_ns
		_ = base.apply_input_event(&env.input, base.Mouse_Button_Event{step.pos.x, step.pos.y, .Left, true})
		_ = base.apply_input_event(&env.input, base.Mouse_Button_Event{step.pos.x, step.pos.y, .Left, false})
		a, b := run_two_buttons(&env.ctx)

		actual := [2]bool{a.double_clicked, b.double_clicked}
		testing.expectf(t, actual == step.expect, "step %d: expected %v, got %v", i, step.expect, actual)
		testing.expect(
			t,
			(!a.double_clicked || a.clicked) && (!b.double_clicked || b.clicked),
			"double-click should also report clicked",
		)
	}
}

@(test)
test_drag_delta_no_initial_jump_and_tracks_motion :: proc(t: ^testing.T) {
	check_mouse_steps(
		t,
		{
			// Establish cursor position away from button.
			{{base.Mouse_Motion_Event{300, 200}}, {}},
			// Flick cursor onto button and press in the same frame -> no initial jump.
			{{base.Mouse_Button_Event{20, 20, .Left, true}}, {held = true, wants_mouse = true}},
			// Multiple motion events while held accumulate cleanly.
			{{base.Mouse_Motion_Event{35, 15}, base.Mouse_Motion_Event{40, 10}}, {held = true, drag_delta = {20, -10}, wants_mouse = true}},
			// Release clears held and drag_delta.
			{{base.Mouse_Button_Event{45, 10, .Left, false}}, {clicked = true, wants_mouse = true}},
		},
	)
}
