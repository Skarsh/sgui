package ui

import "core:container/small_array"
import "core:fmt"
import "core:hash"
import "core:log"
import "core:math"
import "core:mem"
import "core:strings"

import base "../base"
import textpkg "../text"

EPSILON :: 0.001
MAX_GROW_FACTOR :: 1000

Layout_Direction :: enum {
	Left_To_Right,
	Top_To_Bottom,
}

Position_Mode :: enum {
	Flow,
	Anchored,
}

Size_Kind :: enum {
	Fit,
	Fixed,
	Grow,
	Percentage,
}

Box :: struct {
	top:    f32,
	right:  f32,
	bottom: f32,
	left:   f32,
}

Padding :: distinct Box

Border :: distinct Box

Margin :: distinct Box

Text_Data :: struct {
	text: string,
}

Shape_Data :: struct {
	kind:      Shape_Kind,
	fill:      base.Fill,
	thickness: f32,
}

Element_Content :: struct {
	text_data:  Text_Data,
	texture_id: Maybe(Texture_Id),
	shape_data: Shape_Data,
}

Layout_Config :: struct {
	sizing:            [2]Sizing,
	padding:           Padding,
	margin:            Margin,
	child_gap:         f32,
	layout_direction:  Layout_Direction,
	relative_position: base.Vec2,
	alignment_x:       base.Alignment_X,
	alignment_y:       base.Alignment_Y,
	text_alignment_x:  base.Alignment_X,
	text_alignment_y:  base.Alignment_Y,
	text_wrap_mode:    textpkg.Text_Wrap_Mode,
	font_id:           int,
	// Mapping: x=top-left, y=top-right, z=bottom-right, w=bottom-left
	border_radius:     base.Vec4,
	border:            Border,
	position_mode:     Position_Mode,
}

Clip_Config :: struct {
	clip_axes: [2]bool,
}

Scroll_Region :: struct {
	offset:        base.Vec2,
	target_offset: base.Vec2,
	max_offset:    base.Vec2,
	content_size:  base.Vec2,
}

Sizing :: struct {
	kind:        Size_Kind,
	min_value:   f32,
	max_value:   f32,
	value:       f32,
	grow_factor: f32,
}

@(require_results)
is_valid_sizing :: proc(sizing: Sizing) -> bool {
	valid := false
	switch sizing.kind {
	case .Fixed:
		valid = sizing.value >= 0 && sizing.value <= math.F32_MAX
	case .Fit, .Grow, .Percentage:
		valid =
			sizing.min_value >= 0 &&
			sizing.min_value <= sizing.max_value &&
			sizing.max_value <= math.F32_MAX
	}

	if sizing.kind == .Percentage {
		valid = valid && sizing.value >= 0 && sizing.value <= 1
	} else if sizing.kind == .Grow {
		valid = valid && sizing.grow_factor >= 0 && sizing.grow_factor <= MAX_GROW_FACTOR
	}

	return valid
}

Element_Config :: struct {
	layout:           Layout_Config,
	background_fill:  base.Fill,
	text_fill:        base.Fill,
	border_fill:      base.Fill,
	clip:             Clip_Config,
	capability_flags: Capability_Flags,
	content:          Element_Content,
}

element_equip_text :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	text: string,
	text_fill: base.Fill = {},
) {
	config := get_config(elements^, ref)
	config.capability_flags |= {.Text}

	if config.text_fill == nil {
		if text_fill == nil {
			config.text_fill = base.fill_color(255, 255, 255)
		} else {
			config.text_fill = text_fill
		}
	}

	config.content.text_data = Text_Data {
		text = text,
	}
	set_config(elements, ref, config)
}

element_equip_shape :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	shape_data: Shape_Data,
) {
	config := get_config(elements^, ref)
	config.capability_flags |= {.Shape}
	config.content.shape_data = shape_data
	set_config(elements, ref, config)
}

element_equip_image :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	texture_id: Texture_Id,
) {
	config := get_config(elements^, ref)
	config.capability_flags |= {.Image}
	config.content.texture_id = texture_id
	set_config(elements, ref, config)
}

