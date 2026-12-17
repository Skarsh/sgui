package ui

import "core:container/small_array"
import "core:math"

import base "../base"
import textpkg "../text"

// Uniform padding (all sides same)
padding_all :: proc(value: f32) -> Padding {
	return Padding{value, value, value, value}
}

// Symmetric padding (horizontal, vertical)
padding_xy :: proc(horizontal, vertical: f32) -> Padding {
	return Padding{vertical, horizontal, vertical, horizontal}
}

// Individual padding
padding_trbl :: proc(top, right, bottom, left: f32) -> Padding {
	return Padding{top, right, bottom, left}
}

// Uniform margin (all sides same)
margin_all :: proc(value: f32) -> Margin {
	return Margin{value, value, value, value}
}

// Symmetric margin (horizontal, vertical)
margin_xy :: proc(horizontal, vertical: f32) -> Margin {
	return Margin{vertical, horizontal, vertical, horizontal}
}

// Individual margin
margin_trbl :: proc(top, right, bottom, left: f32) -> Margin {
	return Margin{top, right, bottom, left}
}

// Uniform border (all sides same)
border_all :: proc(value: f32) -> Border {
	return Border{value, value, value, value}
}

// Symmetric border (horizontal, vertical)
border_xy :: proc(horizontal, vertical: f32) -> Border {
	return Border{vertical, horizontal, vertical, horizontal}
}

// Individual border
border_trbl :: proc(top, right, bottom, left: f32) -> Border {
	return Border{top, right, bottom, left}
}

// Uniform border radius (all corners same)
border_radius_all :: proc(value: f32) -> base.Vec4 {
	return {value, value, value, value}
}

// Symmetric border radius (top corners, bottom corners)
border_radius_tb :: proc(top, bottom: f32) -> base.Vec4 {
	return {top, top, bottom, bottom}
}

// Individual border radius (top-left, top-right, bottom-right, bottom-left)
border_radius :: proc(tl, tr, br, bl: f32) -> base.Vec4 {
	return {tl, tr, br, bl}
}

// These helpers preserve inputs. Invalid sizing panics at element creation.
// Sizes, bounds, and Grow factors must be finite and nonnegative.
// Bounds are in pixels and require min <= max.
// Omitted max uses math.F32_MAX, an explicit zero is a real upper bound.

// Fixed size in pixels.
sizing_fixed :: proc(value: f32) -> Sizing {
	return Sizing{kind = .Fixed, value = value}
}

// Grow to fill available space within min/max bounds, with weight 1.
sizing_grow :: proc(min: f32 = 0, max: f32 = math.F32_MAX) -> Sizing {
	return Sizing{kind = .Grow, min_value = min, max_value = max, grow_factor = 1.0}
}

// Grow with a relative weight for main-axis space distribution.
// Factor must be in [0, MAX_GROW_FACTOR].
// Zero opts out of that distribution, cross-axis sizing ignores the factor.
sizing_grow_weighted :: proc(factor: f32, min: f32 = 0, max: f32 = math.F32_MAX) -> Sizing {
	return Sizing{kind = .Grow, min_value = min, max_value = max, grow_factor = factor}
}

// Fit to content within min/max bounds.
sizing_fit :: proc(min: f32 = 0, max: f32 = math.F32_MAX) -> Sizing {
	return Sizing{kind = .Fit, min_value = min, max_value = max, grow_factor = 0.0}
}

// Fraction of the parent's content-box size, with percent in [0, 1].
// Min/max constrain the resulting pixel size.
sizing_percent :: proc(percent: f32, min: f32 = 0, max: f32 = math.F32_MAX) -> Sizing {
	return Sizing {
		kind = .Percentage,
		value = percent,
		min_value = min,
		max_value = max,
		grow_factor = 0.0,
	}
}

