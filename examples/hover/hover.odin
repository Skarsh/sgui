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
	card_hovered:  bool,
	delete_clicks: int,
	scratch:       mem.Allocator,
}

WINDOW_BG :: base.Color{28, 28, 34, 255}
CARD_BG :: base.Color{42, 46, 56, 255}
CARD_HOVER_BG :: base.Color{46, 118, 128, 255}
BTN_BG :: base.Color{66, 70, 84, 255}
DELETE_BG :: base.Color{178, 58, 58, 255}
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
			padding = 24,
			gap = 20,
			bg = WINDOW_BG,
		},
		name = "main_container",
	)

	// --- Case 1: Custom hover card (NO .Hot_Animation) ---
	ui.text(
		ctx,
		"1. Custom hover card (no .Hot_Animation) - should turn teal on hover",
		{text_color = TEXT_MUTED},
		name = "case1_label",
	)

	card_bg := CARD_HOVER_BG if data.card_hovered else CARD_BG
	card_comm := ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			height = 72,
			align = {y = .Center},
			padding = ui.xy(20, 0),
			bg = card_bg,
			radius = 8,
		},
		name = "custom_card",
	)
	data.card_hovered = card_comm.hovering

	card_text := fmt.aprintf(
		"Hover me!   card_comm.hovering = %v",
		card_comm.hovering,
		allocator = data.scratch,
	)
	ui.text(ctx, card_text, {text_color = TEXT_PRIMARY}, name = "custom_card_text")
	ui.end_container(ctx) // custom_card

	// --- Case 2: Hover-reveal row with child button ---
	ui.text(
		ctx,
		"2. Hover row to reveal Delete button, then move onto Delete",
		{text_color = TEXT_MUTED},
		name = "case2_label",
	)

	row_comm := ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			height = 72,
			direction = .Row,
			align = {y = .Center},
			padding = ui.xy(20, 0),
			bg = CARD_BG,
			radius = 8,
			capabilities = {.Hot_Animation},
		},
		name = "hover_row",
	)

	row_text := fmt.aprintf(
		"Task item   |   row.hovering = %v   |   delete clicks: %d",
		row_comm.hovering,
		data.delete_clicks,
		allocator = data.scratch,
	)
	ui.text(ctx, row_text, {text_color = TEXT_PRIMARY}, name = "hover_row_text")

	ui.spacer(ctx)

	if row_comm.hovering {
		if ui.button(ctx, "Delete", {bg = DELETE_BG, radius = 6}, name = "delete_btn").clicked {
			data.delete_clicks += 1
		}
	}

	ui.end_container(ctx) // hover_row

	// --- Case 3: Press and drag outside button ---
	ui.text(
		ctx,
		"3. Press and hold button, then drag cursor outside it",
		{text_color = TEXT_MUTED},
		name = "case3_label",
	)

	drag_comm := ui.button(
		ctx,
		"Hold mouse down and drag outside me",
		{width = 420, height = 56, bg = BTN_BG, radius = 8},
		name = "drag_btn",
	)

	drag_status := fmt.aprintf(
		"drag_btn.hovering = %v   |   drag_btn.held = %v",
		drag_comm.hovering,
		drag_comm.held,
		allocator = data.scratch,
	)
	ui.text(ctx, drag_status, {text_color = TEXT_PRIMARY}, name = "drag_status")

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
		title = "Hover Demo",
		window_size = {820, 480},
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
		scratch = virtual.arena_allocator(&scratch_arena),
	}
	app.run(my_app, &my_data, update_and_draw)
}
