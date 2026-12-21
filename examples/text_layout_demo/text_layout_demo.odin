package main

import "base:intrinsics"

import "core:fmt"
import "core:log"
import "core:mem"
import "core:mem/virtual"

import "../../app"
import "../../backend"
import "../../base"
import "../../diagnostics"
import textpkg "../../text"
import "../../ui"


Data :: struct {
	text_input_buf: textpkg.Text_Buffer,
	status_str_buf: []u8,
	align_x:        base.Alignment_X,
	align_y:        base.Alignment_Y,
	wrap_mode:      textpkg.Text_Wrap_Mode,
}

SAMPLE_TEXT :: "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat. Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur. Excepteur sint occaecat cupidatat non proident, sunt in culpa qui officia deserunt mollit anim id est laborum."

cycle_enum :: proc(v: $T) -> T where intrinsics.type_is_enum(T) {
	return T((int(v) + 1) % len(T))
}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)

	ui.begin_container(
		ctx,
		{
			align = {x = .Center},
			width = ui.pct(1.0),
			height = ui.pct(1.0),
			padding = 10,
			gap = 40,
			direction = .Column,
			bg = base.fill_color(40, 40, 40),
		},
		name = "main_container",
	)


	// NOTE(Thomas): This isn't affected by text alignment yet.
	ui.text(ctx, "Text Input", name = "text_input_label")
	ui.text_input(
		ctx,
		&data.text_input_buf,
		{bg = base.fill_color(20, 20, 20)},
		name = "text_input",
	)

	ui.text(ctx, "Sample Text Controls", name = "controls_label")

	ui.begin_container(ctx, {gap = 10, direction = .Row}, name = "controls")
	btn_style := ui.Style{bg = base.fill_color(80, 80, 80)}
	if ui.button(ctx, "align x", btn_style, name = "cycle_align_x").clicked {
		data.align_x = cycle_enum(data.align_x)
	}

	if ui.button(ctx, "align y", btn_style, name = "cycle_align_y").clicked {
		data.align_y = cycle_enum(data.align_y)
	}

	if ui.button(ctx, "wrap mode", btn_style, name = "cycle_wrap_mode").clicked {
		data.wrap_mode = cycle_enum(data.wrap_mode)
	}

	// controls
	ui.end_container(ctx)

	status_str := fmt.bprintf(
		data.status_str_buf,
		"align_x: %v | align_y: %v | wrap: %v",
		data.align_x,
		data.align_y,
		data.wrap_mode,
	)
	ui.text(ctx, status_str, {capabilities = {.Selectable}}, name = "status")


	ui.text(
		ctx,
		SAMPLE_TEXT,
		{
			width = 700,
			height = 400,
			text_align = {data.align_x, data.align_y},
			text_wrap = data.wrap_mode,
			padding = 20,
			border = 10,
			bg = base.fill_color(60, 60, 60),
			capabilities = {.Selectable},
			scroll = {.Y},
		},
		name = "label",
	)

	// main container
	ui.end_container(ctx)

	ui.end(ctx)
}

update_and_draw :: proc(ctx: ^ui.Context, data: ^Data) -> bool {
	if base.is_key_pressed(ctx.interaction.input^, base.Key.Escape) {
		return false
	}
	build_ui(ctx, data)
	return true
}

main :: proc() {
	diag := diagnostics.init()
	context.logger = diag.logger
	context.allocator = mem.tracking_allocator(&diag.tracking_allocator)
	defer diagnostics.deinit(&diag)

	arena := virtual.Arena{}
	arena_err := virtual.arena_init_static(&arena, 100 * mem.Megabyte)
	assert(arena_err == .None)
	arena_allocator := virtual.arena_allocator(&arena)
	defer free_all(arena_allocator)

	app_memory := app.App_Memory {
		app_arena_mem       = make([]u8, 10 * mem.Megabyte, arena_allocator),
		frame_arena_mem     = make([]u8, 100 * mem.Kilobyte, arena_allocator),
		elements_mem        = make([]u8, ui.elements_memory_size(1024), arena_allocator),
		draw_command_buffer = make([]ui.Draw_Command, 1024, arena_allocator),
		text_cache_mem      = make([]u8, 1 * mem.Megabyte, arena_allocator),
	}

	config := app.App_Config {
		title = "Text Playground App",
		window_size = {1280, 1080},
		font_configs = {
			base.Font_Config{"data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf", 48, nil},
		},
		platform_api = backend.create_sdl_platform_api(),
		window_api = backend.create_sdl_window_api(),
		memory = app_memory,
		allocator = context.allocator,
	}

	my_app, my_app_ok := app.init(config)
	if !my_app_ok {
		log.error("Failed to initialize GUI application")
		return
	}
	defer app.deinit(my_app)

	text_input_buf := [1024]u8{}
	status_str_buf := [256]u8{}
	my_data := Data {
		text_input_buf = textpkg.make_fixed_text_buffer(text_input_buf[:]),
		status_str_buf = status_str_buf[:],
		align_x        = .Left,
		align_y        = .Top,
		wrap_mode      = .Wrap,
	}
	app.run(my_app, &my_data, update_and_draw)
}
