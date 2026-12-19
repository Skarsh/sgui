package main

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


// Theme struct for switchable color schemes
Theme :: struct {
	bg_main:        base.Color,
	bg_sidebar:     base.Color,
	bg_card:        base.Color,
	bg_input:       base.Color,
	accent_primary: base.Color,
	accent_success: base.Color,
	accent_warning: base.Color,
	accent_danger:  base.Color,
	text_primary:   base.Color,
	text_secondary: base.Color,
	text_muted:     base.Color,
	border:         base.Color,
}

// Dark theme
DARK_THEME :: Theme {
	bg_main        = {18, 18, 24, 255},
	bg_sidebar     = {24, 26, 33, 255},
	bg_card        = {32, 34, 42, 255},
	bg_input       = {42, 44, 54, 255},
	accent_primary = {99, 102, 241, 255},
	accent_success = {34, 197, 94, 255},
	accent_warning = {234, 179, 8, 255},
	accent_danger  = {239, 68, 68, 255},
	text_primary   = {243, 244, 246, 255},
	text_secondary = {156, 163, 175, 255},
	text_muted     = {107, 114, 128, 255},
	border         = {55, 58, 70, 255},
}

// Light theme
LIGHT_THEME :: Theme {
	bg_main        = {245, 245, 250, 255},
	bg_sidebar     = {255, 255, 255, 255},
	bg_card        = {255, 255, 255, 255},
	bg_input       = {240, 240, 245, 255},
	accent_primary = {79, 70, 229, 255},
	accent_success = {22, 163, 74, 255},
	accent_warning = {202, 138, 4, 255},
	accent_danger  = {220, 38, 38, 255},
	text_primary   = {17, 24, 39, 255},
	text_secondary = {75, 85, 99, 255},
	text_muted     = {107, 114, 128, 255},
	border         = {209, 213, 219, 255},
}

get_theme :: proc(dark_mode: bool) -> Theme {
	return DARK_THEME if dark_mode else LIGHT_THEME
}

Data :: struct {
	// Settings
	notifications:   bool,
	dark_mode:       bool,
	auto_save:       bool,
	// Sliders
	volume:          f32,
	brightness:      f32,
	// Stats
	active_users:    int,
	total_orders:    int,
	revenue:         f32,
	conversion_rate: f32,
	// Navigation
	selected_nav:    int,
	// Text input buffers
	search_buf:      textpkg.Text_Buffer,
	username_buf:    textpkg.Text_Buffer,
	email_buf:       textpkg.Text_Buffer,
	// Per-frame scratch allocator for formatted labels
	scratch:         mem.Allocator,
}

build_ui :: proc(ctx: ^ui.Context, data: ^Data) {
	theme := get_theme(data.dark_mode)

	ui.begin(ctx)
	free_all(data.scratch)

	ui.push_text_color(ctx, theme.text_primary)
	defer ui.pop_text_color(ctx)

	// Main layout container (ui.begin already creates implicit root)
	ui.begin_container(
		ctx,
		{width = ui.pct(1.0), height = ui.pct(1.0), bg = theme.bg_main, direction = .Row},
		name = "layout",
	)
	// ==========================================
	// SIDEBAR (1 part) - demonstrates 1:4 ratio
	// ==========================================
	build_sidebar(ctx, data, theme)

	// ==========================================
	// MAIN CONTENT (4 parts)
	// ==========================================
	build_main_content(ctx, data, theme)

	ui.end_container(ctx)

	ui.end(ctx)
}

