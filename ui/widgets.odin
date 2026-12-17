package ui

import "core:fmt"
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
	element_equip_text(ctx.elements, ref, text)

	elem := get_element_ptr(ctx.elements, ref)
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
	element_equip_text(ctx.elements, ref, text)
	close_element(ctx)

	return get_last_comm(ctx.elements^, ref)
}

slider :: proc(
	ctx: ^Context,
	value: ^f32,
	min_val, max_val: f32,
	axis: base.Axis2 = .X,
	style: Style = {},
	thumb_style: Style = {},
	track_name: string = "",
	thumb_name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	is_vert := axis == .Y

	thumb_defaults := ctx.theme.slider_thumb
	if thumb_defaults.alignment_x == nil {
		thumb_defaults.alignment_x = is_vert ? .Center : .Left
	}
	if thumb_defaults.alignment_y == nil {
		thumb_defaults.alignment_y = is_vert ? .Top : .Center
	}

	thumb_sizing_x := pick(thumb_style.sizing_x, thumb_defaults.sizing_x, sizing_fixed(20))
	thumb_sizing_y := pick(thumb_style.sizing_y, thumb_defaults.sizing_y, sizing_fixed(20))
	thumb_size := base.Vec2{thumb_sizing_x.value, thumb_sizing_y.value}

	// Setup Track style
	track_defaults := ctx.theme.slider
	track_defaults.sizing_x = is_vert ? sizing_fixed(thumb_size.x) : sizing_grow()
	track_defaults.sizing_y = is_vert ? sizing_grow() : sizing_fixed(thumb_size.y)

	track_key := ui_key(ctx, id, loc)
	track_ref := open_element(ctx, track_key, style, track_defaults, name = track_name)

	// Make thumb
	thumb_key := ui_key_current_loc(track_key.hash)
	thumb_ref := open_element(ctx, thumb_key, thumb_style, thumb_defaults, name = thumb_name)


	track := get_element_ptr(ctx.elements, track_ref)
	thumb := get_element_ptr(ctx.elements, thumb_ref)

	slider_comm := track.last_comm
	slider_comm.held |= thumb.last_comm.held
	slider_comm.clicked |= thumb.last_comm.clicked
	slider_comm.active |= thumb.last_comm.active
	slider_comm.hovering |= thumb.last_comm.hovering
	slider_comm.hot |= thumb.last_comm.hot

	inset := content_inset(track.config.layout)

	start_space := is_vert ? inset.top : inset.left
	end_space := is_vert ? inset.bottom : inset.right

	travel_len := track.size[axis] - start_space - end_space - thumb_size[axis]

	range := max_val - min_val
	if (slider_comm.held || slider_comm.clicked) && travel_len > 0 {
		mouse_val := f32(ctx.interaction.input.mouse_pos[axis])
		mouse_rel := mouse_val - track.position[axis] - start_space

		// Calculate ratio (centering thumb on mouse)
		ratio := (mouse_rel - thumb_size[axis] * 0.5) / travel_len
		value^ = min_val + (math.clamp(ratio, 0, 1) * range)
	}

	// Visual Positioning
	ratio := range != 0 ? math.clamp((value^ - min_val) / range, 0, 1) : 0.0
	offset := ratio * travel_len

	thumb.config.layout.relative_position = is_vert ? {0, offset} : {offset, 0}

	close_element(ctx) // thumb
	close_element(ctx) // track

	return slider_comm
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
		target_elem := get_element_ptr(ctx.elements, target)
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

			track_style := style
			if track_style.background_fill == nil {
				track_style.background_fill = ctx.theme.scrollbar.background_fill
			}
			if track_style.position_mode == nil {
				track_style.position_mode = ctx.theme.scrollbar.position_mode
			}

			if mode, ok := track_style.position_mode.?; ok && mode == .Anchored {
				if axis == .Y {
					if track_style.sizing_y == nil {
						track_style.sizing_y = sizing_percent(1.0)
					}
					if track_style.alignment_x == nil {
						track_style.alignment_x = .Right
					}
				} else {
					if track_style.sizing_x == nil {
						track_style.sizing_x = sizing_percent(1.0)
					}
					if track_style.alignment_y == nil {
						track_style.alignment_y = .Bottom
					}
				}
			}

			thumb_style := Style {
				sizing_x        = sizing_fixed(thumb_size.x),
				sizing_y        = sizing_fixed(thumb_size.y),
				background_fill = base.fill_color(80, 80, 80),
				border_fill     = base.TRANSPARENT,
				border_radius   = border_radius_all(thumb_radius),
			}

			thumb_name_buf: [128]u8
			thumb_name := fmt.bprintf(thumb_name_buf[:], "%s_thumb", name)

			comm = slider(
				ctx,
				offset,
				0,
				max_offset,
				axis,
				track_style,
				thumb_style,
				track_name = name,
				thumb_name = thumb_name,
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
	elem := get_element_ptr(ctx.elements, ref)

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
	element_equip_text(ctx.elements, ref, text_view)

	cursor_pos := state.selection.active
	text_before_cursor := text_view[:cursor_pos]

	intrinsic_size := textpkg.measure_text_intrinsic(
		text_before_cursor,
		&ctx.text_system,
		elem.config.layout.font_id,
	)
	caret_x_offset := intrinsic_size.x

	start := elem.scroll_region.offset.x
	end := start + content_box(ctx.elements, ref).size.x

	if caret_x_offset > end {
		diff := caret_x_offset - end
		elem.scroll_region.offset.x += diff
		elem.scroll_region.target_offset.x += diff
	} else if caret_x_offset < start {
		diff := start - caret_x_offset
		elem.scroll_region.offset.x -= diff
		elem.scroll_region.target_offset.x -= diff
	}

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
	elem := get_element_ptr(ctx.elements, ref)

	if elem.last_comm.clicked {
		checked^ = !checked^
	}

	if checked^ {
		element_equip_shape(ctx.elements, ref, shape_data)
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
	element_equip_image(ctx.elements, ref, texture_id)
	close_element(ctx)

	return get_last_comm(ctx.elements^, ref)
}
