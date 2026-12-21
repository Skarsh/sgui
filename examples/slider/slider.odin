package main

import "core:fmt"
import "core:log"
import "core:mem"
import "core:mem/virtual"

import "../../app"
import "../../backend"
import "../../base"
import "../../diagnostics"
import "../../ui"

Data :: struct {
	horizontal_val: f32,
	vertical_val:   f32,
}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)

	ui.begin_container(
		ctx,
		{
			direction = .Column,
			align = {.Center, .Center},
			width = ui.pct(1.0),
			height = ui.pct(1.0),
			padding = 32,
			gap = 32,
			bg = base.fill_color(40, 40, 40),
		},
		name = "main_container",
	)

	// Horizontal slider
	ui.begin_container(
		ctx,
		{
			direction = .Column,
			align = {x = .Center},
			width = 360,
			height = ui.fit(),
			gap = 10,
		},
		name = "horizontal_section",
	)
	h_label := fmt.aprintf("Horizontal: %.0f", data.horizontal_val, allocator = ctx.frame_allocator)
	ui.text(ctx, h_label, name = "horizontal_label")
	ui.slider(ctx, &data.horizontal_val, 0, 100, .X, name = "horizontal_slider")
	ui.end_container(ctx)

	// Vertical slider (bottom-up: 0 at bottom, 100 at top)
	ui.begin_container(
		ctx,
		{
			direction = .Column,
			align = {x = .Center},
			width = ui.fit(),
			height = ui.fit(),
			gap = 10,
		},
		name = "vertical_section",
	)
	v_label := fmt.aprintf("Vertical: %.0f", data.vertical_val, allocator = ctx.frame_allocator)
	ui.text(ctx, v_label, name = "vertical_label")
	ui.slider(
		ctx,
		&data.vertical_val,
		0,
		100,
		.Y,
		style = {root = {height = 200}},
		name = "vertical_slider",
	)
	ui.end_container(ctx)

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
		title = "Slider Example",
		window_size = {640, 480},
		font_configs = {
			base.Font_Config{"data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf", 20, nil},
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

	my_data := Data {
		horizontal_val = 50,
		vertical_val   = 25,
	}
	app.run(my_app, &my_data, update_and_draw)
}