@(require_results)
calc_child_gap :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) -> f32 {
	flow_children: int
	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Flow {
			flow_children += 1
		}
	}

	child_gap := get_config(elements^, ref).layout.child_gap
	result := max(f32(flow_children - 1), 0) * child_gap
	assert(result >= 0, "child_gap must be >= 0")
	return result
}

@(require_results)
clamp_to_sizing :: proc(size: f32, sizing: Sizing) -> f32 {
	return clamp(size, sizing.min_value, sizing.max_value)
}

// TODO(Thomas): This can be simplified further by combining into a Vec2, but not sure if that
// helps much since the layout algorithm needs to update per axis anyway.
@(require_results)
calculate_element_size_for_axis :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	axis: base.Axis2,
) -> f32 {
	config := get_config(elements^, ref)
	inset_sum := get_box_sum_for_axis(content_inset(config.layout), axis)

	content_size := measure_flow_content_size(elements, ref)[axis]
	total_size := content_size + inset_sum

	// text_content_size already includes padding and border
	if .Text in config.capability_flags {
		text_content_size := get_text_content_size(elements^, ref)
		total_size = max(total_size, text_content_size[axis])
	}

	total_size = clamp_to_sizing(total_size, config.layout.sizing[axis])

	assert(total_size >= 0)
	return total_size
}

close_element :: proc(ctx: ^Context) {
	ref, ok := pop(&ctx.element_ref_stack)
	assert(ok)
	if ok {
		ctx.current_parent_ref = get_parent(ctx.elements^, ref)
	}
}

// TODO(Thomas): No dynamic allocation is allowed, find a way to deal with name cloning here.
@(require_results)
open_element :: proc(
	ctx: ^Context,
	key: UI_Key,
	style: Style = {},
	default_style: Style = {},
	name: string = "",
) -> UI_Element_Ref {
	final_config := resolve_style(ctx, style, default_style)

	for axis in base.Axis2 {
		sizing := final_config.layout.sizing[axis]
		fmt.assertf(
			is_valid_sizing(sizing),
			"invalid %v sizing for element %q: %v",
			axis,
			name,
			sizing,
		)
	}

	element_ref: UI_Element_Ref
	if key == ui_key_null() {
		cloned_name := ""
		if name != "" {
			alloc_err: mem.Allocator_Error
			cloned_name, alloc_err = strings.clone(name, ctx.frame_allocator)
			assert(alloc_err == .None)
		}
		element_ref = add_element(ctx.elements, key, final_config, cloned_name)
	} else if cached_ref, found := find_element_by_key(ctx.elements^, key); found {
		fmt.assertf(
			ctx.frame_idx > get_last_frame_idx(ctx.elements^, cached_ref),
			"adding two elements with the same id / key on the same frame is not allowed: " +
			"key %v, new element name %q, existing element name %q",
			key.hash,
			name,
			get_name(ctx.elements^, cached_ref),
		)
		element_ref = cached_ref
	} else {
		cloned_name := ""
		if name != "" {
			alloc_err: mem.Allocator_Error
			cloned_name, alloc_err = strings.clone(name, ctx.persistent_allocator)
			assert(alloc_err == .None)
		}
		element_ref = add_element(ctx.elements, key, final_config, cloned_name)
	}

	assert(element_ref != NIL_REF)

	// Reset animations if this element was absent on the previous frame
	// (check before updating last_frame_idx; using + 1 avoids u64 underflow at frame 0)
	was_absent := get_last_frame_idx(ctx.elements^, element_ref) + 1 < ctx.frame_idx
	if was_absent {
		set_hot(ctx.elements, element_ref, 0)
		set_active(ctx.elements, element_ref, 0)
	}

	set_last_frame_idx(ctx.elements, element_ref, ctx.frame_idx)
	set_config(ctx.elements, element_ref, final_config)

	size := get_size(ctx.elements^, element_ref)
	if final_config.layout.sizing.x.kind == .Fixed {
		size.x = final_config.layout.sizing.x.value
	}
	if final_config.layout.sizing.y.kind == .Fixed {
		size.y = final_config.layout.sizing.y.value
	}
	set_size(ctx.elements, element_ref, size)

	if ctx.current_parent_ref != NIL_REF {
		attach_child(ctx.elements, ctx.current_parent_ref, element_ref)
	}

	if !push(&ctx.element_ref_stack, element_ref) {
		panic("Unable to push element ref onto stack, panic")
	}

	ctx.current_parent_ref = element_ref

	comm := build_comm(&ctx.interaction, ctx.elements^, element_ref)
	set_last_comm(ctx.elements, element_ref, comm)

	return element_ref
}

