package ui

import "core:container/small_array"
import "core:math"

import base "../base"
import textpkg "../text"

// Sizing input on Style: either a pixel count (width = 200) or fit()/grow()/pct()/fixed().
// Keeps internal Layout_Config.sizing as flat concrete Sizing structs.
Size_Value :: union {
	f32,
	Sizing,
}

// Box edge input for padding, margin, and border:
// uniform scalar (10), horizontal/vertical (xy(12, 8)), or per-side (trbl(...) / Box{...}).
Edges :: union {
	f32,
	[2]f32,
	Box,
}

// Corner radius input: uniform scalar (8) or per-corner [tl, tr, br, bl].
Radius :: union {
	f32,
	[4]f32,
}

Align :: struct {
	x: Maybe(base.Alignment_X),
	y: Maybe(base.Alignment_Y),
}

// Symmetric edge values (horizontal, vertical).
xy :: proc(horizontal, vertical: f32) -> [2]f32 {
	return {horizontal, vertical}
}

// Individual edge values (top, right, bottom, left).
trbl :: proc(top, right, bottom, left: f32) -> Box {
	return Box{top, right, bottom, left}
}

// Symmetric corner radii (top corners, bottom corners).
corners_tb :: proc(top, bottom: f32) -> [4]f32 {
	return {top, top, bottom, bottom}
}

// Individual corner radii (top-left, top-right, bottom-right, bottom-left).
corners :: proc(tl, tr, br, bl: f32) -> [4]f32 {
	return {tl, tr, br, bl}
}

// These helpers preserve inputs. Invalid sizing panics at element creation.
// Sizes, bounds, and Grow factors must be finite and nonnegative.
// Bounds are in pixels and require min <= max.
// Omitted max uses math.F32_MAX, an explicit zero is a real upper bound.

// Fixed size in pixels.
fixed :: proc(value: f32) -> Sizing {
	return Sizing{kind = .Fixed, value = value}
}

// Fit to content within min/max bounds.
fit :: proc(min: f32 = 0, max: f32 = math.F32_MAX) -> Sizing {
	return Sizing{kind = .Fit, min_value = min, max_value = max}
}

// Grow to fill available space within min/max bounds with a relative weight (default 1.0).
// Weight must be in [0, MAX_GROW_FACTOR].
// Zero opts out of main-axis distribution, cross-axis sizing ignores weight.
grow :: proc(weight: f32 = 1.0, min: f32 = 0, max: f32 = math.F32_MAX) -> Sizing {
	return Sizing{kind = .Grow, min_value = min, max_value = max, grow_factor = weight}
}

// Fraction of the parent's content-box size, with percent in [0, 1].
// Min/max constrain the resulting pixel size.
pct :: proc(percent: f32, min: f32 = 0, max: f32 = math.F32_MAX) -> Sizing {
	return Sizing{kind = .Percentage, value = percent, min_value = min, max_value = max}
}

