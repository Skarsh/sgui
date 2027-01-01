package main

import "core:log"
import "core:mem"
import "core:mem/virtual"

import "../../app"
import "../../backend"
import "../../base"
import "../../diagnostics"
import "../../ui"

Data :: struct {
	dropdown_opened: bool,
}

BUTTON_BG :: base.Color{69, 69, 69, 255}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)

	// Horizontal / row wrapper for sidepanel and main panel
	ui.begin_container(
		ctx,
		ui.Style {
			width = ui.pct(1.0),
			height = ui.pct(1.0),
			direction = .Row,
			bg = {18, 18, 24, 255},
		},
	)

	// Sidebar
	ui.begin_container(
		ctx,
		ui.Style {
			width = ui.fit(),
			height = ui.grow(),
			direction = .Column,
			bg = {24, 26, 33, 255},
			align = {x = .Center},
			gap = 12,
			padding = 12,
		},
	)

	ui.button(ctx, "Button", ui.Style{bg = BUTTON_BG, width = ui.grow()})

	if ui.button(ctx, "Dropdown", ui.Style{bg = BUTTON_BG, width = ui.grow()}).clicked {
		data.dropdown_opened = true
	}

	layer_ref: ui.UI_Element_Ref
	if data.dropdown_opened {

		layer_comm := ui.begin_layer(
			ctx,
			ui.Style {
				width = ui.fixed(300),
				height = ui.fixed(300),
				bg = {0, 0, 0, 160},
				clip = {.X, .Y},
			},
			name = "layer",
		)

		layer_ref = layer_comm.element_ref

		ui.begin_container(
			ctx,
			ui.Style {
				width = ui.fit(),
				height = ui.fit(),
				direction = .Column,
				padding = 10,
				gap = 5,
				bg = {200, 44, 44, 255},
			},
		)

		ui.button(ctx, "Dark", ui.Style{bg = BUTTON_BG, width = ui.grow()})
		ui.button(ctx, "Light", ui.Style{bg = BUTTON_BG, width = ui.grow()})
		ui.text(
			ctx,
			"Text to see if clip rects works\n This should overflow at some point.\n Does it?\n What about now?",
		)

		ui.end_container(ctx)

		ui.end_layer(ctx)
	}

	ui.button(ctx, "Item 1", ui.Style{bg = BUTTON_BG, width = ui.grow()})

	ui.button(ctx, "Item 2", ui.Style{bg = BUTTON_BG, width = ui.grow()})

	ui.end_container(ctx) // Sidebar

	// Main panel
	ui.begin_container(
		ctx,
		ui.Style{bg = {18, 200, 24, 255}, width = ui.pct(1.0), height = ui.pct(1.0)},
	)

	ui.end_container(ctx) // Main panel

	ui.end_container(ctx) // wrapper

	ui.end(ctx)
}

build_simple_anchor_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)


	button_comm := ui.button(
		ctx,
		"Button",
		ui.Style{width = ui.fit(), height = ui.fit(), bg = BUTTON_BG},
	)

	if button_comm.clicked {
		data.dropdown_opened = true
	}

	layer_comm: ui.Comm
	if data.dropdown_opened {
		// new layer with a button that has target anchor point bottom-left
		// and self anchor point top-right
		layer_comm = ui.begin_layer(
			ctx,
			name = "Layer Root",
			//target = button_comm.element_ref,
			//target_anchor_point = {.Left, .Bottom},
			//self_anchor_point = {.Left, .Top},
			//offset = {10, 10},
			target_anchor_point = {.Center, .Center},
			self_anchor_point = {.Center, .Center},
		)
		ui.button(
			ctx,
			"Layer Child",
			ui.Style{width = ui.fit(), height = ui.fit(), bg = BUTTON_BG},
			name = "Layer child",
		)
		ui.end_layer(ctx)
	}

	ui.end(ctx)
}

update_and_draw :: proc(ctx: ^ui.Context, data: ^Data) -> bool {
	if base.is_key_pressed(ctx.interaction.input^, base.Key.Escape) {
		return false
	}
	//build_ui(ctx, data)
	build_simple_anchor_ui(ctx, data)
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

	my_data := Data{}

	app.run(my_app, &my_data, update_and_draw)

}
