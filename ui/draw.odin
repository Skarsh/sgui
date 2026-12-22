package ui

import "core:container/small_array"

import "../base"
import textpkg "../text"

Shape_Kind :: enum u8 {
	Checkmark = 1,
}

Draw_State :: struct {
	current_clip_rect: base.Rect,
	command_buffer:    []Draw_Command,
	command_count:     int,
}

init_draw_state :: proc(draw_state: ^Draw_State, command_buffer: []Draw_Command) {
	draw_state.command_buffer = command_buffer
	draw_state.command_count = 0
}

reset_draw_state :: proc(draw_state: ^Draw_State, window_size: base.Vector2i32) {
	draw_state.command_count = 0
	draw_state.current_clip_rect = base.Rect{0, 0, window_size.x, window_size.y}
}

draw_commands :: proc(ctx: ^Context) -> []Draw_Command {
	draw_state := &ctx.draw_state
	return draw_state.command_buffer[:draw_state.command_count]
}

push_draw_command :: proc(draw_state: ^Draw_State, command: Command, z_index: i32) {
	assert(draw_state.command_count < len(draw_state.command_buffer))

	draw_cmd := Draw_Command {
		z_index   = z_index,
		cmd_idx   = draw_state.command_count,
		clip_rect = draw_state.current_clip_rect,
		command   = command,
	}

	draw_state.command_buffer[draw_state.command_count] = draw_cmd
	draw_state.command_count += 1
}

Draw_Command :: struct {
	command:   Command,
	clip_rect: base.Rect,
	cmd_idx:   int,
	z_index:   i32,
}

Command :: union {
	Command_Rect,
	Command_Text,
	Command_Image,
	Command_Shape,
}

Command_Rect :: struct {
	rect:          base.Rect,
	fill:          base.Fill,
	border_fill:   base.Fill,
	border:        Border,
	// Mapping: x=top-left, y=top-right, z=bottom-right, w=bottom-left
	border_radius: base.Vec4,
}

Command_Text :: struct {
	x, y:    f32,
	glyphs:  []textpkg.Glyph,
	fill:    base.Fill,
	font_id: int,
}

Texture_Id :: distinct u64

Command_Image :: struct {
	x, y, w, h: f32,
	texture_id: Texture_Id,
}

Command_Shape :: struct {
	rect: base.Rect,
	data: Shape_Data,
}

draw_element :: proc(ctx: ^Context, ref: UI_Element_Ref) {
	draw_state := &ctx.draw_state
	elem := get_element_ptr(&ctx.elements, ref)

	draw_state.current_clip_rect = elem.clip_rect

	cap_flags := elem.config.capability_flags
	content_flags := elem.config.content_flags
	final_bg_fill := elem.config.background_fill
	last_comm := elem.last_comm

	// TODO(Thomas): Click could have an embossed / debossed animation effect instead.
	// There's lots left to figure out for hot and active too, it could be highlighted with
	// a border instead or many other things. This is a temporary solution.
	switch fill in final_bg_fill {
	case base.Color:
		color := fill
		if .Hot_Animation in cap_flags {
			color = base.lerp_color(color, ctx.theme.hot_color, elem.hot)
		}
		if .Active_Animation in cap_flags {
			color = base.lerp_color(color, ctx.theme.active_color, elem.active)
		}
		if .Click_Animation in cap_flags && last_comm.held {
			color = ctx.theme.click_color
		}
		final_bg_fill = color
	case base.Gradient:
		gradient := fill
		if .Hot_Animation in cap_flags {
			hot_color := ctx.theme.hot_color
			gradient.color_start = base.lerp_color(gradient.color_start, hot_color, elem.hot)
			gradient.color_end = base.lerp_color(gradient.color_end, hot_color, elem.hot)
		}
		if .Active_Animation in cap_flags {
			active_color := ctx.theme.active_color
			gradient.color_start = base.lerp_color(gradient.color_start, active_color, elem.active)
			gradient.color_end = base.lerp_color(gradient.color_end, active_color, elem.active)
		}
		if .Click_Animation in cap_flags && last_comm.held {
			final_bg_fill = ctx.theme.click_color
		} else {
			final_bg_fill = gradient
		}
	}

	rect := element_rect(&ctx.elements, ref)

	if base.fill_is_visible(final_bg_fill) {
		draw_rect(draw_state, rect, final_bg_fill, elem.config.layout.border_radius, z_index = 0)
	}

	if .Image in content_flags {
		if texture_id, has_texture := elem.config.content.texture_id.?; has_texture {
			draw_image(
				draw_state,
				elem.position.x,
				elem.position.y,
				elem.size.x,
				elem.size.y,
				texture_id,
				z_index = 0,
			)
		}
	}

	if .Text in content_flags {
		text_layout := elem.text_layout_cache_entry.layout
		start_pos := text_origin(&ctx.elements, ref, text_layout)
		selection := elem.text_state.selection

		is_focused := elem.key != ui_key_null() && ctx.interaction.focused_id == elem.key
		show_text_interaction :=
			is_focused && .Selectable in cap_flags && elem.text_state.variant != nil

		for row in text_layout.rows {
			if show_text_interaction {
				sel_rect := textpkg.text_layout_row_selection_rect(text_layout, row, selection)
				// Prevent making zero-sized draw commands for unselected rows or a collapsed caret
				if sel_rect.w > 0 && sel_rect.h > 0 {
					draw_rect(
						draw_state,
						base.Rect {
							x = i32(start_pos.x + sel_rect.x),
							y = i32(start_pos.y + sel_rect.y),
							w = i32(sel_rect.w),
							h = i32(sel_rect.h),
						},
						ctx.theme.selection_bg_color,
						z_index = 0,
					)
				}
			}

			draw_text(
				draw_state,
				start_pos.x + row.pos.x,
				start_pos.y + row.pos.y,
				base.slice_from_range(text_layout.glyphs, row.glyph_range),
				elem.config.text_fill,
				elem.config.layout.font_id,
				z_index = 0,
			)
		}

		if show_text_interaction {
			// TODO(Thomas): This should be configurable
			CARET_WIDTH :: 2.0
			//  TODO(Thomas): Bad way of doing this I think
			caret_pos, caret_height := textpkg.text_layout_caret_pos(text_layout, selection.active)

			// TODO(Thomas): HACK - This is a special case for when there
			// is no rows, then the start_pos.y doesn't subtract the size
			// of the text_layout / 2 as far as I can see.
			// This works, but maybe there is a cleaner solution, something
			// like paragraphs always producing one row, even if it's empty??
			if len(text_layout.rows) == 0 {
				caret_height = textpkg.font_line_height(
					&ctx.text_system,
					elem.config.layout.font_id,
				)
				caret_pos.y -= caret_height / 2
			}

			draw_rect(
				draw_state,
				base.Rect {
					x = i32(start_pos.x + caret_pos.x),
					y = i32(start_pos.y + caret_pos.y),
					w = i32(CARET_WIDTH),
					h = i32(caret_height),
				},
				elem.config.text_fill,
				z_index = 0,
			)
		}
	}

	if .Shape in content_flags {
		draw_shape(draw_state, rect, elem.config.content.shape_data, z_index = 0)
	}
}