begin_container :: proc(
	ctx: ^Context,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	element_ref := open_element(ctx, key, style, name = name)
	return get_last_comm(ctx.elements^, element_ref)
}

end_container :: proc(ctx: ^Context) {
	close_element(ctx)
}

container :: proc {
	container_basic,
	container_styled,
	container_data,
	container_data_styled,
}

container_basic :: proc(
	ctx: ^Context,
	body: proc(ctx: ^Context) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	comm := begin_container(ctx, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx)
	}
	end_container(ctx)
	return comm
}

container_styled :: proc(
	ctx: ^Context,
	style: Style,
	body: proc(ctx: ^Context) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	comm := begin_container(ctx, style, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx)
	}
	end_container(ctx)
	return comm
}

container_data :: proc(
	ctx: ^Context,
	data: ^$T,
	body: proc(ctx: ^Context, data: ^T) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	comm := begin_container(ctx, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx, data)
	}
	end_container(ctx)
	return comm
}

container_data_styled :: proc(
	ctx: ^Context,
	style: Style,
	data: ^$T,
	body: proc(ctx: ^Context, data: ^T) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	comm := begin_container(ctx, style, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx, data)
	}
	end_container(ctx)
	return comm
}

measure_intrinsic_size_for_axis :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	iter := make_tree_iterator(elements, root_ref, .Post_Order)

	for ref in next_tree_element(&iter) {
		config := get_config(elements^, ref)
		sizing_kind := config.layout.sizing[axis].kind
		if sizing_kind == .Fit || sizing_kind == .Grow {
			size := get_size(elements^, ref)
			size[axis] = calculate_element_size_for_axis(elements, ref, axis)
			set_size(elements, ref, size)
		}
	}
}

@(require_results)
is_main_axis :: proc(layout_direction: Layout_Direction, axis: base.Axis2) -> bool {
	return(
		(axis == .X && layout_direction == .Left_To_Right) ||
		(axis == .Y && layout_direction == .Top_To_Bottom) \
	)
}

@(require_results)
get_main_and_cross_axis :: proc(
	layout_direction: Layout_Direction,
) -> (
	main_axis: base.Axis2,
	cross_axis: base.Axis2,
) {
	if layout_direction == .Left_To_Right {
		main_axis = .X
		cross_axis = .Y
	} else {
		main_axis = .Y
		cross_axis = .X
	}
	return main_axis, cross_axis
}

// Resolves sizes of Grow children along the specified axis. Sharing of spaces is only
// done for Flow children. The distribution is done in rounds, and when clamped children
// to their min/max size is final.
resolve_grow_sizes_for_children :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	config := get_config(elements^, ref)
	main_axis := is_main_axis(config.layout.layout_direction, axis)
	content := content_box(elements^, ref)
	child_gap := calc_child_gap(elements, ref)
	available := content.size[axis] - child_gap

	sharing: small_array.Small_Array(MAX_ELEMENTS, UI_Element_Ref)

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		margins := get_margin_sum_for_axis(child_config.layout.margin, axis)
		sizing := child_config.layout.sizing[axis]

		if main_axis && child_config.layout.position_mode == .Flow {
			available -= margins
			if sizing.kind == .Grow && sizing.grow_factor > 0 {
				ok := small_array.append_elem(&sharing, child_ref)
				assert(ok)
			} else {
				available -= get_size(elements^, child_ref)[axis]
			}
		} else if sizing.kind == .Grow {
			// Cross axis or anchored
			size := get_size(elements^, child_ref)
			size[axis] = clamp_to_sizing(content.size[axis] - margins, sizing)
			set_size(elements, child_ref, size)
		}
	}

	unresolved := small_array.slice(&sharing)
	progress := true

	for len(unresolved) > 0 && progress {
		sum_factors: f32 = 0
		for child_ref in unresolved {
			sum_factors += get_config(elements^, child_ref).layout.sizing[axis].grow_factor
		}

		size_per_factor := available / sum_factors
		total: f32 = 0

		for child_ref in unresolved {
			sizing := get_config(elements^, child_ref).layout.sizing[axis]
			size := get_size(elements^, child_ref)
			size[axis] = clamp_to_sizing(sizing.grow_factor * size_per_factor, sizing)
			set_size(elements, child_ref, size)
			total += size[axis]
		}

		too_big := total > available
		kept := 0
		for child_ref in unresolved {
			sizing := get_config(elements^, child_ref).layout.sizing[axis]
			child_size_axis := get_size(elements^, child_ref)[axis]
			limit := too_big ? sizing.min_value : sizing.max_value
			if child_size_axis == limit {
				available -= child_size_axis
			} else {
				unresolved[kept] = child_ref
				kept += 1
			}
		}

		progress = kept < len(unresolved)
		unresolved = unresolved[:kept]
	}
}