// Uses Maybe(T) for optional simple types and tagged structs for unions (Fill).
// Zero-value fields mean "not set" and will inherit from stack or defaults.
Style :: struct {
	// Layout properties
	sizing_x:          Maybe(Sizing),
	sizing_y:          Maybe(Sizing),
	padding:           Maybe(Padding),
	margin:            Maybe(Margin),
	border:            Maybe(Border),
	border_radius:     Maybe(base.Vec4),
	child_gap:         Maybe(f32),
	layout_direction:  Maybe(Layout_Direction),
	relative_position: Maybe(base.Vec2),
	alignment_x:       Maybe(base.Alignment_X),
	alignment_y:       Maybe(base.Alignment_Y),
	text_alignment_x:  Maybe(base.Alignment_X),
	text_alignment_y:  Maybe(base.Alignment_Y),
	text_wrap_mode:    Maybe(textpkg.Text_Wrap_Mode),
	font_id:           Maybe(int),
	position_mode:     Maybe(Position_Mode),

	// Visual properties
	background_fill:   base.Fill,
	text_fill:         base.Fill,
	border_fill:       base.Fill,

	// Other
	scroll:            Maybe(Axis_Set),
	clip:              Maybe(Axis_Set),
	capability_flags:  Maybe(Capability_Flags),
}

@(private)
@(require_results)
pick_zero :: proc(primary, fallback: Maybe($T)) -> T {
	return primary.? or_else (fallback.? or_else T{})
}

@(private)
@(require_results)
pick_default :: proc(primary, fallback: Maybe($T), default_val: T) -> T {
	return primary.? or_else (fallback.? or_else default_val)
}

@(private)
@(require_results)
pick_fill :: proc(primary, fallback: base.Fill) -> base.Fill {
	return primary if primary != nil else fallback
}

@(private)
pick :: proc {
	pick_zero,
	pick_default,
	pick_fill,
}

// Resolves a user Style against a widget default Style and inherited typography stacks.
// Typography precedence: user style -> stack -> default_style -> fallback.
// All other properties:  user style -> default_style -> fallback.
resolve_style :: proc(ctx: ^Context, style: Style, default_style: Style = {}) -> Element_Config {
	config: Element_Config

	// Layout properties
	config.layout.sizing[base.Axis2.X] = pick(style.sizing_x, default_style.sizing_x, sizing_fit())
	config.layout.sizing[base.Axis2.Y] = pick(style.sizing_y, default_style.sizing_y, sizing_fit())
	config.layout.padding = pick(style.padding, default_style.padding)
	config.layout.margin = pick(style.margin, default_style.margin)
	config.layout.child_gap = pick(style.child_gap, default_style.child_gap)
	config.layout.layout_direction = pick(style.layout_direction, default_style.layout_direction)
	config.layout.relative_position = pick(
		style.relative_position,
		default_style.relative_position,
	)
	config.layout.alignment_x = pick(style.alignment_x, default_style.alignment_x)
	config.layout.alignment_y = pick(style.alignment_y, default_style.alignment_y)
	config.layout.text_alignment_x = pick(style.text_alignment_x, default_style.text_alignment_x)
	config.layout.text_alignment_y = pick(style.text_alignment_y, default_style.text_alignment_y)
	config.layout.text_wrap_mode = pick(style.text_wrap_mode, default_style.text_wrap_mode, .Wrap)
	config.layout.border_radius = pick(style.border_radius, default_style.border_radius)
	config.layout.border = pick(style.border, default_style.border)
	config.layout.position_mode = pick(style.position_mode, default_style.position_mode, .Flow)

	// Inheritable typography
	inherited_font := default_style.font_id
	if top, ok := top_font(ctx); ok {
		inherited_font = top
	}
	config.layout.font_id = pick(style.font_id, inherited_font, 0)

	inherited_text_fill := pick(top_text_fill(ctx), default_style.text_fill)
	config.text_fill = pick(style.text_fill, inherited_text_fill)

	// Visual properties
	config.background_fill = pick(style.background_fill, default_style.background_fill)
	config.border_fill = pick(style.border_fill, default_style.border_fill)

	config.scroll = pick(style.scroll, default_style.scroll)
	default_clip := Axis_Set{.X, .Y} if config.scroll != {} else Axis_Set{}
	config.clip = pick(style.clip, default_style.clip, default_clip)
	config.capability_flags = pick(style.capability_flags, default_style.capability_flags)

	return config
}

// Theme holds default Styles for each widget type.
Theme :: struct {
	// Interactive state colors
	hot_color:          base.Color,
	active_color:       base.Color,
	click_color:        base.Color,
	selection_bg_color: base.Color,

	// Widget default styles
	button:             Style,
	checkbox:           Style,
	image:              Style,
	scrollbar:          Style,
	slider:             Style,
	slider_thumb:       Style,
	spacer:             Style,
	text:               Style,
	text_input:         Style,
}

