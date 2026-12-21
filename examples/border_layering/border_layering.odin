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

WINDOW_BG :: base.Color{28, 28, 34, 255}
PANEL_BG :: base.Color{42, 46, 56, 255}
BTN_BG :: base.Color{62, 66, 80, 255}
POPUP_BG :: base.Color{28, 50, 78, 255}
CARD_BG :: base.Color{50, 76, 98, 255}
CORAL_BORDER :: base.Color{235, 105, 75, 255}
AMBER_BORDER :: base.Color{235, 195, 75, 255}
CYAN_BORDER :: base.Color{90, 210, 240, 255}
TEXT_PRIMARY :: base.Color{235, 238, 244, 255}
TEXT_MUTED :: base.Color{170, 182, 200, 255}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	_ = data
	ui.begin(ctx)

	ui.begin_container(
		ctx,
		{
			width = ui.pct(1.0),
			height = ui.pct(1.0),
			direction = .Column,
			padding = 24,
			gap = 16,
			bg = WINDOW_BG,
		},
		name = "main_container",
	)

	// --- Bug 1: Borders bleeding through popups (z_index = 1) ---
	ui.text(
		ctx,
		"1. Border layering: coral/amber background borders should stay BEHIND the blue popup",
		{text_color = TEXT_MUTED},
		name = "section1_label",
	)

	ui.begin_container(
		ctx,
		{width = ui.grow(), height = 250, direction = .Column},
		name = "layered_area",
	)

	// Back layer: bordered container with full-bleed bordered children
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			height = ui.grow(),
			direction = .Column,
			padding = 4,
			gap = 10,
			bg = PANEL_BG,
			border = 4,
			border_color = CORAL_BORDER,
			radius = 8,
			scroll = {.Y},
		},
		name = "bg_panel",
	)

	for i in 1 ..= 4 {
		ui.push_id(ctx, i)
		_ = ui.button(
			ctx,
			"Bordered Background Button",
			{
				width = ui.grow(),
				height = 64,
				bg = BTN_BG,
				border = 2,
				border_color = AMBER_BORDER,
				radius = 6,
			},
			name = "bg_btn",
		)
		ui.pop_id(ctx)
	}

	ui.end_container(ctx) // bg_panel

	// Front layer: anchored opaque popup overlapping the bordered background
	ui.begin_container(
		ctx,
		{
			position = .Anchored,
			align = {.Center, .Center},
			width = 380,
			height = 160,
			direction = .Column,
			padding = 20,
			gap = 10,
			bg = POPUP_BG,
			border = 3,
			border_color = CYAN_BORDER,
			radius = 12,
		},
		name = "popup_panel",
	)

	ui.text(ctx, "Front Popup Panel", {text_color = TEXT_PRIMARY}, name = "popup_title")
	ui.text(
		ctx,
		"Background borders should not bleed over this box.",
		{width = ui.grow(), text_color = TEXT_MUTED},
		name = "popup_desc",
	)

	ui.end_container(ctx) // popup_panel
	ui.end_container(ctx) // layered_area

	// --- Bug 2: Per-corner border_radius flipped vertically ---
	ui.text(
		ctx,
		"2. Per-corner border_radius: rounded corners should match each label",
		{text_color = TEXT_MUTED},
		name = "section2_label",
	)

	ui.begin_container(
		ctx,
		{width = ui.grow(), height = ui.grow(), direction = .Row, gap = 20},
		name = "radius_row",
	)

	// Card A: Top rounded only
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			height = ui.grow(),
			align = {.Center, .Center},
			padding = 16,
			bg = CARD_BG,
			border = 3,
			border_color = CYAN_BORDER,
			radius = ui.corners_tb(28, 0),
		},
		name = "top_rounded",
	)
	ui.text(
		ctx,
		"TOP rounded\n(28, 28, 0, 0)",
		{text_align = {x = .Center}, text_color = TEXT_PRIMARY},
		name = "top_rounded_text",
	)
	ui.end_container(ctx)

	// Card B: Bottom rounded only
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			height = ui.grow(),
			align = {.Center, .Center},
			padding = 16,
			bg = CARD_BG,
			border = 3,
			border_color = CYAN_BORDER,
			radius = ui.corners_tb(0, 28),
		},
		name = "bottom_rounded",
	)
	ui.text(
		ctx,
		"BOTTOM rounded\n(0, 0, 28, 28)",
		{text_align = {x = .Center}, text_color = TEXT_PRIMARY},
		name = "bottom_rounded_text",
	)
	ui.end_container(ctx)

	// Card C: Top-left only
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			height = ui.grow(),
			align = {.Center, .Center},
			padding = 16,
			bg = CARD_BG,
			border = 3,
			border_color = CYAN_BORDER,
			radius = ui.corners(32, 0, 0, 0),
		},
		name = "tl_rounded",
	)
	ui.text(
		ctx,
		"TOP-LEFT only\n(32, 0, 0, 0)",
		{text_align = {x = .Center}, text_color = TEXT_PRIMARY},
		name = "tl_rounded_text",
	)
	ui.end_container(ctx)

	ui.end_container(ctx) // radius_row
	ui.end_container(ctx) // main_container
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
		title = "Border Layering & Radii Demo",
		window_size = {840, 560},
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

	my_data := Data{}
	app.run(my_app, &my_data, update_and_draw)
}
