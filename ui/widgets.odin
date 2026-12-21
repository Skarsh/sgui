package ui

import "base:runtime"
import "core:log"
import "core:math"

import base "../base"
import textpkg "../text"

spacer :: proc(ctx: ^Context, style: Style = {}, name: string = "") {
	key := ui_key_null()
	_ = open_element(ctx, key, style, ctx.theme.spacer, name = name)
	close_element(ctx)
}

text :: proc(
	ctx: ^Context,
	text: string,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) {
	key := ui_key(ctx, id, loc)
	ref := open_element(ctx, key, style, ctx.theme.text, name = name)
	element_equip_text(&ctx.elements, ref, text)

	elem := get_element_ptr(&ctx.elements, ref)
	if .Selectable in elem.config.capability_flags {
		// TODO(Thomas): Think about whether changing the capabilities
		// like a side-effect here is good, or if we just assert / log instead?
		// Selection needs to be able to click and take focus for hit testing
		elem.config.capability_flags |= {.Clickable, .Focusable}
		textpkg.text_read_only_set_text(&elem.text_state, text)
	}

	close_element(ctx)
}

button :: proc(
	ctx: ^Context,
	text: string,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	ref := open_element(ctx, key, style, ctx.theme.button, name = name)
	element_equip_text(&ctx.elements, ref, text)

	elem := get_element_ptr(&ctx.elements, ref)
	apply_keyboard_activation(ctx, elem)

	close_element(ctx)
	return elem.last_comm
}

slider :: proc(
	ctx: ^Context,
	value: ^f32,
	min_val, max_val: f32,
	axis: base.Axis2 = .X,
	style: Slider_Style = {},
	step: f32 = 0,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	// Vertical sliders run bottom-to-top (min at bottom, max at top).
	return slider_impl(ctx, value, min_val, max_val, axis, invert = axis == .Y, step = step, style = style, name = name, id = id, loc = loc)
}

@(private = "file")
@(require_results)
slider_value_to_ratio :: proc(val, min_val, max_val: f32) -> f32 {
	range := max_val - min_val
	return math.clamp((val - min_val) / range, 0, 1) if range != 0 else 0
}

@(private = "file")
@(require_results)
slider_snap_value :: proc(val, min_val, max_val, step: f32) -> f32 {
	res := val
	if step > 0 {
		res = min_val + math.round((res - min_val) / step) * step
	}
	return math.clamp(res, min(min_val, max_val), max(min_val, max_val))
}

@(private = "file")
@(require_results)
slider_keyboard_value :: proc(input: base.Input, cur, min_val, max_val, step: f32) -> f32 {
	base_delta := step if step > 0 else (max_val - min_val) * 0.01
	arrow_delta := base_delta * (10 if base.is_shift_down(input.keymod_down_bits) else 1)

	if base.is_key_pressed_or_repeated(input, .Right) || base.is_key_pressed_or_repeated(input, .Up) {
		return cur + arrow_delta
	}
	if base.is_key_pressed_or_repeated(input, .Left) || base.is_key_pressed_or_repeated(input, .Down) {
		return cur - arrow_delta
	}
	if base.is_key_pressed_or_repeated(input, .Page_Up) {
		return cur + base_delta * 10
	}
	if base.is_key_pressed_or_repeated(input, .Page_Down) {
		return cur - base_delta * 10
	}
	if base.is_key_pressed(input, .Home) {
		return min_val
	}
	if base.is_key_pressed(input, .End) {
		return max_val
	}
	return cur
}