build_sidebar :: proc(ctx: ^ui.Context, data: ^Data, theme: Theme) {
	ui.begin_container(
		ctx,
		{
			width = ui.grow(1, min = 180, max = 250),
			height = ui.grow(),
			bg = theme.bg_sidebar,
			direction = .Column,
			padding = 16,
			gap = 8,
		},
		name = "sidebar",
	)
	// Logo/Title
	ui.text(ctx, "Dashboard", {width = ui.grow(), text_align = {x = .Center}}, name = "logo")

	ui.container(ctx, {height = 24}, name = "logo_spacer")

	// Navigation items
	nav_items := []string{"Overview", "Analytics", "Users", "Settings", "Help"}
	for item, i in nav_items {
		is_selected := data.selected_nav == i
		bg_color := theme.accent_primary if is_selected else theme.bg_sidebar
		text_color := theme.text_primary if is_selected else theme.text_secondary

		ui.push_id(ctx, i)
		comm := ui.button(
			ctx,
			item,
			{
				width = ui.grow(),
				height = 40,
				bg = bg_color,
				text_color = text_color,
				radius = 6,
				text_align = {x = .Left},
				padding = ui.xy(0, 12),
			},
			name = fmt.aprintf("nav_%d", i, allocator = data.scratch),
		)
		ui.pop_id(ctx)
		if comm.clicked {
			data.selected_nav = i
		}
	}

	// Spacer pushes user section to bottom
	ui.spacer(ctx)

	// User section at bottom
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			direction = .Row,
			gap = 12,
			padding = 12,
			bg = theme.bg_card,
			radius = 8,
			align = {y = .Center},
		},
		name = "user_section",
	)
	// Avatar placeholder
	ui.container(ctx, {width = 36, height = 36, bg = theme.accent_primary, radius = 18}, name = "avatar")
	// User info - grows to fill remaining space
	ui.begin_container(ctx, {width = ui.grow(), direction = .Column, gap = 2}, name = "user_info")
	ui.text(ctx, "John Doe", name = "user_name")
	ui.text(ctx, "Admin", {text_color = theme.text_muted}, name = "user_role")

	ui.end_container(ctx)

	ui.end_container(ctx)

	ui.end_container(ctx)

}

build_main_content :: proc(ctx: ^ui.Context, data: ^Data, theme: Theme) {
	ui.begin_container(
		ctx,
		{width = ui.grow(4), height = ui.grow(), direction = .Column, padding = 24, gap = 24},
		name = "main_content",
	)
	// Header with search
	build_header(ctx, data, theme)

	// Stats row - 4 equal cards
	build_stats_row(ctx, data, theme)

	// Main panels - 2:1 ratio
	ui.begin_container(
		ctx,
		{width = ui.grow(), height = ui.grow(), direction = .Row, gap = 24},
		name = "panels_row",
	)
	// Left panel (2 parts) - Form
	build_form_panel(ctx, data, theme, "form_panel")

	// Right panel (1 part) - Settings
	build_settings_panel(ctx, data, theme, "settings_panel")

	ui.end_container(ctx)

	ui.end_container(ctx)

}

build_header :: proc(ctx: ^ui.Context, data: ^Data, theme: Theme) {
	ui.begin_container(
		ctx,
		{width = ui.grow(), direction = .Row, gap = 16, align = {y = .Center}},
		name = "header",
	)
	// Title
	ui.text(ctx, "Welcome back, John!", name = "page_title")

	// Spacer - push search and buttons to right
	ui.spacer(ctx)

	// Search bar - constrained width with min/max
	ui.text_input(
		ctx,
		&data.search_buf,
		style = {
			width = ui.grow(min = 200, max = 300),
			height = 40,
			bg = theme.bg_input,
			radius = 8,
			text_color = theme.text_primary,
		},
		name = "search",
	)

	// Action buttons
	ui.button(
		ctx,
		"Alerts",
		{height = 40, bg = theme.bg_card, text_color = theme.text_primary, radius = 8},
		name = "btn_notifications",
	)
	ui.button(
		ctx,
		"+ New",
		{height = 40, bg = theme.accent_primary, text_color = DARK_THEME.text_primary, radius = 8},
		name = "btn_new",
	)

	ui.end_container(ctx)

}