resolve_percentage_sizes_for_children :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	content_available_size := content_box(elements^, ref).size

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		sizing_info := get_config(elements^, child_ref).layout.sizing[axis]
		if sizing_info.kind == .Percentage {
			size := get_size(elements^, child_ref)
			size[axis] = clamp_to_sizing(
				content_available_size[axis] * sizing_info.value,
				sizing_info,
			)
			set_size(elements, child_ref, size)
		}
	}
}

resolve_dependent_sizes_for_axis :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	iter := make_tree_iterator(elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		resolve_percentage_sizes_for_children(elements, ref, axis)
		resolve_grow_sizes_for_children(elements, ref, axis)
	}
}

// TODO(Thomas): @Speed This could probably check if the element has fit sizing on
// any of the axes, because I'm pretty sure that's the only case where this really matters.
// The element's sizing mode (Fit, Fixed, Grow) determines how the text affects layout:
// - Fit: Element sizes to fit text content
// - Fixed: Element uses specified size, text renders within
// - Grow: Element can grow/shrink, text wraps as needed
measure_text_sizes :: proc(ctx: ^Context, root_ref: UI_Element_Ref) {
	iter := make_tree_iterator(ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		config := get_config(ctx.elements^, ref)

		if .Text in config.capability_flags {
			intrinsic := textpkg.measure_text_intrinsic(
				config.content.text_data.text,
				&ctx.text_system,
				config.layout.font_id,
			)

			text_content_size := intrinsic + get_box_sum(content_inset(config.layout))
			set_text_content_size(ctx.elements, ref, text_content_size)

			size := get_size(ctx.elements^, ref)

			if config.layout.sizing.x.kind != .Fixed {
				size.x = clamp_to_sizing(text_content_size.x, config.layout.sizing.x)
			}

			if config.layout.sizing.y.kind != .Fixed {
				size.y = clamp_to_sizing(text_content_size.y, config.layout.sizing.y)
			}

			set_size(ctx.elements, ref, size)
		}
	}
}