// Shared implementation for slider and scrollbar.
// When invert is true, min sits at the high-coordinate end (bottom/right) instead of top/left.
@(private = "file")
slider_impl :: proc(
	ctx: ^Context,
	value: ^f32,
	min_val, max_val: f32,
	axis: base.Axis2,
	invert: bool,
	step: f32,
	style: Slider_Style,
	name: string,
	id: string,
	loc: runtime.Source_Code_Location,
) -> Comm {
	is_vert := axis == .Y
	cross_axis: base.Axis2 = .X if is_vert else .Y

	thumb_size := base.Vec2 {
		resolve_size(style.thumb.width, ctx.theme.slider.thumb.width, fixed(20)).value,
		resolve_size(style.thumb.height, ctx.theme.slider.thumb.height, fixed(20)).value,
	}

	// 1. Open root (interactive hit-box) and track (centered visual rail).
	track_defaults := ctx.theme.slider.track
	track_cross := resolve_size(
		style.track.width if is_vert else style.track.height,
		track_defaults.width if is_vert else track_defaults.height,
		fixed(8),
	)
	track_defaults.position = .Anchored
	track_defaults.align = {.Center, .Center}
	track_defaults.width, track_defaults.height = axis_sizes(axis, pct(1.0), track_cross)

	root_cross := max(track_cross.value if track_cross.kind == .Fixed else 0, thumb_size[cross_axis])
	root_defaults := ctx.theme.slider.root
	root_defaults.width, root_defaults.height = axis_sizes(axis, grow(), root_cross)

	root_ref := open_element(ctx, ui_key(ctx, id, loc), style.root, root_defaults, name = name)
	track_ref := open_element(ctx, ui_key_null(), style.track, track_defaults)

	root := get_element_ptr(&ctx.elements, root_ref)
	track := get_element_ptr(&ctx.elements, track_ref)

	// 2. Compute track travel bounds and update value from mouse or keyboard input.
	inset := content_inset(track.config.layout)
	start_space := inset.top if is_vert else inset.left
	end_space := inset.bottom if is_vert else inset.right

	thumb_len := thumb_size[axis]
	content_len := max(root.size[axis] - start_space - end_space, 0)
	travel_len := max(content_len - thumb_len, 0)

	ratio := slider_value_to_ratio(value^, min_val, max_val)
	thumb_offset := (1 - ratio if invert else ratio) * travel_len

	new_val := value^
	if (root.last_comm.held || root.last_comm.clicked) && travel_len > 0 {
		mouse_rel := f32(ctx.interaction.input.mouse_pos[axis]) - root.position[axis] - start_space
		if base.is_mouse_pressed(ctx.interaction.input^, .Left) {
			// Keep grab point inside thumb, or jump to center on track click.
			grab := mouse_rel - thumb_offset
			inside_thumb := grab >= 0 && grab <= thumb_len
			ctx.interaction.drag_grab_offset = grab if inside_thumb else thumb_len * 0.5
		}

		drag_ratio := math.clamp((mouse_rel - ctx.interaction.drag_grab_offset) / travel_len, 0, 1)
		if invert {
			drag_ratio = 1 - drag_ratio
		}
		new_val = min_val + drag_ratio * (max_val - min_val)
	} else if root.last_comm.active && ctx.interaction.focus_visible {
		new_val = slider_keyboard_value(ctx.interaction.input^, value^, min_val, max_val, step)
	}

	if new_val != value^ {
		new_val = slider_snap_value(new_val, min_val, max_val, step)
		if new_val != value^ {
			value^ = new_val
			root.last_comm.changed = true
			ratio = slider_value_to_ratio(value^, min_val, max_val)
			thumb_offset = (1 - ratio if invert else ratio) * travel_len
		}
	}

	// 3. Open fill (inside track, behind thumb) and thumb (inside root, above both).
	fill_len := min(ratio * travel_len + thumb_len * 0.5, content_len) if ratio > 0 else 0
	if fill_len > 0 && base.fill_is_visible(pick(style.fill.bg, ctx.theme.slider.fill.bg)) {
		fill_defaults := ctx.theme.slider.fill
		fill_defaults.position = .Anchored
		if is_vert {
			fill_defaults.align = {.Center, .Bottom} if invert else {.Center, .Top}
		} else {
			fill_defaults.align = {.Right, .Center} if invert else {.Left, .Center}
		}
		fill_defaults.width, fill_defaults.height = axis_sizes(axis, fill_len, pct(1.0))
		if fill_defaults.radius == nil {
			fill_defaults.radius = track.config.layout.border_radius
		}

		_ = open_element(ctx, ui_key_null(), style.fill, fill_defaults)
		close_element(ctx) // fill
	}

	close_element(ctx) // track

	thumb_defaults := ctx.theme.slider.thumb
	thumb_defaults.position = .Anchored
	thumb_defaults.align = {.Center, .Top} if is_vert else {.Left, .Center}

	thumb_ref := open_element(ctx, ui_key_null(), style.thumb, thumb_defaults)
	thumb := get_element_ptr(&ctx.elements, thumb_ref)
	thumb.last_comm.held = root.last_comm.held
	thumb.config.layout.relative_position[axis] = start_space + thumb_offset

	close_element(ctx) // thumb
	close_element(ctx) // root

	return root.last_comm
}