build_stats_row :: proc(ctx: ^ui.Context, data: ^Data, theme: Theme) {
	// ==========================================
	// EQUAL DISTRIBUTION - 4 cards with factor=1
	// Each gets exactly 25% of available space
	// ==========================================
	ui.begin_container(ctx, {width = ui.grow(), direction = .Row, gap = 16}, name = "stats_row")
	stat_card(
		ctx,
		"stat_users",
		"Active Users",
		fmt.aprintf("%d", data.active_users, allocator = data.scratch),
		theme.accent_primary,
		theme,
		data.scratch,
	)
	stat_card(
		ctx,
		"stat_orders",
		"Total Orders",
		fmt.aprintf("%d", data.total_orders, allocator = data.scratch),
		theme.accent_success,
		theme,
		data.scratch,
	)
	stat_card(
		ctx,
		"stat_revenue",
		"Revenue",
		fmt.aprintf("$%.0f", data.revenue, allocator = data.scratch),
		theme.accent_warning,
		theme,
		data.scratch,
	)
	stat_card(
		ctx,
		"stat_conversion",
		"Conversion",
		fmt.aprintf("%.1f%%", data.conversion_rate, allocator = data.scratch),
		theme.accent_danger,
		theme,
		data.scratch,
	)

	ui.end_container(ctx)

}

stat_card :: proc(
	ctx: ^ui.Context,
	name: string,
	label: string,
	value: string,
	accent: base.Color,
	theme: Theme,
	scratch: mem.Allocator,
) {
	ui.push_id(ctx, name)
	defer ui.pop_id(ctx)
	ui.begin_container(
		ctx,
		{
			// Equal grow factor - all cards same size
			width        = ui.grow(),
			direction    = .Column,
			padding      = 20,
			gap          = 8,
			bg           = theme.bg_card,
			radius       = 12,
			border       = 1,
			border_color = theme.border,
		},
		name,
	)

	// Accent bar
	ui.container(
		ctx,
		{width = 40, height = 4, bg = accent, radius = 2},
		name = fmt.aprintf("%s_accent", name, allocator = scratch),
	)
	ui.text(
		ctx,
		label,
		{text_color = theme.text_secondary},
		name = fmt.aprintf("%s_label", name, allocator = scratch),
	)
	ui.text(ctx, value, name = fmt.aprintf("%s_value", name, allocator = scratch))

	ui.end_container(ctx)

}

build_form_panel :: proc(ctx: ^ui.Context, data: ^Data, theme: Theme, name: string) {
	// ==========================================
	// 2:1 RATIO - Form panel gets 2 parts
	// ==========================================
	ui.push_id(ctx, name)
	defer ui.pop_id(ctx)

	ui.begin_container(
		ctx,
		{
			width = ui.grow(2),
			height = ui.grow(),
			direction = .Column,
			padding = 24,
			gap = 20,
			bg = theme.bg_card,
			radius = 12,
		},
		name = name,
	)
	// Panel header
	ui.text(ctx, "User Profile", name = "form_title")

	// Form fields
	form_field(ctx, "username_field", "Username", &data.username_buf, theme, data.scratch)
	form_field(ctx, "email_field", "Email", &data.email_buf, theme, data.scratch)

	// Sliders section
	ui.text(ctx, "Preferences", {text_color = theme.text_secondary}, name = "sliders_title")

	slider_field(ctx, "volume_field", "Volume", &data.volume, theme, data.scratch)
	slider_field(ctx, "brightness_field", "Brightness", &data.brightness, theme, data.scratch)


	// Spacer
	ui.spacer(ctx)

	// Action buttons row - demonstrates equal distribution
	ui.begin_container(ctx, {width = ui.grow(), direction = .Row, gap = 12}, name = "form_actions")
	// Cancel and Save buttons - equal width (both factor=1)
	ui.button(
		ctx,
		"Cancel",
		{
			width = ui.grow(),
			height = 44,
			bg = theme.bg_input,
			text_color = theme.text_primary,
			radius = 8,
		},
		name = "btn_cancel",
	)
	ui.button(
		ctx,
		"Save Changes",
		{
			width = ui.grow(),
			height = 44,
			bg = theme.accent_primary,
			text_color = DARK_THEME.text_primary,
			radius = 8,
		},
		name = "btn_save",
	)

	ui.end_container(ctx)


	ui.end_container(ctx)

}