@(require_results)
wrap_text :: proc(ctx: ^Context, root_ref: UI_Element_Ref) -> mem.Allocator_Error {
	iter := make_tree_iterator(ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		config := get_config(ctx.elements^, ref)

		if .Text in config.capability_flags {
			inset := content_inset(config.layout)
			text := config.content.text_data.text
			text_wrap_mode := config.layout.text_wrap_mode
			size := get_size(ctx.elements^, ref)

			// Determine available width for text wrapping.
			// Use parent's available space if it's more constrained than element's size.
			wrap_width := content_box(ctx.elements^, ref).size.x

			sizing_x_kind := config.layout.sizing.x.kind
			parent_ref := get_parent(ctx.elements^, ref)

			if parent_ref != NIL_REF {
				parent_available := content_box(ctx.elements^, parent_ref).size

				// If parent has less space, use that and account for text's own padding/border,
				// unless text_wrap_mode is .None, then allow overflow.
				if parent_available.x < size.x && text_wrap_mode != .None {
					wrap_width = parent_available.x - get_box_sum_for_axis(inset, .X)
				}

				// Constrain element width to parent's available space for Fit sizing
				// unless text_wrap_mode is .None.
				if sizing_x_kind == .Fit && text_wrap_mode != .None {
					if parent_available.x < size.x {
						size.x = clamp_to_sizing(parent_available.x, config.layout.sizing.x)
					}
				}
			}

			// Text layout
			key := get_key(ctx.elements^, ref)
			layout_allocator := ctx.persistent_allocator
			if key == ui_key_null() {
				layout_allocator = ctx.frame_allocator
			}

			layout_params := textpkg.Text_Layout_Params {
				wrap_width,
				config.layout.font_id,
				config.layout.text_alignment_x,
				text_wrap_mode,
			}

			text_hash := hash.fnv64a(transmute([]u8)text)
			entry := get_text_layout_cache_entry(ctx.elements^, ref)
			text_layout: textpkg.Text_Layout

			if entry.text_hash == text_hash && entry.params == layout_params {
				// Cache is valid
				text_layout = entry.layout
			} else {
				// Cache is invalid
				text_layout = textpkg.layout_text(
					&ctx.text_system,
					text,
					layout_params,
					layout_allocator,
					ctx.frame_allocator,
				) or_return

				// Deinit old layout only after the new layout succeeds
				textpkg.deinit_text_layout(&entry.layout, layout_allocator)

				set_text_layout_cache_entry(
					ctx.elements,
					ref,
					{text_hash = text_hash, params = layout_params, layout = text_layout},
				)
			}

			// Update text_content_size.y based on wrapped height
			final_height := text_layout.size.y + get_box_sum_for_axis(inset, .Y)
			text_content_size := get_text_content_size(ctx.elements^, ref)
			text_content_size.y = final_height
			set_text_content_size(ctx.elements, ref, text_content_size)

			// Update element size for Fit and Grow sizing (not Fixed)
			sizing_y_kind := config.layout.sizing.y.kind
			if sizing_y_kind == .Fit || sizing_y_kind == .Grow {
				size.y = clamp_to_sizing(final_height, config.layout.sizing.y)
			}

			set_size(ctx.elements, ref, size)
		}
	}

	return nil
}

@(require_results)
element_rect :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Rect {
	pos := get_position(elements, ref)
	size := get_size(elements, ref)
	return base.Rect{i32(pos.x), i32(pos.y), i32(size.x), i32(size.y)}
}

@(require_results)
get_alignment_factor :: #force_inline proc(align: $E) -> f32 {
	// NOTE(Thomas): This works because Alignment_X and Alignment_Y are both
	// representing the positions (Start, Center, End) which have the values 0, 1, 2
	result := f32(align) * 0.5
	assert(result >= 0)
	return result
}

@(require_results)
get_alignment_factors :: #force_inline proc(
	align_x: base.Alignment_X,
	align_y: base.Alignment_Y,
) -> base.Vec2 {
	return {get_alignment_factor(align_x), get_alignment_factor(align_y)}
}

// Sums the opposite sides of a box per axis: left + right for x, top + bottom for y.
@(require_results)
get_box_sum :: proc(box: Box) -> base.Vec2 {
	return {box.left + box.right, box.top + box.bottom}
}

// Generic helper for summing box values (padding, border, margin) for a given axis
@(require_results)
get_box_sum_for_axis :: proc(box: Box, axis: base.Axis2) -> f32 {
	return get_box_sum(box)[axis]
}

// The inset from an element's outer edge to its content box: padding plus border, per side.
@(require_results)
content_inset :: proc(layout: Layout_Config) -> Box {
	padding := Box(layout.padding)
	border := Box(layout.border)
	return Box {
		top = padding.top + border.top,
		right = padding.right + border.right,
		bottom = padding.bottom + border.bottom,
		left = padding.left + border.left,
	}
}

@(require_results)
get_margin_for_axis :: proc(margin: Margin, axis: base.Axis2) -> (f32, f32) {
	if axis == .X {
		return margin.left, margin.right
	} else {
		return margin.top, margin.bottom
	}
}

@(require_results)
get_margin_sum_for_axis :: proc(margin: Margin, axis: base.Axis2) -> f32 {
	return get_box_sum_for_axis(Box(margin), axis)
}

// The inner content box of an element, inset by padding and border.
// origin is the top left where content starts, size is the space available for it.
Content_Box :: struct {
	origin: base.Vec2,
	size:   base.Vec2,
}