default_theme :: proc() -> Theme {
	return Theme {
		hot_color = {95, 95, 95, 255},
		active_color = {115, 115, 115, 255},
		click_color = {200, 200, 200, 255},
		selection_bg_color = {255, 255, 255, 128},
		button = Style {
			sizing_x = sizing_fit(),
			sizing_y = sizing_fit(),
			padding = padding_all(10),
			text_alignment_x = .Center,
			text_wrap_mode = .Wrap,
			background_fill = base.fill_color(60, 60, 65),
			text_fill = base.fill_color(230, 230, 230),
			border_radius = border_radius_all(4),
			capability_flags = Capability_Flags{.Clickable, .Click_Animation, .Hot_Animation},
			clip = Axis_Set{.X, .Y},
		},
		checkbox = Style {
			sizing_x = sizing_fixed(24),
			sizing_y = sizing_fixed(24),
			background_fill = base.fill_color(45, 45, 50),
			border = border_all(2),
			border_fill = base.fill_color(80, 80, 85),
			border_radius = border_radius_all(4),
			capability_flags = Capability_Flags{.Clickable, .Click_Animation, .Hot_Animation},
		},
		image = Style {
			padding = padding_all(16),
			background_fill = base.fill_color(35, 35, 40),
			border_radius = border_radius_all(8),
		},
		scrollbar = Style{background_fill = base.TRANSPARENT, position_mode = .Anchored},
		slider = Style {
			sizing_x = sizing_grow(),
			sizing_y = sizing_fixed(20),
			background_fill = base.fill_color(40, 40, 45),
			border_radius = border_radius_all(2),
			capability_flags = Capability_Flags {
				.Clickable,
				.Click_Animation,
				.Focusable,
				.Hot_Animation,
			},
		},
		slider_thumb = Style {
			sizing_x = sizing_fixed(20),
			sizing_y = sizing_fixed(20),
			background_fill = base.fill_color(255, 200, 200),
			border_fill = base.fill_color(240, 240, 240),
			border_radius = border_radius_all(10),
			capability_flags = Capability_Flags{.Clickable, .Click_Animation, .Focusable},
			position_mode = .Anchored,
		},
		spacer = Style{sizing_x = sizing_grow(), sizing_y = sizing_grow()},
		text = Style {
			text_alignment_x = .Left,
			text_alignment_y = .Top,
			text_wrap_mode = .Wrap,
			text_fill = base.fill_color(255, 255, 255),
		},
		text_input = Style {
			alignment_x = .Left,
			alignment_y = .Center,
			text_alignment_y = .Center,
			text_wrap_mode = .None,
			sizing_x = sizing_grow(),
			sizing_y = sizing_fixed(48),
			padding = padding_xy(8, 12),
			background_fill = base.fill_color(30, 30, 35),
			text_fill = base.fill_color(230, 230, 230),
			border = border_all(0),
			border_fill = base.fill_color(80, 80, 85),
			border_radius = border_radius_all(4),
			capability_flags = Capability_Flags {
				.Clickable,
				.Focusable,
				.Hot_Animation,
				.Selectable,
			},
			scroll = {.X},
		},
	}
}

push_font :: proc(ctx: ^Context, font_id: int) {
	push_ok := small_array.push_back(&ctx.font_stack, font_id)
	assert(push_ok, "font nesting is deeper than STYLE_STACK_SIZE allows")
}

pop_font :: proc(ctx: ^Context) {
	_, pop_ok := small_array.pop_back_safe(&ctx.font_stack)
	assert(pop_ok, "pop_font without a matching push_font")
}

push_text_fill :: proc(ctx: ^Context, fill: base.Fill) {
	push_ok := small_array.push_back(&ctx.text_fill_stack, fill)
	assert(push_ok, "text_fill nesting is deeper than STYLE_STACK_SIZE allows")
}

pop_text_fill :: proc(ctx: ^Context) {
	_, pop_ok := small_array.pop_back_safe(&ctx.text_fill_stack)
	assert(pop_ok, "pop_text_fill without a matching push_text_fill")
}

@(private)
@(require_results)
top_font :: proc(ctx: ^Context) -> (int, bool) {
	n := small_array.len(ctx.font_stack)
	if n == 0 {
		return 0, false
	}
	return small_array.get(ctx.font_stack, n - 1), true
}

@(private)
@(require_results)
top_text_fill :: proc(ctx: ^Context) -> base.Fill {
	n := small_array.len(ctx.text_fill_stack)
	if n == 0 {
		return nil
	}
	return small_array.get(ctx.text_fill_stack, n - 1)
}
