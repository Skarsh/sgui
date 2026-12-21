package main

import "core:log"
import "core:mem"
import "core:mem/virtual"

import "../../app"
import "../../backend"
import "../../base"
import "../../diagnostics"
import "../../ui"

Data :: struct {}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)

	ui.begin_container(
		ctx,
		{width = ui.pct(1.0), height = ui.pct(1.0), bg = base.fill_color(55, 55, 55)},
		name = "main_container",
	)

	ui.begin_container(ctx, {direction = .Column}, name = "vertical_wrapper")

	ui.text(ctx, "This is a font", {font_id = 2})

	ui.text(ctx, "Another font here", {font_id = 1})

	// Default (font_id = 0)
	ui.text(ctx, "Third font")

	ui.text(ctx, "Fourth font", {font_id = 3})

	// fonts using the font stack
	ui.push_font(ctx, 0)

	ui.text(ctx, "This font is using the font stack font_id")
	ui.text(ctx, "This one does too ")

	ui.pop_font(ctx)

	ui.end_container(ctx) // vertical_wrapper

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
		title        = "Fonts App",
		window_size  = {640, 480},
		font_configs = {
			base.Font_Config{"data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf", 24, nil},
			base.Font_Config{"data/fonts/Roboto/Roboto-Regular.ttf", 64, nil},
			base.Font_Config{"data/fonts/Roboto/Roboto_Condensed-Italic.ttf", 48, nil},
			base.Font_Config{"data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf", 64, nil},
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

	my_data := Data{}
	app.run(my_app, &my_data, update_and_draw)
}
