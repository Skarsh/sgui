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
	bg_clicks:    int,
	popup_clicks: int,
	show_popup:   bool,
	scratch:      mem.Allocator,
}

WINDOW_BG :: base.Color{28, 28, 34, 255}
LIST_BG :: base.Color{40, 42, 50, 255}
BG_BUTTON_COLOR :: base.Color{66, 70, 84, 255}
POPUP_BG :: base.Color{32, 52, 78, 255}
POPUP_BTN_COLOR :: base.Color{54, 114, 178, 255}
CLOSE_BTN_COLOR :: base.Color{168, 62, 62, 255}
TEXT_PRIMARY :: base.Color{235, 238, 244, 255}
TEXT_MUTED :: base.Color{170, 182, 200, 255}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)
	free_all(data.scratch)

	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_percent(1.0),
			sizing_y = ui.sizing_percent(1.0),
			layout_direction = .Top_To_Bottom,
			padding = ui.padding_all(20),
			child_gap = 16,
			background_fill = WINDOW_BG,
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "main_container",
	)

	// --- Top Status Bar ---
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_fit(),
			layout_direction = .Left_To_Right,
			alignment_y = .Center,
			child_gap = 16,
		},
		name = "header",
	)

	status := fmt.aprintf(
		"Background clicks: %d   |   Popup clicks: %d",
		data.bg_clicks,
		data.popup_clicks,
		allocator = data.scratch,
	)
	ui.text(ctx, status, ui.Style{text_fill = TEXT_PRIMARY}, name = "status_text")

	ui.spacer(ctx)

	toggle_label := "Hide Popup" if data.show_popup else "Show Popup"
	if ui.button(
		ctx,
		toggle_label,
		ui.Style{background_fill = POPUP_BTN_COLOR, border_radius = ui.border_radius_all(6)},
		name = "toggle_popup_btn",
	).clicked {
		data.show_popup = !data.show_popup
	}

	ui.end_container(ctx) // header

	// --- Layered Area: Scrollable Background List + Anchored Popup on Top ---
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_grow(),
			layout_direction = .Top_To_Bottom,
		},
		name = "layered_area",
	)

	// Back layer: scrollable list of full-width buttons
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_grow(),
			layout_direction = .Top_To_Bottom,
			padding = ui.padding_all(16),
			child_gap = 10,
			background_fill = LIST_BG,
			border_radius = ui.border_radius_all(8),
			capability_flags = ui.Capability_Flags{.Background, .Scrollable_Y},
			clip = ui.Clip_Config{clip_axes = {true, true}},
		},
		name = "scroll_list",
	)

	for i in 1 ..= 10 {
		ui.push_id(ctx, i)
		label := fmt.aprintf("Background Button %d", i, allocator = data.scratch)
		if ui.button(
			ctx,
			label,
			ui.Style {
				sizing_x = ui.sizing_grow(),
				sizing_y = ui.sizing_fixed(64),
				background_fill = BG_BUTTON_COLOR,
				text_alignment_x = .Left,
				text_alignment_y = .Center,
				padding = ui.padding_xy(20, 0),
				border_radius = ui.border_radius_all(6),
			},
			name = "bg_btn",
		).clicked {
			data.bg_clicks += 1
		}
		ui.pop_id(ctx)
	}

	ui.end_container(ctx) // scroll_list

	// Front layer: anchored opaque popup overlapping the center of the scroll list
	if data.show_popup {
		ui.begin_container(
			ctx,
			ui.Style {
				position_mode = .Anchored,
				alignment_x = .Center,
				alignment_y = .Center,
				sizing_x = ui.sizing_fixed(440),
				sizing_y = ui.sizing_fixed(260),
				layout_direction = .Top_To_Bottom,
				padding = ui.padding_all(24),
				child_gap = 14,
				background_fill = POPUP_BG,
				border_radius = ui.border_radius_all(12),
				capability_flags = ui.Capability_Flags{.Background},
			},
			name = "popup_panel",
		)

		ui.text(ctx, "Popup Panel (Front Layer)", ui.Style{text_fill = TEXT_PRIMARY}, name = "popup_title")
		ui.text(
			ctx,
			"Hover, click, or scroll on the empty area of this panel. Background buttons and scrolling behind it should be blocked.",
			ui.Style{sizing_x = ui.sizing_grow(), text_fill = TEXT_MUTED},
			name = "popup_desc",
		)

		ui.spacer(ctx)

		ui.begin_container(
			ctx,
			ui.Style {
				sizing_x = ui.sizing_grow(),
				sizing_y = ui.sizing_fit(),
				layout_direction = .Left_To_Right,
				child_gap = 12,
			},
			name = "popup_actions",
		)

		if ui.button(
			ctx,
			"Popup Button",
			ui.Style {
				sizing_x = ui.sizing_grow(),
				background_fill = POPUP_BTN_COLOR,
				border_radius = ui.border_radius_all(6),
			},
			name = "popup_btn",
		).clicked {
			data.popup_clicks += 1
		}

		if ui.button(
			ctx,
			"Close",
			ui.Style {
				sizing_x = ui.sizing_fit(),
				background_fill = CLOSE_BTN_COLOR,
				border_radius = ui.border_radius_all(6),
			},
			name = "popup_close_btn",
		).clicked {
			data.show_popup = false
		}

		ui.end_container(ctx) // popup_actions

		ui.end_container(ctx) // popup_panel
	}

	ui.end_container(ctx) // layered_area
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
		title = "Hit Test Demo",
		window_size = {800, 600},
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

	scratch_arena := virtual.Arena{}
	scratch_err := virtual.arena_init_buffer(
		&scratch_arena,
		make([]u8, 16 * mem.Kilobyte, arena_allocator),
	)
	assert(scratch_err == .None)

	my_data := Data {
		show_popup = true,
		scratch    = virtual.arena_allocator(&scratch_arena),
	}
	app.run(my_app, &my_data, update_and_draw)
}
