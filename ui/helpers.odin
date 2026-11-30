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
	clip:              Maybe(Clip_Config),
	capability_flags:  Maybe(Capability_Flags),
}

// Converts a Style struct to Element_Config by walking the style stack.
// Resolution order: default -> style_stack (bottom to top) -> user style
resolve_style :: proc(ctx: ^Context, style: Style, default_style: Style = {}) -> Element_Config {
	// Start with default, merge stack styles, then user style
	resolved := default_style
	for stack_style in small_array.slice(&ctx.style_stack) {
		resolved = merge_styles(resolved, stack_style)
	}
	resolved = merge_styles(resolved, style)

	// Capability flags are additive for default style and style stacks
	// but are overridden by the user specified one.
	capability_flags := resolve_capability_flags(ctx, style, default_style)

	// Convert merged Style to Element_Config
	return style_to_config(resolved, capability_flags)
}

// Converts a fully-resolved Style to Element_Config
@(private)
style_to_config :: proc(s: Style, capability_flags: Capability_Flags) -> Element_Config {
	config: Element_Config

	// Layout properties
	config.layout.sizing[base.Axis2.X] = s.sizing_x.? or_else sizing_fit()
	config.layout.sizing[base.Axis2.Y] = s.sizing_y.? or_else sizing_fit()
	config.layout.padding = s.padding.? or_else Padding{}
	config.layout.margin = s.margin.? or_else Margin{}
	config.layout.child_gap = s.child_gap.? or_else 0
	config.layout.layout_direction = s.layout_direction.? or_else Layout_Direction{}
	config.layout.relative_position = s.relative_position.? or_else base.Vec2{}
	config.layout.alignment_x = s.alignment_x.? or_else base.Alignment_X{}
	config.layout.alignment_y = s.alignment_y.? or_else base.Alignment_Y{}
	config.layout.text_alignment_x = s.text_alignment_x.? or_else base.Alignment_X{}
	config.layout.text_alignment_y = s.text_alignment_y.? or_else base.Alignment_Y{}
	config.layout.text_wrap_mode = s.text_wrap_mode.? or_else .Wrap
	config.layout.font_id = s.font_id.? or_else 0
	config.layout.border_radius = s.border_radius.? or_else base.Vec4{}
	config.layout.border = s.border.? or_else Border{}
	config.layout.position_mode = s.position_mode.? or_else .Flow


	// Visual properties (Fill), use value if set, otherwise empty
	if s.background_fill != nil {
		config.background_fill = s.background_fill
	}

	if s.text_fill != nil {
		config.text_fill = s.text_fill
	}

	if s.border_fill != nil {
		config.border_fill = s.border_fill
	}

	config.clip = s.clip.? or_else Clip_Config{}

	config.capability_flags = capability_flags

	return config
}

@(private)
resolve_capability_flags :: proc(ctx: ^Context, style, default_style: Style) -> Capability_Flags {
	result: Capability_Flags

	// Add default flags
	if flags, ok := default_style.capability_flags.?; ok {
		result |= flags
	}

	// Add flags from style_stack
	for stack_style in small_array.slice(&ctx.style_stack) {
		if flags, ok := stack_style.capability_flags.?; ok {
			result |= flags
		}
	}

	// Set user flags, these override the default and style stack flags.
	if flags, ok := style.capability_flags.?; ok {
		result = flags
	}

	return result
}

// Theme holds default Styles for each widget type.
Theme :: struct {
	button:       Style,
	checkbox:     Style,
	image:        Style,
	label:        Style,
	panel:        Style,
	scrollbar:    Style,
	slider:       Style,
	slider_thumb: Style,
	spacer:       Style,
	text:         Style,
	text_input:   Style,
}