@(require_results)
content_box :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Content_Box {
	config := get_config(elements, ref)
	inset := content_inset(config.layout)
	size := get_size(elements, ref)
	pos := get_position(elements, ref)

	available := size - get_box_sum(inset)
	result_size := base.Vec2 {
		math.clamp(available.x, 0, size.x),
		math.clamp(available.y, 0, size.y),
	}

	assert(result_size.x >= 0)
	assert(result_size.y >= 0)

	return Content_Box{origin = pos + {inset.left, inset.top}, size = result_size}
}

// Text origin in screen space
@(require_results)
text_origin :: proc(
	elements: UI_Elements,
	ref: UI_Element_Ref,
	text_layout: textpkg.Text_Layout,
) -> base.Vec2 {
	box := content_box(elements, ref)
	scroll_offset := get_scroll_region(elements, ref).offset
	start_pos := box.origin - scroll_offset

	switch get_config(elements, ref).layout.text_alignment_y {
	case .Top:
	// No change
	case .Center:
		start_pos.y += (box.size.y - text_layout.size.y) / 2
	case .Bottom:
		start_pos.y += box.size.y - text_layout.size.y
	}
	return start_pos
}

position_anchored_children :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	box := content_box(elements^, ref)

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Anchored {
			child_size := get_size(elements^, child_ref)
			child_margin := child_config.layout.margin
			relative_position := child_config.layout.relative_position

			factors := get_alignment_factors(
				child_config.layout.alignment_x,
				child_config.layout.alignment_y,
			)
			margin_size := get_box_sum(Box(child_margin))

			// Gives natural alignment, e.g. left side of child is aligned with left side of parent
			// when .Left for alignment_x, and right side of child is aligned with right side of parent
			// when .Right for alignment_x. Same for .Top and .Bottom for alignment_y.
			remaining :=
				base.Vec2{child_margin.left, child_margin.top} +
				(box.size - child_size - margin_size) * factors

			set_position(elements, child_ref, box.origin + remaining + relative_position)
		}
	}
}

@(require_results)
measure_flow_content_size :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
) -> (
	content_size: base.Vec2,
) {
	dir := get_config(elements^, ref).layout.layout_direction
	main_axis, cross_axis := get_main_and_cross_axis(dir)

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Flow {
			child_size := get_size(elements^, child_ref)
			child_margin := child_config.layout.margin
			margin_main := get_margin_sum_for_axis(child_margin, main_axis)
			margin_cross := get_margin_sum_for_axis(child_margin, cross_axis)

			content_size[main_axis] += child_size[main_axis] + margin_main
			content_size[cross_axis] = max(
				content_size[cross_axis],
				child_size[cross_axis] + margin_cross,
			)
		}
	}

	content_size[main_axis] += calc_child_gap(elements, ref)
	return
}

update_scroll_region :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	config := get_config(elements^, ref)
	flags := config.capability_flags

	if .Scrollable_X in flags || .Scrollable_Y in flags {
		available_size := content_box(elements^, ref).size
		content_size := measure_flow_content_size(elements, ref)

		if .Text in flags {
			text_size := get_text_layout_cache_entry(elements^, ref).layout.size
			content_size.x = max(content_size.x, text_size.x)
			content_size.y = max(content_size.y, text_size.y)
		}

		max_offset := base.Vec2 {
			max(0.0, content_size.x - available_size.x),
			max(0.0, content_size.y - available_size.y),
		}

		if .Scrollable_X not_in flags do max_offset.x = 0
		if .Scrollable_Y not_in flags do max_offset.y = 0

		scroll_region := get_scroll_region(elements^, ref)
		scroll_region.content_size = content_size
		scroll_region.max_offset = max_offset
		for axis in base.Axis2 {
			scroll_region.offset[axis] = clamp(scroll_region.offset[axis], 0, max_offset[axis])
			scroll_region.target_offset[axis] = clamp(
				scroll_region.target_offset[axis],
				0,
				max_offset[axis],
			)
		}
		set_scroll_region(elements, ref, scroll_region)
	}
}