scrollbar :: proc(
	ctx: ^Context,
	target: UI_Element_Ref,
	axis: base.Axis2 = .Y,
	style: Style = {},
	name: string = "",
	id: string = "",
	thickness: f32 = 20,
	loc := #caller_location,
) -> Comm {
	comm := Comm{}

	if target != NIL_REF {
		target_elem := get_element_ptr(&ctx.elements, target)
		scroll := &target_elem.scroll_region

		if scroll.max_offset[axis] > 1.0 + EPSILON && scroll.content_size[axis] > EPSILON {
			viewport_len := target_elem.size[axis]
			content_len := scroll.content_size[axis]
			max_offset := scroll.max_offset[axis]

			offset := &scroll.offset[axis]
			offset^ = clamp(offset^, 0, max_offset)

			view_ratio := viewport_len / content_len
			thumb_length := max(20.0, viewport_len * view_ratio)

			thumb_size := base.Vec2{thickness, thickness}
			thumb_size[axis] = thumb_length

			thumb_radius := min(thumb_size.x, thumb_size.y) * 0.5

			root_style := style
			root_style.bg = nil
			root_style.padding = nil
			root_style.border = nil
			root_style.border_color = nil
			// Skip Tab focus and arrow keys on scrollbars.
			root_style.capabilities = Capability_Flags{.Clickable, .Hot_Animation}
			if root_style.position == nil {
				root_style.position = ctx.theme.scrollbar.position
			}

			if mode, ok := root_style.position.?; ok && mode == .Anchored {
				if axis == .Y {
					if root_style.height == nil {
						root_style.height = pct(1.0)
					}
					if root_style.align.x == nil {
						root_style.align.x = .Right
					}
				} else {
					if root_style.width == nil {
						root_style.width = pct(1.0)
					}
					if root_style.align.y == nil {
						root_style.align.y = .Bottom
					}
				}
			}

			track_style := Style {
				padding      = style.padding,
				bg           = pick(style.bg, ctx.theme.scrollbar.bg),
				border       = style.border,
				border_color = style.border_color,
				radius       = style.radius,
			}
			track_style.width, track_style.height = axis_sizes(axis, pct(1.0), thickness)

			thumb_style := Style {
				width        = thumb_size.x,
				height       = thumb_size.y,
				bg           = base.fill_color(80, 80, 80),
				border_color = base.TRANSPARENT,
				radius       = thumb_radius,
			}

			comm = slider_impl(
				ctx,
				offset,
				0,
				max_offset,
				axis,
				invert = false,
				step = 0,
				style = Slider_Style {
					root  = root_style,
					track = track_style,
					fill  = {bg = base.TRANSPARENT},
					thumb = thumb_style,
				},
				name = name,
				id = id,
				loc = loc,
			)

			// Sync the target_offset if the user is interacting with the scrollbar.
			// This prevents the layout animation from pulling the view back to the old position.
			if comm.held || comm.clicked {
				scroll.target_offset[axis] = offset^
			}
		}
	}

	return comm
}

text_input :: proc(
	ctx: ^Context,
	buffer: ^textpkg.Text_Buffer,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	ref := open_element(ctx, key, style, ctx.theme.text_input, name = name)
	elem := get_element_ptr(&ctx.elements, ref)

	state := &elem.text_state
	textpkg.text_edit_set_buffer(state, buffer)

	// NOTE(Thomas): We don't need to free this because it's allocated using the frame allocator
	// which will free at the beginning of the next frame.
	text_view, text_alloc_err := textpkg.text_buffer_text(buffer^, ctx.frame_allocator)
	if text_alloc_err != .None {
		log.error("Error when trying to get text buffer text: ", text_alloc_err)
	}
	assert(text_alloc_err == .None)

	// TODO(Thomas): Styling should be flexible
	element_equip_text(&ctx.elements, ref, text_view)

	elem.last_comm.text = text_view
	close_element(ctx)

	return elem.last_comm
}

// TODO(Thomas): Should the .Shape capability always be added
// but whether it's visible is set through alpha value?
// Phase in/out animation?
checkbox :: proc(
	ctx: ^Context,
	checked: ^bool,
	shape_data: Shape_Data,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	ref := open_element(ctx, key, style, ctx.theme.checkbox, name = name)
	elem := get_element_ptr(&ctx.elements, ref)

	apply_keyboard_activation(ctx, elem)
	if elem.last_comm.clicked {
		checked^ = !checked^
		elem.last_comm.changed = true
	}

	if checked^ {
		element_equip_shape(&ctx.elements, ref, shape_data)
	}

	close_element(ctx)
	return elem.last_comm
}

image :: proc(
	ctx: ^Context,
	texture_id: Texture_Id,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	ref := open_element(ctx, key, style, ctx.theme.image, name = name)
	element_equip_image(&ctx.elements, ref, texture_id)
	close_element(ctx)

	return get_last_comm(ctx.elements, ref)
}