draw_all_elements :: proc(ctx: ^Context, root_ref: UI_Element_Ref) {
	Draw_Frame :: struct {
		ref:        UI_Element_Ref,
		child_iter: Child_Iterator,
		entered:    bool,
	}

	// Each element takes at most 3 steps: pushed by parent, entered, and exited.
	max_steps := 3 * len(ctx.elements.elements)

	stack: small_array.Small_Array(ELEMENT_STACK_SIZE, Draw_Frame)
	push_ok := small_array.push_back(&stack, Draw_Frame{ref = root_ref})
	assert(push_ok)

	steps := 0
	for small_array.len(stack) > 0 && steps < max_steps {
		top := small_array.get_ptr(&stack, small_array.len(stack) - 1)

		if !top.entered {
			// Enter: draw content before any children
			top.entered = true
			top.child_iter = make_child_element_iterator(&ctx.elements, top.ref)
			draw_element(ctx, top.ref)
		} else if child_ref, has_child := next_child_element(&top.child_iter); has_child {
			// Descend: push next child, we'll return to `top` once that subtree exits.
			child_push_ok := small_array.push_back(&stack, Draw_Frame{ref = child_ref})
			assert(child_push_ok, "tree depth exceeded ELEMENT_STACK_SIZE in draw_all_elements")
		} else {
			// Exit: all children are drawn, so pop and draw border on top of them
			frame, pop_ok := small_array.pop_back_safe(&stack)
			assert(pop_ok)

			// Draw the border after children so it sits over them, while staying at
			// z_index = 0 so later siblings (like popups) still cover it.
			elem := get_element_ptr(&ctx.elements, frame.ref)
			border := elem.config.layout.border
			border_sum := border.left + border.right + border.top + border.bottom
			if border_sum > EPSILON && base.fill_is_visible(elem.config.border_fill) {
				ctx.draw_state.current_clip_rect = elem.clip_rect
				draw_rect(
					&ctx.draw_state,
					element_rect(&ctx.elements, frame.ref),
					base.TRANSPARENT,
					elem.config.layout.border_radius,
					border,
					elem.config.border_fill,
					z_index = 0,
				)
			}

			if ctx.interaction.focus_visible &&
			   elem.last_comm.active &&
			   base.fill_is_visible(ctx.theme.focus_color) {
				ctx.draw_state.current_clip_rect = elem.clip_rect
				focus_radius := elem.config.layout.border_radius
				if focus_radius == {} {
					focus_radius = {4, 4, 4, 4}
				}
				draw_rect(
					&ctx.draw_state,
					element_rect(&ctx.elements, frame.ref),
					base.TRANSPARENT,
					focus_radius,
					Border{2, 2, 2, 2},
					ctx.theme.focus_color,
					z_index = 0,
				)
			}
		}
		steps += 1
	}
	assert(steps < max_steps, "iteration bound exceeded in draw_all_elements")
}

draw_rect :: proc(
	draw_state: ^Draw_State,
	rect: base.Rect,
	fill: base.Fill,
	border_radius: base.Vec4 = {},
	border: Border = {},
	border_fill: base.Fill = base.TRANSPARENT,
	z_index: i32 = 0,
) {
	cmd := Command_Rect{rect, fill, border_fill, border, border_radius}
	push_draw_command(draw_state, cmd, z_index)
}

draw_text :: proc(
	draw_state: ^Draw_State,
	x, y: f32,
	glyphs: []textpkg.Glyph,
	color: base.Fill,
	font_id: int,
	z_index: i32 = 0,
) {
	cmd := Command_Text{x, y, glyphs, color, font_id}
	push_draw_command(draw_state, cmd, z_index)
}

draw_image :: proc(
	draw_state: ^Draw_State,
	x, y, w, h: f32,
	texture_id: Texture_Id,
	z_index: i32 = 0,
) {
	cmd := Command_Image{x, y, w, h, texture_id}
	push_draw_command(draw_state, cmd, z_index)
}

draw_shape :: proc(draw_state: ^Draw_State, rect: base.Rect, data: Shape_Data, z_index: i32 = 0) {
	cmd := Command_Shape{rect, data}
	push_draw_command(draw_state, cmd, z_index)
}
