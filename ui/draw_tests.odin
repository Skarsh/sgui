package ui

import "core:testing"

import base "../base"

@(test)
test_draw_command_buffer_uses_full_capacity :: proc(t: ^testing.T) {
	command_buffer: [1]Draw_Command
	ctx: Context

	init_draw_state(&ctx.draw_state, command_buffer[:])
	push_draw_command(&ctx.draw_state, Command_Rect{}, 0)

	commands := draw_commands(&ctx)

	testing.expect_value(t, ctx.draw_state.command_count, 1)
	testing.expect_value(t, len(commands), 1)
}

@(test)
test_draw_command_buffer_is_reused_after_reset :: proc(t: ^testing.T) {
	command_buffer: [2]Draw_Command
	ctx: Context

	init_draw_state(&ctx.draw_state, command_buffer[:])

	push_draw_command(&ctx.draw_state, Command_Rect{}, 1)
	push_draw_command(&ctx.draw_state, Command_Rect{}, 2)
	testing.expect_value(t, len(draw_commands(&ctx)), 2)

	reset_draw_state(&ctx.draw_state, {640, 480})
	testing.expect_value(t, len(draw_commands(&ctx)), 0)

	push_draw_command(&ctx.draw_state, Command_Rect{}, 3)

	commands := draw_commands(&ctx)
	testing.expect_value(t, len(commands), 1)
	testing.expect_value(t, commands[0].z_index, 3)
}

@(test)
test_background_draws_only_when_fill_is_visible :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	begin(ctx)
	container(
		ctx,
		Style{sizing_x = sizing_fixed(50), sizing_y = sizing_fixed(50)},
		name = "no_fill",
	)
	container(
		ctx,
		Style {
			sizing_x = sizing_fixed(50),
			sizing_y = sizing_fixed(50),
			background_fill = base.TRANSPARENT,
		},
		name = "transparent",
	)
	container(
		ctx,
		Style {
			sizing_x = sizing_fixed(50),
			sizing_y = sizing_fixed(50),
			background_fill = base.fill_color(100, 120, 140),
		},
		name = "visible",
	)
	end(ctx)

	cmds := draw_commands(ctx)
	testing.expect_value(t, len(cmds), 1)
	if len(cmds) == 1 {
		rect_cmd, ok := cmds[0].command.(Command_Rect)
		testing.expect(t, ok, "expected Command_Rect")
		testing.expect_value(t, rect_cmd.fill, base.fill_color(100, 120, 140))
	}
}

@(test)
test_border_draws_without_background_when_border_fill_is_visible :: proc(t: ^testing.T) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	begin(ctx)
	// Border with no border_fill should not draw
	container(
		ctx,
		Style{sizing_x = sizing_fixed(50), sizing_y = sizing_fixed(50), border = border_all(2)},
		name = "invisible_border",
	)
	// Hollow container with visible border should draw
	container(
		ctx,
		Style {
			sizing_x = sizing_fixed(50),
			sizing_y = sizing_fixed(50),
			border = border_all(2),
			border_fill = base.fill_color(200, 50, 50),
		},
		name = "hollow_bordered",
	)
	end(ctx)

	cmds := draw_commands(ctx)
	testing.expect_value(t, len(cmds), 1)
	if len(cmds) == 1 {
		rect_cmd, ok := cmds[0].command.(Command_Rect)
		testing.expect(t, ok, "expected Command_Rect")
		testing.expect_value(t, rect_cmd.fill, base.Fill(base.TRANSPARENT))
		testing.expect_value(t, rect_cmd.border_fill, base.fill_color(200, 50, 50))
	}
}