form_field :: proc(
	ctx: ^ui.Context,
	name: string,
	label: string,
	buf: ^textpkg.Text_Buffer,
	theme: Theme,
	scratch: mem.Allocator,
) {
	ui.push_id(ctx, name)
	defer ui.pop_id(ctx)

	ui.begin_container(ctx, {width = ui.grow(), direction = .Column, gap = 8}, name)
	ui.text(
		ctx,
		label,
		{text_color = theme.text_secondary},
		name = fmt.aprintf("%s_label", name, allocator = scratch),
	)
	ui.text_input(
		ctx,
		buf,
		style = {
			width = ui.grow(),
			height = 44,
			bg = theme.bg_input,
			radius = 8,
			border = 1,
			border_color = theme.border,
			text_color = theme.text_primary,
		},
		name = fmt.aprintf("%s_input", name, allocator = scratch),
	)

	ui.end_container(ctx)

}

slider_field :: proc(
	ctx: ^ui.Context,
	name: string,
	label: string,
	value: ^f32,
	theme: Theme,
	scratch: mem.Allocator,
) {
	ui.push_id(ctx, name)
	defer ui.pop_id(ctx)

	ui.begin_container(
		ctx,
		{width = ui.grow(), direction = .Row, gap = 16, align = {y = .Center}},
		name,
	)
	// Label - grows with weight 1
	ui.text(
		ctx,
		label,
		{width = ui.grow(1), text_color = theme.text_secondary},
		name = fmt.aprintf("%s_label", name, allocator = scratch),
	)
	// Slider - grows with weight 3
	ui.slider(
		ctx,
		value,
		0.0,
		1.0,
		style = {width = ui.grow(3), height = 8, bg = theme.bg_input, radius = 4},
		track_name = fmt.aprintf("%s_slider", name, allocator = scratch),
		thumb_name = fmt.aprintf("%s_thumb", name, allocator = scratch),
	)
	// Value display - grow with weight 0.5
	ui.text(
		ctx,
		fmt.aprintf("%.0f%%", value^ * 100, allocator = scratch),
		{width = ui.grow(0.5), text_color = theme.text_muted, text_align = {x = .Right}},
		name = fmt.aprintf("%s_value", name, allocator = scratch),
	)

	ui.end_container(ctx)

}

build_settings_panel :: proc(ctx: ^ui.Context, data: ^Data, theme: Theme, name: string) {
	// ==========================================
	// 2:1 RATIO - Settings panel gets 1 part
	// Also demonstrates min constraint
	// ==========================================
	ui.push_id(ctx, name)
	defer ui.pop_id(ctx)

	ui.begin_container(
		ctx,
		{
			width = ui.grow(1, min = 250),
			height = ui.grow(),
			direction = .Column,
			padding = 24,
			gap = 16,
			bg = theme.bg_card,
			radius = 12,
		},
		name = "settings_panel",
	)
	ui.text(ctx, "Quick Settings", name = "settings_title")

	// Toggle settings
	toggle_setting(
		ctx,
		"Notifications",
		&data.notifications,
		theme,
		"toggle_notifications",
		data.scratch,
	)
	toggle_setting(ctx, "Dark Mode", &data.dark_mode, theme, "toggle_dark_mode", data.scratch)
	toggle_setting(ctx, "Auto Save", &data.auto_save, theme, "toggle_auto_save", data.scratch)

	ui.spacer(ctx)

	// Status indicators - demonstrates 1:1:1 equal distribution
	ui.text(ctx, "System Status", {text_color = theme.text_secondary}, name = "status_title")

	ui.begin_container(ctx, {width = ui.grow(), direction = .Row, gap = 8}, name = "status_row")
	status_indicator(ctx, "API", theme.accent_success, theme, "status_api", data.scratch)
	status_indicator(ctx, "DB", theme.accent_success, theme, "status_db", data.scratch)
	status_indicator(ctx, "CDN", theme.accent_warning, theme, "status_cdn", data.scratch)

	ui.end_container(ctx)


	ui.spacer(ctx)

	// Danger zone
	ui.text(ctx, "Danger Zone", {text_color = theme.accent_danger}, name = "danger_title")
	ui.button(
		ctx,
		"Reset All Settings",
		{
			width = ui.grow(),
			height = 40,
			bg = theme.accent_danger,
			text_color = DARK_THEME.text_primary,
			radius = 8,
		},
		name = "btn_reset",
	)

	ui.end_container(ctx)

}