// Zero-value fields mean "not set" and fall back to widget theme defaults (or inherited
// typography stacks for font_id / text_color).
Style :: struct {
	// Layout
	width:        Size_Value,
	height:       Size_Value,
	padding:      Edges,
	margin:       Edges,
	gap:          Maybe(f32),
	direction:    Maybe(Layout_Direction),
	align:        Align,
	position:     Maybe(Position_Mode),
	offset:       Maybe(base.Vec2),

	// Visual
	bg:           base.Fill,
	border:       Edges,
	border_color: base.Fill,
	radius:       Radius,

	// Typography
	text_color:   base.Fill,
	text_align:   Align,
	text_wrap:    Maybe(textpkg.Text_Wrap_Mode),
	font_id:      Maybe(int),

	// Overflow & Interaction
	scroll:       Maybe(Axis_Set),
	clip:         Maybe(Axis_Set),
	capabilities: Maybe(Capability_Flags),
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

@(private)
@(require_results)
axis_sizes :: proc(axis: base.Axis2, main, cross: Size_Value) -> (width, height: Size_Value) {
	if axis == .Y {
		return cross, main
	}
	return main, cross
}

@(private)
@(require_results)
resolve_size :: proc(
	primary, fallback: Size_Value,
	default_val := Sizing{kind = .Fit, max_value = math.F32_MAX},
) -> Sizing {
	val := primary if primary != nil else fallback
	switch v in val {
	case f32:
		return fixed(v)
	case Sizing:
		return v
	}
	return default_val
}

@(private)
@(require_results)
resolve_edges :: proc(primary, fallback: Edges) -> Box {
	val := primary if primary != nil else fallback
	switch v in val {
	case f32:
		return {v, v, v, v}
	case [2]f32:
		return {v.y, v.x, v.y, v.x}
	case Box:
		return v
	}
	return {}
}

@(private)
@(require_results)
resolve_radius :: proc(primary, fallback: Radius) -> base.Vec4 {
	val := primary if primary != nil else fallback
	switch v in val {
	case f32:
		return {v, v, v, v}
	case [4]f32:
		return v
	}
	return {}
}

// Resolves a user Style against a widget default Style and inherited typography stacks.
// Typography precedence: user style -> stack -> default_style -> fallback.
// All other properties:  user style -> default_style -> fallback.
resolve_style :: proc(ctx: ^Context, style: Style, default_style: Style = {}) -> Element_Config {
	config: Element_Config

	// Layout properties
	config.layout.sizing[base.Axis2.X] = resolve_size(style.width, default_style.width)
	config.layout.sizing[base.Axis2.Y] = resolve_size(style.height, default_style.height)
	config.layout.padding = Padding(resolve_edges(style.padding, default_style.padding))
	config.layout.margin = Margin(resolve_edges(style.margin, default_style.margin))
	config.layout.child_gap = pick(style.gap, default_style.gap)
	config.layout.layout_direction = pick(style.direction, default_style.direction)
	config.layout.relative_position = pick(style.offset, default_style.offset)
	config.layout.alignment_x = pick(style.align.x, default_style.align.x)
	config.layout.alignment_y = pick(style.align.y, default_style.align.y)
	config.layout.text_alignment_x = pick(style.text_align.x, default_style.text_align.x)
	config.layout.text_alignment_y = pick(style.text_align.y, default_style.text_align.y)
	config.layout.text_wrap_mode = pick(style.text_wrap, default_style.text_wrap, .Wrap)
	config.layout.border_radius = resolve_radius(style.radius, default_style.radius)
	config.layout.border = Border(resolve_edges(style.border, default_style.border))
	config.layout.position_mode = pick(style.position, default_style.position, .Flow)

	// Inheritable typography
	inherited_font := default_style.font_id
	if top, ok := top_font(ctx); ok {
		inherited_font = top
	}
	config.layout.font_id = pick(style.font_id, inherited_font, 0)

	inherited_text_color := pick(top_text_color(ctx), default_style.text_color)
	config.text_fill = pick(style.text_color, inherited_text_color)

	// Visual properties
	config.background_fill = pick(style.bg, default_style.bg)
	config.border_fill = pick(style.border_color, default_style.border_color)

	config.scroll = pick(style.scroll, default_style.scroll)
	default_clip := Axis_Set{.X, .Y} if config.scroll != {} else Axis_Set{}
	config.clip = pick(style.clip, default_style.clip, default_clip)
	config.capability_flags = pick(style.capabilities, default_style.capabilities)

	return config
}

// Sub-part styles for a slider widget (outer hit-box, visual rail, active fill, and thumb).
Slider_Style :: struct {
	root:  Style,
	track: Style,
	fill:  Style,
	thumb: Style,
}

// Theme holds interactive colors and default Styles for each widget type.
Theme :: struct {
	// Interactive state colors
	hot_color:          base.Color,
	active_color:       base.Color,
	click_color:        base.Color,
	focus_color:        base.Color,
	selection_bg_color: base.Color,

	// Widget default styles
	button:             Style,
	checkbox:           Style,
	image:              Style,
	scrollbar:          Style,
	slider:             Slider_Style,
	spacer:             Style,
	text:               Style,
	text_input:         Style,
}

default_theme :: proc() -> Theme {
	return Theme {
		hot_color = {95, 95, 95, 255},
		active_color = {115, 115, 115, 255},
		click_color = {200, 200, 200, 255},
		focus_color = {120, 175, 255, 255},
		selection_bg_color = {255, 255, 255, 128},
		button = Style {
			width = fit(),
			height = fit(),
			padding = 10,
			text_align = {x = .Center},
			text_wrap = .Wrap,
			bg = base.fill_color(60, 60, 65),
			text_color = base.fill_color(230, 230, 230),
			radius = 4,
			capabilities = Capability_Flags{
				.Clickable,
				.Click_Animation,
				.Focusable,
				.Hot_Animation,
			},
			clip = {.X, .Y},
		},
		checkbox = Style {
			width = 24,
			height = 24,
			bg = base.fill_color(45, 45, 50),
			border = 2,
			border_color = base.fill_color(80, 80, 85),
			radius = 4,
			capabilities = Capability_Flags{
				.Clickable,
				.Click_Animation,
				.Focusable,
				.Hot_Animation,
			},
		},
		image = Style{padding = 16, bg = base.fill_color(35, 35, 40), radius = 8},
		scrollbar = Style{bg = base.TRANSPARENT, position = .Anchored},
		slider = Slider_Style {
			root = Style {
				capabilities = Capability_Flags{.Clickable, .Focusable, .Hot_Animation},
			},
			track = Style {
				bg = base.fill_color(50, 50, 58),
				radius = 4,
			},
			fill = Style {
				bg = base.fill_color(100, 145, 220),
			},
			thumb = Style {
				width = 20,
				height = 20,
				bg = base.fill_color(235, 235, 240),
				border_color = base.fill_color(240, 240, 240),
				radius = 10,
				capabilities = Capability_Flags{.Click_Animation},
			},
		},
		spacer = Style{width = grow(), height = grow()},
		text = Style {
			text_align = {.Left, .Top},
			text_wrap = .Wrap,
			text_color = base.fill_color(255, 255, 255),
		},
		text_input = Style {
			align = {.Left, .Center},
			text_align = {y = .Center},
			text_wrap = .None,
			width = grow(),
			height = 48,
			padding = xy(8, 12),
			bg = base.fill_color(30, 30, 35),
			text_color = base.fill_color(230, 230, 230),
			border = 0,
			border_color = base.fill_color(80, 80, 85),
			radius = 4,
			capabilities = Capability_Flags{.Clickable, .Focusable, .Hot_Animation, .Selectable},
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

push_text_color :: proc(ctx: ^Context, color: base.Fill) {
	push_ok := small_array.push_back(&ctx.text_color_stack, color)
	assert(push_ok, "text_color nesting is deeper than STYLE_STACK_SIZE allows")
}

pop_text_color :: proc(ctx: ^Context) {
	_, pop_ok := small_array.pop_back_safe(&ctx.text_color_stack)
	assert(pop_ok, "pop_text_color without a matching push_text_color")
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
top_text_color :: proc(ctx: ^Context) -> base.Fill {
	n := small_array.len(ctx.text_color_stack)
	if n == 0 {
		return nil
	}
	return small_array.get(ctx.text_color_stack, n - 1)
}