position_flow_children :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	config := get_config(elements^, ref)
	scroll_offset := get_scroll_region(elements^, ref).offset

	// Setup Axes
	dir := config.layout.layout_direction
	main_axis, cross_axis := get_main_and_cross_axis(dir)

	box := content_box(elements^, ref)
	available_size := box.size

	// Content size
	content_size := measure_flow_content_size(elements, ref)
	remaining_space_main := available_size[main_axis] - content_size[main_axis]

	// Determine starting position
	start_pos := box.origin
	align_factors := get_alignment_factors(config.layout.alignment_x, config.layout.alignment_y)
	main_pos := start_pos[main_axis] + (remaining_space_main * align_factors[main_axis])

	// Adjust for scroll
	main_pos -= scroll_offset[main_axis]

	// Position children
	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Flow {
			child_size := get_size(elements^, child_ref)
			child_margin := child_config.layout.margin
			margin_main_start, margin_main_end := get_margin_for_axis(child_margin, main_axis)
			margin_cross_start, margin_cross_end := get_margin_for_axis(child_margin, cross_axis)

			child_pos: base.Vec2
			// Main axis (apply start margin)
			child_pos[main_axis] = main_pos + margin_main_start
			main_pos +=
				child_size[main_axis] +
				margin_main_start +
				margin_main_end +
				config.layout.child_gap

			// Cross axis (apply start margin)
			remaining_space_cross :=
				available_size[cross_axis] -
				child_size[cross_axis] -
				margin_cross_start -
				margin_cross_end

			child_pos[cross_axis] =
				start_pos[cross_axis] +
				margin_cross_start +
				(remaining_space_cross * align_factors[cross_axis]) -
				scroll_offset[cross_axis]

			set_position(elements, child_ref, child_pos)
		}
	}
}

// The clip rect of the child must always at least be as restrictive as the clip rect of the parent
update_clip_rect :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	window_size: base.Vector2i32,
) {
	parent_ref := get_parent(elements^, ref)

	// root element
	if parent_ref == NIL_REF {
		set_clip_rect(elements, ref, base.Rect{0, 0, window_size.x, window_size.y})
	} else {
		parent_clip := get_clip_rect(elements^, parent_ref)
		clip_config := get_config(elements^, ref).clip
		should_clip := clip_config.clip_axes.x || clip_config.clip_axes.y

		if should_clip {
			new_constraint := element_rect(elements^, ref)

			// NOTE(Thomas): If X clipping is disabled, we ignore the element's width constraint
			// and use the parent's width constraint instead.
			if !clip_config.clip_axes.x {
				new_constraint.x = parent_clip.x
				new_constraint.w = parent_clip.w
			}

			// NOTE(Thomas): If Y clipping is disabled, we ignore the element's height constraint
			// and use the parent's height constraint instead.
			if !clip_config.clip_axes.y {
				new_constraint.y = parent_clip.y
				new_constraint.h = parent_clip.h
			}

			set_clip_rect(elements, ref, base.intersect_rects(parent_clip, new_constraint))
		} else {
			set_clip_rect(elements, ref, parent_clip)
		}
	}
}

update_layout_geometry :: proc(ctx: ^Context, root_ref: UI_Element_Ref) {
	iter := make_tree_iterator(ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		scroll_region := get_scroll_region(ctx.elements^, ref)
		base.animate_vec2(&scroll_region.offset, scroll_region.target_offset, ctx.dt, 20.0)
		set_scroll_region(ctx.elements, ref, scroll_region)

		update_scroll_region(ctx.elements, ref)
		position_flow_children(ctx.elements, ref)
		position_anchored_children(ctx.elements, ref)
		update_clip_rect(ctx.elements, ref, ctx.window_size)
	}
}

// Helper to get an element ref by key.
@(require_results)
get_element_by_key :: proc(ctx: ^Context, key: UI_Key) -> (UI_Element_Ref, bool) {
	return find_element_by_key(ctx.elements^, key)
}

// Helper to print all the elements in the hierarchy
print_element_hierarchy :: proc(elements: ^UI_Elements, root_ref: UI_Element_Ref) {
	iter := make_tree_iterator(elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		log.infof(
			"id: %v, size: %v, pos: %v",
			get_name(elements^, ref),
			get_size(elements^, ref),
			get_position(elements^, ref),
		)
	}
}
