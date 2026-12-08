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
		ui.Style {
			sizing_x = ui.sizing_percent(1.0),
			sizing_y = ui.sizing_percent(1.0),
			layout_direction = .Top_To_Bottom,
			padding = ui.padding_all(24),
			child_gap = 16,
			background_fill = WINDOW_BG,
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "main_container",
	)

	// --- Bug 1: Borders bleeding through popups (z_index = 1) ---
	ui.text(
		ctx,
		"1. Border layering: coral/amber background borders should stay BEHIND the blue popup",
		ui.Style{text_fill = TEXT_MUTED},
		name = "section1_label",
	)

	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_fixed(250),
			layout_direction = .Top_To_Bottom,
		},
		name = "layered_area",
	)

	// Back layer: bordered container with full-bleed bordered children
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_grow(),
			layout_direction = .Top_To_Bottom,
			padding = ui.padding_all(4),
			child_gap = 10,
			background_fill = PANEL_BG,
			border = ui.border_all(4),
			border_fill = CORAL_BORDER,
			border_radius = ui.border_radius_all(8),
			clip = ui.Clip_Config{clip_axes = {true, true}},
			capability_flags = ui.Capability_Flags{.Background, .Scrollable_Y},
		},
		name = "bg_panel",
	)

	for i in 1 ..= 4 {
		ui.push_id(ctx, i)
		_ = ui.button(
			ctx,
			"Bordered Background Button",
			ui.Style {
				sizing_x = ui.sizing_grow(),
				sizing_y = ui.sizing_fixed(64),
				background_fill = BTN_BG,
				border = ui.border_all(2),
				border_fill = AMBER_BORDER,
				border_radius = ui.border_radius_all(6),
			},
			name = "bg_btn",
		)
		ui.pop_id(ctx)
	}

	ui.end_container(ctx) // bg_panel

	// Front layer: anchored opaque popup overlapping the bordered background
	ui.begin_container(
		ctx,
		ui.Style {
			position_mode = .Anchored,
			alignment_x = .Center,
			alignment_y = .Center,
			sizing_x = ui.sizing_fixed(380),
			sizing_y = ui.sizing_fixed(160),
			layout_direction = .Top_To_Bottom,
			padding = ui.padding_all(20),
			child_gap = 10,
			background_fill = POPUP_BG,
			border = ui.border_all(3),
			border_fill = CYAN_BORDER,
			border_radius = ui.border_radius_all(12),
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "popup_panel",
	)

	ui.text(ctx, "Front Popup Panel", ui.Style{text_fill = TEXT_PRIMARY}, name = "popup_title")
	ui.text(
		ctx,
		"Background borders should not bleed over this box.",
		ui.Style{sizing_x = ui.sizing_grow(), text_fill = TEXT_MUTED},
		name = "popup_desc",
	)

	ui.end_container(ctx) // popup_panel
	ui.end_container(ctx) // layered_area

	// --- Bug 2: Per-corner border_radius flipped vertically ---
	ui.text(
		ctx,
		"2. Per-corner border_radius: rounded corners should match each label",
		ui.Style{text_fill = TEXT_MUTED},
		name = "section2_label",
	)

	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_grow(),
			layout_direction = .Left_To_Right,
			child_gap = 20,
		},
		name = "radius_row",
	)

	// Card A: Top rounded only
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_grow(),
			alignment_x = .Center,
			alignment_y = .Center,
			padding = ui.padding_all(16),
			background_fill = CARD_BG,
			border = ui.border_all(3),
			border_fill = CYAN_BORDER,
			border_radius = ui.border_radius_tb(28, 0),
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "top_rounded",
	)
	ui.text(
		ctx,
		"TOP rounded\n(28, 28, 0, 0)",
		ui.Style{text_alignment_x = .Center, text_fill = TEXT_PRIMARY},
		name = "top_rounded_text",
	)
	ui.end_container(ctx)

	// Card B: Bottom rounded only
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_grow(),
			alignment_x = .Center,
			alignment_y = .Center,
			padding = ui.padding_all(16),
			background_fill = CARD_BG,
			border = ui.border_all(3),
			border_fill = CYAN_BORDER,
			border_radius = ui.border_radius_tb(0, 28),
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "bottom_rounded",
	)
	ui.text(
		ctx,
		"BOTTOM rounded\n(0, 0, 28, 28)",
		ui.Style{text_alignment_x = .Center, text_fill = TEXT_PRIMARY},
		name = "bottom_rounded_text",
	)
	ui.end_container(ctx)

	// Card C: Top-left only
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_grow(),
			alignment_x = .Center,
			alignment_y = .Center,
			padding = ui.padding_all(16),
			background_fill = CARD_BG,
			border = ui.border_all(3),
			border_fill = CYAN_BORDER,
			border_radius = ui.border_radius(32, 0, 0, 0),
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "tl_rounded",
	)
	ui.text(
		ctx,
		"TOP-LEFT only\n(32, 0, 0, 0)",
		ui.Style{text_alignment_x = .Center, text_fill = TEXT_PRIMARY},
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
		draw_command_buffer = make([]ui.Draw_Command, 1024, arena_allocator),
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
