package main

import "core:encoding/hex"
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
	r:       f32,
	g:       f32,
	b:       f32,
	a:       f32,
	buf:     textpkg.Text_Buffer,
	scratch: mem.Allocator,
}

// --- Style Palette ---
WINDOW_BG :: base.Color{30, 30, 30, 255}
PANEL_BG :: base.Color{45, 45, 45, 255}
ITEM_BG :: base.Color{60, 60, 60, 255}
TEXT_COLOR :: base.Color{220, 220, 220, 255}
BORDER_COLOR :: base.Color{75, 75, 75, 255}

RED_COLOR :: base.Color{217, 74, 74, 255}
GREEN_COLOR :: base.Color{99, 217, 74, 255}
BLUE_COLOR :: base.Color{74, 99, 217, 255}
ALPHA_COLOR :: base.Color{200, 200, 200, 255}
THUMB_BORDER_COLOR :: base.Color{240, 240, 240, 255}


make_slider_row :: proc(
	ctx: ^ui.Context,
	id_suffix, label: string,
	value: ^f32,
	color: base.Color,
	scratch: mem.Allocator,
) -> ui.Comm {
	comm: ui.Comm

	ui.push_id(ctx, id_suffix)
	defer ui.pop_id(ctx)

	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_fit(),
			layout_direction = .Left_To_Right,
			alignment_y = .Center,
			child_gap = 10,
		},
		name = fmt.aprintf("%s_slider_row", id_suffix, allocator = scratch),
	)
	ui.text(
		ctx,
		label,
		ui.Style{sizing_x = ui.sizing_fit(), sizing_y = ui.sizing_fit(), text_fill = color},
		name = fmt.aprintf("%s_label", id_suffix, allocator = scratch),
	)

	comm = ui.slider(
		ctx,
		value,
		0,
		1,
		.X,
		{},
		ui.Style {
			sizing_x = ui.sizing_fixed(20),
			sizing_y = ui.sizing_fixed(20),
			background_fill = color,
			border = ui.border_all(2),
		},
		track_name = fmt.aprintf("%s_slider", id_suffix, allocator = scratch),
		thumb_name = fmt.aprintf("%s_thumb", id_suffix, allocator = scratch),
	)
	value_str := fmt.aprintf("%02x", u8(value^ * 255), allocator = scratch)
	ui.text(
		ctx,
		value_str,
		ui.Style {
			sizing_x = ui.sizing_fit(),
			sizing_y = ui.sizing_fit(),
			text_alignment_x = .Right,
		},
		name = fmt.aprintf("%s_value", id_suffix, allocator = scratch),
	)

	ui.end_container(ctx)


	return comm
}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	ui.begin(ctx)
	free_all(data.scratch)

	// --- Global Style Scope ---
	ui.push_style(ctx, ui.Style{background_fill = WINDOW_BG, text_fill = TEXT_COLOR})
	defer ui.pop_style(ctx)

	// --- Main Panel (centered) ---
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_percent(1.0),
			sizing_y = ui.sizing_percent(1.0),
			alignment_x = .Center,
			alignment_y = .Center,
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "main_panel",
	)
	ui.begin_container(
		ctx,
		ui.Style {
			alignment_x = .Center,
			alignment_y = .Center,
			layout_direction = .Top_To_Bottom,
			padding = ui.padding_all(15),
			child_gap = 10,
			border_radius = ui.border_radius_all(10),
			background_fill = PANEL_BG,
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "panel",
	)

	// --- Color Viewer ---
	color_viewer_size: f32 = 300
	ui.container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_fixed(color_viewer_size),
			sizing_y = ui.sizing_fixed(color_viewer_size),
			border_radius = ui.border_radius_all(color_viewer_size / 2),
			alignment_x = .Center,
			border = ui.border_all(4),
			background_fill = base.fill_color(
				u8(data.r * 255),
				u8(data.g * 255),
				u8(data.b * 255),
				u8(data.a * 255),
			),
			border_fill = base.Color {
				u8(data.r * 200),
				u8(data.g * 200),
				u8(data.b * 200),
				u8(data.a * 200),
			},
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "color_viewer",
	)

	// --- Sliders ---
	red_comm := make_slider_row(ctx, "red", "R", &data.r, RED_COLOR, data.scratch)
	green_comm := make_slider_row(ctx, "green", "G", &data.g, GREEN_COLOR, data.scratch)
	blue_comm := make_slider_row(ctx, "blue", "B", &data.b, BLUE_COLOR, data.scratch)
	alpha_comm := make_slider_row(ctx, "alpha", "A", &data.a, ALPHA_COLOR, data.scratch)

	// --- Hex Input ---
	hex_comm: ui.Comm
	ui.begin_container(
		ctx,
		ui.Style {
			sizing_x = ui.sizing_grow(),
			sizing_y = ui.sizing_fit(),
			layout_direction = .Left_To_Right,
			alignment_y = .Center,
			padding = ui.padding_xy(5, 10),
			border_radius = ui.border_radius_all(5),
			child_gap = 10,
			background_fill = ITEM_BG,
			capability_flags = ui.Capability_Flags{.Background},
		},
		name = "hex_container",
	)
	hex_label_str := "#"
	ui.text(
		ctx,
		hex_label_str,
		ui.Style{sizing_x = ui.sizing_fit(), sizing_y = ui.sizing_fit()},
		name = "hex_label",
	)

	hex_comm = ui.text_input(
		ctx,
		&data.buf,
		ui.Style{background_fill = base.fill_color(0, 0, 0, 0)},
		name = "hex_field",
	)

	ui.end_container(ctx)


	// Update hex input field text to that of the sliders
	// if sliders are dragged.
	hex_from_sliders := fmt.aprintf(
		"%02x%02x%02x%02x",
		u8(data.r * 255),
		u8(data.g * 255),
		u8(data.b * 255),
		u8(data.a * 255),
		allocator = data.scratch,
	)
	hex_from_input := hex_comm.text
	is_dragging_slider := red_comm.held || green_comm.held || blue_comm.held || alpha_comm.held

	if is_dragging_slider {
		// Sliders are source of truth, update text field
		_ = textpkg.text_buffer_set(&data.buf, hex_from_sliders)
	} else if hex_from_input != hex_from_sliders && len(hex_from_input) >= 8 {
		// Text field is source of truth, update sliders
		if r, r_ok := hex.decode_sequence(hex_from_input[0:2]); r_ok {
			data.r = f32(r) / 255
		}
		if g, g_ok := hex.decode_sequence(hex_from_input[2:4]); g_ok {
			data.g = f32(g) / 255
		}
		if b, b_ok := hex.decode_sequence(hex_from_input[4:6]); b_ok {
			data.b = f32(b) / 255
		}
		if a, a_ok := hex.decode_sequence(hex_from_input[6:8]); a_ok {
			data.a = f32(a) / 255
		}
	}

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
		draw_command_buffer = make([]ui.Draw_Command, 1024, arena_allocator),
	}

	config := app.App_Config {
		title = "Color Picker App",
		window_size = {1280, 720},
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

	scratch_arena := virtual.Arena{}
	scratch_err := virtual.arena_init_buffer(
		&scratch_arena,
		make([]u8, 16 * mem.Kilobyte, arena_allocator),
	)
	assert(scratch_err == .None)

	buf := make([]u8, 8)
	defer delete(buf)

	my_data := Data {
		r       = 0.5,
		g       = 0.5,
		b       = 0.5,
		a       = 1.0,
		buf     = textpkg.make_fixed_text_buffer(buf, "7f7f7fff"),
		scratch = virtual.arena_allocator(&scratch_arena),
	}

	app.run(my_app, &my_data, update_and_draw)
}
