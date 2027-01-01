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

Anchor_Mode :: enum {
	Below,
	Side,
}

Data :: struct {
	anchor_pos:    base.Vec2,
	mode:          Anchor_Mode,
	menu_open:     bool,
	tall_menu:     bool,
	centered_open: bool,
	cursor_open:   bool,
	cursor_pos:    base.Vec2,
}

BTN_BG :: base.Color{60, 66, 82, 255}
BTN_ACTIVE_BG :: base.Color{72, 110, 168, 255}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	if base.is_mouse_pressed(ctx.interaction.input^, .Right) {
		mouse := ctx.interaction.input.mouse_pos
		data.cursor_pos = {f32(mouse.x), f32(mouse.y)}
		data.cursor_open = true
	}

	ui.begin(ctx)

	ui.begin_container(
		ctx,
		ui.Style {
			width = ui.pct(1.0),
			height = ui.pct(1.0),
			direction = .Column,
			bg = {20, 22, 28, 255},
		},
		id = "app_root",
	)

	// Top toolbar (controls live in Base so clicks work before layer hit-testing)
	ui.begin_container(
		ctx,
		ui.Style {
			width = ui.pct(1.0),
			height = ui.fit(),
			direction = .Row,
			padding = ui.xy(12, 8),
			gap = 8,
			align = {y = .Center},
			bg = {30, 34, 44, 255},
			border = ui.Box{bottom = 1},
			border_color = {55, 62, 78, 255},
		},
		id = "toolbar",
	)

	mode_label := "Mode: Below (Y flip)" if data.mode == .Below else "Mode: Side (X flip)"
	if ui.button(ctx, mode_label, ui.Style{padding = ui.xy(10, 6), bg = BTN_ACTIVE_BG, radius = 4}, id = "mode_btn").clicked {
		data.mode = .Side if data.mode == .Below else .Below
	}

	size_label := "Menu: Tall (380px)" if data.tall_menu else "Menu: Normal"
	if ui.button(ctx, size_label, ui.Style{padding = ui.xy(10, 6), bg = BTN_ACTIVE_BG if data.tall_menu else BTN_BG, radius = 4}, id = "size_btn").clicked {
		data.tall_menu = !data.tall_menu
	}

	if ui.button(ctx, "Toggle Menu", ui.Style{padding = ui.xy(10, 6), bg = BTN_ACTIVE_BG if data.menu_open else BTN_BG, radius = 4}, id = "menu_btn").clicked {
		data.menu_open = !data.menu_open
	}

	if ui.button(ctx, "Centered Box", ui.Style{padding = ui.xy(10, 6), bg = BTN_ACTIVE_BG if data.centered_open else BTN_BG, radius = 4}, id = "center_btn").clicked {
		data.centered_open = !data.centered_open
	}

	if data.cursor_open {
		if ui.button(ctx, "Clear Cursor Box", ui.Style{padding = ui.xy(10, 6), bg = {150, 65, 65, 255}, radius = 4}, id = "clear_cursor_btn").clicked {
			data.cursor_open = false
		}
	}

	ui.end_container(ctx) // toolbar

	// Interactive canvas area
	ui.begin_container(
		ctx,
		ui.Style {
			width = ui.pct(1.0),
			height = ui.grow(),
			direction = .Column,
			padding = 14,
			gap = 6,
		},
		id = "canvas",
	)

	ui.text(
		ctx,
		"Drag the blue 'Anchor Target' button near any window edge to test flip & clamp.\n" +
		"Right-click anywhere (try near the bottom-right corner!) to test cursor clamping.",
		ui.Style{text_color = {165, 175, 198, 255}},
		id = "hint",
	)

	pos_info := fmt.aprintf(
		"Target pos: (%.0f, %.0f)  |  Window: %dx%d",
		data.anchor_pos.x,
		data.anchor_pos.y,
		ctx.window_size.x,
		ctx.window_size.y,
		allocator = ctx.frame_allocator,
	)
	ui.text(ctx, pos_info, ui.Style{text_color = {120, 135, 160, 255}}, id = "coords")

	// Draggable trigger button (anchored inside canvas)
	target_comm := ui.button(
		ctx,
		"Drag Me (Anchor Target)",
		ui.Style {
			position = .Anchored,
			offset = data.anchor_pos,
			padding = ui.xy(14, 10),
			bg = {56, 105, 175, 255},
			border = 1,
			border_color = {120, 170, 240, 255},
			radius = 6,
		},
		id = "anchor_target",
	)
	if target_comm.held {
		data.anchor_pos += target_comm.drag_delta
	}

	// 1. Widget-anchored overlay (tests flip on overflow + clamp)
	if data.menu_open {
		target_pt: ui.Anchor_Point
		self_pt: ui.Anchor_Point
		offset: base.Vec2
		if data.mode == .Below {
			target_pt = {.Left, .Bottom}
			self_pt = {.Left, .Top}
			offset = {0, 8}
		} else {
			target_pt = {.Right, .Top}
			self_pt = {.Left, .Top}
			offset = {8, 0}
		}

		menu_height: ui.Size_Value = ui.fixed(380) if data.tall_menu else ui.fit()

		ui.begin_layer(
			ctx,
			ui.Style {
				width = 240,
				height = menu_height,
				direction = .Column,
				padding = 10,
				gap = 6,
				bg = {42, 48, 64, 255},
				border = 2,
				border_color = {230, 150, 70, 255},
				radius = 6,
				clip = {.X, .Y},
			},
			anchor = {
				target = target_comm.element_ref,
				target_point = target_pt,
				self_point = self_pt,
				offset = offset,
			},
			name = "Anchored Menu",
			id = "anchored_menu",
		)
		ui.text(ctx, "Anchored Overlay", ui.Style{text_color = {245, 195, 115, 255}}, id = "m_hdr")
		ui.text(ctx, "- Option 1", ui.Style{text_color = {210, 215, 230, 255}}, id = "m_1")
		ui.text(ctx, "- Option 2", ui.Style{text_color = {210, 215, 230, 255}}, id = "m_2")
		ui.text(ctx, "- Option 3", ui.Style{text_color = {210, 215, 230, 255}}, id = "m_3")
		if data.tall_menu {
			ui.text(
				ctx,
				"(Too tall for both sides:\nrejects flip and clamps!)",
				ui.Style{text_color = {235, 130, 130, 255}},
				id = "m_tall_note",
			)
		}
		ui.end_layer(ctx)
	}

	// 2. Viewport-centered overlay (resize window to verify auto-centering)
	if data.centered_open {
		ui.begin_layer(
			ctx,
			ui.Style {
				width = 280,
				padding = 16,
				direction = .Column,
				gap = 6,
				bg = {48, 40, 68, 255},
				border = 2,
				border_color = {165, 130, 230, 255},
				radius = 8,
			},
			anchor = {target_point = {.Center, .Center}, self_point = {.Center, .Center}},
			name = "Centered Box",
			id = "centered_box",
		)
		ui.text(
			ctx,
			"Viewport Centered",
			ui.Style{text_color = {225, 210, 255, 255}},
			id = "c_hdr",
		)
		ui.text(
			ctx,
			"Resize the window to watch this stay centered.",
			ui.Style{text_wrap = .Wrap, text_color = {185, 175, 210, 255}},
			id = "c_body",
		)
		ui.end_layer(ctx)
	}

	// 3. Cursor-anchored overlay (target == NIL_REF -> clamps without flipping)
	if data.cursor_open {
		ui.begin_layer(
			ctx,
			ui.Style {
				width = 190,
				padding = 10,
				direction = .Column,
				gap = 4,
				bg = {36, 56, 48, 255},
				border = 2,
				border_color = {95, 200, 145, 255},
				radius = 6,
			},
			anchor = {offset = data.cursor_pos},
			name = "Cursor Menu",
			id = "cursor_menu",
		)
		ui.text(ctx, "Cursor Overlay", ui.Style{text_color = {145, 235, 180, 255}}, id = "k_hdr")
		ui.text(ctx, "Clamps to window", ui.Style{text_color = {205, 225, 215, 255}}, id = "k_1")
		ui.text(ctx, "without flipping!", ui.Style{text_color = {205, 225, 215, 255}}, id = "k_2")
		ui.end_layer(ctx)
	}

	ui.end_container(ctx) // canvas
	ui.end_container(ctx) // app_root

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
		title        = "Layers Positioning & Overflow Demo",
		window_size  = {820, 560},
		font_configs = {
			base.Font_Config{"data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf", 16, nil},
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

	my_data := Data {
		anchor_pos = {160, 140},
		menu_open  = true,
	}

	app.run(my_app, &my_data, update_and_draw)
}
