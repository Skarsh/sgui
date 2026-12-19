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
		{
			width = ui.pct(1.0),
			height = ui.pct(1.0),
			direction = .Column,
			padding = 20,
			gap = 16,
			bg = WINDOW_BG,
		},
		name = "main_container",
	)

	// --- Top Status Bar ---
	ui.begin_container(
		ctx,
		{width = ui.grow(), direction = .Row, align = {y = .Center}, gap = 16},
		name = "header",
	)

	status := fmt.aprintf(
		"Background clicks: %d   |   Popup clicks: %d",
		data.bg_clicks,
		data.popup_clicks,
		allocator = data.scratch,
	)
	ui.text(ctx, status, {text_color = TEXT_PRIMARY}, name = "status_text")

	ui.spacer(ctx)

	toggle_label := "Hide Popup" if data.show_popup else "Show Popup"
	if ui.button(ctx, toggle_label, {bg = POPUP_BTN_COLOR, radius = 6}, name = "toggle_popup_btn").clicked {
		data.show_popup = !data.show_popup
	}

	ui.end_container(ctx) // header

	// --- Layered Area: Scrollable Background List + Anchored Popup on Top ---
	ui.begin_container(
		ctx,
		{width = ui.grow(), height = ui.grow(), direction = .Column},
		name = "layered_area",
	)

	// Back layer: scrollable list of full-width buttons
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			height = ui.grow(),
			direction = .Column,
			padding = 16,
			gap = 10,
			bg = LIST_BG,
			radius = 8,
			scroll = {.Y},
		},
		name = "scroll_list",
	)

	for i in 1 ..= 10 {
		ui.push_id(ctx, i)
		label := fmt.aprintf("Background Button %d", i, allocator = data.scratch)
		if ui.button(
			ctx,
			label,
			{
				width = ui.grow(),
				height = 64,
				bg = BG_BUTTON_COLOR,
				text_align = {.Left, .Center},
				padding = ui.xy(20, 0),
				radius = 6,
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
			{
				position = .Anchored,
				align = {.Center, .Center},
				width = 440,
				height = 260,
				direction = .Column,
				padding = 24,
				gap = 14,
				bg = POPUP_BG,
				radius = 12,
			},
			name = "popup_panel",
		)

		ui.text(ctx, "Popup Panel (Front Layer)", {text_color = TEXT_PRIMARY}, name = "popup_title")
		ui.text(
			ctx,
			"Hover, click, or scroll on the empty area of this panel. Background buttons and scrolling behind it should be blocked.",
			{width = ui.grow(), text_color = TEXT_MUTED},
			name = "popup_desc",
		)

		ui.spacer(ctx)

		ui.begin_container(
			ctx,
			{width = ui.grow(), direction = .Row, gap = 12},
			name = "popup_actions",
		)

		if ui.button(
			ctx,
			"Popup Button",
			{width = ui.grow(), bg = POPUP_BTN_COLOR, radius = 6},
			name = "popup_btn",
		).clicked {
			data.popup_clicks += 1
		}

		if ui.button(
			ctx,
			"Close",
			{width = ui.fit(), bg = CLOSE_BTN_COLOR, radius = 6},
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
		text_cache_mem      = make([]u8, 1 * mem.Megabyte, arena_allocator),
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
