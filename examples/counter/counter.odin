package main

import "core:log"
import "core:mem"
import "core:mem/virtual"
import "core:strings"

import "../../app"
import "../../backend"
import "../../base"
import "../../diagnostics"
import "../../ui"

Data :: struct {
	counter: int,
	sb:      strings.Builder,
}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)

	ui.begin_container(
		ctx,
		{
			width = ui.pct(1.0),
			height = ui.pct(1.0),
			bg = base.fill_color(55, 55, 55),
			border = 5,
			radius = 5,
			border_color = base.fill_color(24, 36, 55),
			align = {.Center, .Center},
		},
		name = "main_container",
	)

	ui.begin_container(
		ctx,
		{
			width = 200,
			height = 70,
			padding = 10,
			gap = 10,
			bg = base.fill_color(55, 55, 55),
			border = 5,
			radius = 5,
			border_color = base.fill_color(24, 36, 0),
			align = {.Center, .Center},
		},
		name = "counter_container",
	)
	strings.write_int(&data.sb, data.counter)
	num_str := strings.to_string(data.sb)
	defer strings.builder_reset(&data.sb)

	ui.text(ctx, num_str, {text_align = {.Center, .Center}}, name = "counter_text")

	button_style := ui.Style {
		width        = 48,
		height       = 48,
		bg           = base.fill_color(45, 45, 45),
		border       = 2,
		radius       = 5,
		border_color = base.fill_color(24, 36, 55),
		text_align   = {.Center, .Center},
	}

	if ui.button(ctx, "-", button_style, name = "counter_minus_button").clicked {
		data.counter -= 1
	}

	if ui.button(ctx, "+", button_style, name = "counter_plus_button").clicked {
		data.counter += 1
	}

	ui.end_container(ctx) // counter container

	ui.end_container(ctx) // main container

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
		title        = "Counter App",
		window_size  = {640, 480},
		font_configs = {
			base.Font_Config{"data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf", 48, nil},
		},
		platform_api = backend.create_sdl_platform_api(),
		window_api   = backend.create_sdl_window_api(),
		memory       = app_memory,
		allocator    = context.allocator,
	}

	my_app, my_app_ok := app.init(config)
	if !my_app_ok {
		log.error("Failed to initialize GUI application")
		return
	}
	defer app.deinit(my_app)

	string_buffer := [16]u8{}
	my_data := Data {
		counter = 0,
		sb      = strings.builder_from_bytes(string_buffer[:]),
	}
	app.run(my_app, &my_data, update_and_draw)
}