default_theme :: proc() -> Theme {
	return Theme {
		button = Style {
			sizing_x = sizing_fit(),
			sizing_y = sizing_fit(),
			padding = padding_all(10),
			text_alignment_x = .Center,
			text_wrap_mode = .Wrap,
			background_fill = base.fill_color(60, 60, 65),
			text_fill = base.fill_color(230, 230, 230),
			border_radius = border_radius_all(4),
			capability_flags = Capability_Flags {
				.Background,
				.Clickable,
				.Click_Animation,
				.Hot_Animation,
			},
			clip = Clip_Config{clip_axes = {true, true}},
		},
		checkbox = Style {
			sizing_x = sizing_fixed(24),
			sizing_y = sizing_fixed(24),
			background_fill = base.fill_color(45, 45, 50),
			border = border_all(2),
			border_fill = base.fill_color(80, 80, 85),
			border_radius = border_radius_all(4),
			capability_flags = Capability_Flags {
				.Background,
				.Clickable,
				.Click_Animation,
				.Hot_Animation,
			},
		},
		image = Style {
			padding = padding_all(16),
			background_fill = base.fill_color(35, 35, 40),
			border_radius = border_radius_all(8),
			capability_flags = Capability_Flags{.Background},
		},
		label = Style{text_fill = base.fill_color(230, 230, 230)},
		panel = Style {
			padding = padding_all(16),
			background_fill = base.fill_color(35, 35, 40),
			border_radius = border_radius_all(8),
			capability_flags = Capability_Flags{.Background},
		},
		scrollbar = Style{background_fill = base.TRANSPARENT, position_mode = .Anchored},
		slider = Style {
			sizing_x = sizing_grow(),
			sizing_y = sizing_fixed(20),
			background_fill = base.fill_color(40, 40, 45),
			border_radius = border_radius_all(2),
			capability_flags = Capability_Flags {
				.Background,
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
			capability_flags = Capability_Flags {
				.Background,
				.Clickable,
				.Click_Animation,
				.Focusable,
			},
			position_mode = .Anchored,
		},
		spacer = Style{sizing_x = sizing_grow(), sizing_y = sizing_grow()},
		text = Style {
			text_alignment_x = .Left,
			text_alignment_y = .Top,
			text_wrap_mode = .Wrap,
			text_fill = base.fill_color(255, 255, 255),
			capability_flags = Capability_Flags{.Text},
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
				.Background,
				.Clickable,
				.Focusable,
				.Hot_Animation,
				.Scrollable_X,
				.Selectable,
			},
			clip = Clip_Config{clip_axes = {true, true}},
		},
	}
}


// Merges two styles, style b overrides style a for any "set" fields
merge_styles :: proc(a, b: Style) -> Style {
	result := a

	if b.sizing_x != nil do result.sizing_x = b.sizing_x
	if b.sizing_y != nil do result.sizing_y = b.sizing_y
	if b.padding != nil do result.padding = b.padding
	if b.margin != nil do result.margin = b.margin
	if b.border != nil do result.border = b.border
	if b.border_radius != nil do result.border_radius = b.border_radius
	if b.child_gap != nil do result.child_gap = b.child_gap
	if b.layout_direction != nil do result.layout_direction = b.layout_direction
	if b.relative_position != nil do result.relative_position = b.relative_position
	if b.alignment_x != nil do result.alignment_x = b.alignment_x
	if b.alignment_y != nil do result.alignment_y = b.alignment_y
	if b.text_alignment_x != nil do result.text_alignment_x = b.text_alignment_x
	if b.text_alignment_y != nil do result.text_alignment_y = b.text_alignment_y
	if b.text_wrap_mode != nil do result.text_wrap_mode = b.text_wrap_mode
	if b.font_id != nil do result.font_id = b.font_id
	if b.position_mode != nil do result.position_mode = b.position_mode

	if b.background_fill != nil do result.background_fill = b.background_fill
	if b.text_fill != nil do result.text_fill = b.text_fill
	if b.border_fill != nil do result.border_fill = b.border_fill

	if b.clip != nil do result.clip = b.clip

	if b.capability_flags != nil do result.capability_flags = b.capability_flags

	return result
}

// Push a Style onto the style stack.
// Use with defer pop_style(ctx) to ensure proper cleanup.
push_style :: proc(ctx: ^Context, style: Style) {
	push_ok := small_array.push_back(&ctx.style_stack, style)
	assert(push_ok, "style nesting is deeper than STYLE_STACK_SIZE allows")
}

// Pop a Style from the style stack.
pop_style :: proc(ctx: ^Context) {
	_, pop_ok := small_array.pop_back_safe(&ctx.style_stack)
	assert(pop_ok, "pop_style without a matching push_style")
}