toggle_setting :: proc(
	ctx: ^ui.Context,
	label: string,
	value: ^bool,
	theme: Theme,
	name: string,
	scratch: mem.Allocator,
) {
	ui.push_id(ctx, name)
	defer ui.pop_id(ctx)
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			direction = .Row,
			gap = 12,
			align = {y = .Center},
			padding = ui.xy(12, 0),
		},
		name = name,
	)
	// Label takes remaining space
	ui.text(
		ctx,
		label,
		{width = ui.grow()},
		name = fmt.aprintf("%s_label", name, allocator = scratch),
	)
	checkbox_color := theme.accent_success if value^ else theme.bg_input
	ui.checkbox(
		ctx,
		value,
		ui.Shape_Data{ui.Shape_Kind.Checkmark, base.fill_color(255, 255, 255), 2.0},
		{width = 24, height = 24, bg = checkbox_color, radius = 4},
		name = fmt.aprintf("%s_checkbox", name, allocator = scratch),
	)

	ui.end_container(ctx)

}

status_indicator :: proc(
	ctx: ^ui.Context,
	label: string,
	color: base.Color,
	theme: Theme,
	name: string,
	scratch: mem.Allocator,
) {
	ui.push_id(ctx, name)
	defer ui.pop_id(ctx)

	// Equal grow factor - all indicators same width
	ui.begin_container(
		ctx,
		{
			width = ui.grow(),
			direction = .Column,
			gap = 4,
			padding = 8,
			bg = theme.bg_input,
			radius = 6,
			align = {x = .Center},
		},
		name = name,
	)
	// Status dot
	ui.container(
		ctx,
		{width = 8, height = 8, bg = color, radius = 4},
		name = fmt.aprintf("%s_dot", name, allocator = scratch),
	)
	ui.text(
		ctx,
		label,
		{text_color = theme.text_muted},
		name = fmt.aprintf("%s_label", name, allocator = scratch),
	)

	ui.end_container(ctx)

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
		frame_arena_mem     = make([]u8, 200 * mem.Kilobyte, arena_allocator),
		draw_command_buffer = make([]ui.Draw_Command, 1024, arena_allocator),
		text_cache_mem      = make([]u8, 1 * mem.Megabyte, arena_allocator),
	}

	config := app.App_Config {
		title = "Dashboard Demo - Weighted Grow Factors",
		window_size = {1200, 800},
		font_configs = {
			base.Font_Config{"data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf", 24, nil},
		},
		platform_api = backend.create_sdl_platform_api(),
		window_api = backend.create_sdl_window_api(),
		allocator = context.allocator,
		memory = app_memory,
	}

	my_app, my_app_ok := app.init(config)
	if !my_app_ok {
		log.error("Failed to initialize application")
		return
	}
	defer app.deinit(my_app)

	scratch_arena := virtual.Arena{}
	scratch_err := virtual.arena_init_buffer(
		&scratch_arena,
		make([]u8, 16 * mem.Kilobyte, arena_allocator),
	)
	assert(scratch_err == .None)

	// Initialize data with buffers and default values
	username_buf := make([]u8, 128)
	defer delete(username_buf)
	email_buf := make([]u8, 128)
	defer delete(email_buf)
	search_buf := make([]u8, 128)
	defer delete(search_buf)

	data := Data {
		notifications   = true,
		dark_mode       = true,
		auto_save       = false,
		volume          = 0.75,
		brightness      = 0.5,
		active_users    = 1234,
		total_orders    = 5678,
		revenue         = 12345,
		conversion_rate = 3.2,
		selected_nav    = 0,
		search_buf      = textpkg.make_fixed_text_buffer(search_buf),
		username_buf    = textpkg.make_fixed_text_buffer(username_buf),
		email_buf       = textpkg.make_fixed_text_buffer(email_buf),
		scratch         = virtual.arena_allocator(&scratch_arena),
	}

	app.run(my_app, &data, update_and_draw)
}
