package ui

import "core:container/small_array"
import "core:fmt"
import "core:log"
import "core:math"
import "core:mem"
import "core:strings"

import base "../base"
import textpkg "../text"

EPSILON :: 0.001
MAX_GROW_FACTOR :: 1000

Layout_Direction :: enum {
	Row,
	Column,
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

Axis_Set :: bit_set[base.Axis2]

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
	scroll:           Axis_Set,
	clip:             Axis_Set,
	capability_flags: Capability_Flags,
	content_flags:    Content_Flags,
	content:          Element_Content,
}

element_equip_text :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	text: string,
	text_fill: base.Fill = {},
) {
	elem := get_element_ptr(elements, ref)
	elem.config.content_flags |= {.Text}

	if elem.config.text_fill == nil {
		if text_fill == nil {
			elem.config.text_fill = base.fill_color(255, 255, 255)
		} else {
			elem.config.text_fill = text_fill
		}
	}

	elem.config.content.text_data = Text_Data {
		text = text,
	}
}

element_equip_shape :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, shape_data: Shape_Data) {
	elem := get_element_ptr(elements, ref)
	elem.config.content_flags |= {.Shape}
	elem.config.content.shape_data = shape_data
}

element_equip_image :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, texture_id: Texture_Id) {
	elem := get_element_ptr(elements, ref)
	elem.config.content_flags |= {.Image}
	elem.config.content.texture_id = texture_id
}

@(require_results)
calc_child_gap :: proc(flow_children: int, child_gap: f32) -> f32 {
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
	elem := get_element_ptr(elements, ref)
	inset_sum := get_box_sum_for_axis(content_inset(elem.config.layout), axis)

	content_size := measure_flow_content_size(elements, ref)[axis]
	total_size := content_size + inset_sum

	// text_content_size already includes padding and border
	if .Text in elem.config.content_flags {
		total_size = max(total_size, elem.text_content_size[axis])
	}

	total_size = clamp_to_sizing(total_size, elem.config.layout.sizing[axis])

	assert(total_size >= 0)
	return total_size
}

close_element :: proc(ctx: ^Context) {
	_, ok := small_array.pop_back_safe(&ctx.element_ref_stack)
	assert(ok)

	count := small_array.len(ctx.element_ref_stack)
	if count > 0 {
		ctx.current_parent_ref = small_array.get(ctx.element_ref_stack, count - 1)
	} else {
		ctx.current_parent_ref = NIL_REF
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
	detached: bool = false,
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
	if key != ui_key_null() {
		if cached_ref, found := find_element_by_key(ctx.elements, key); found {
			cached := get_element_ptr(&ctx.elements, cached_ref)
			fmt.assertf(
				ctx.frame_idx > cached.last_frame_idx,
				"adding two elements with the same id / key on the same frame is not allowed: " +
				"key %v, new element name %q, existing element name %q",
				key.hash,
				name,
				cached.name,
			)
			element_ref = cached_ref
		}
	}

	if element_ref == NIL_REF {
		element_ref = add_element(&ctx.elements, key, final_config, "")
	}

	fmt.assertf(
		element_ref != NIL_REF,
		"exceeded element capacity (%d), provide a larger elements_mem buffer to ui.init",
		len(ctx.elements.elements) - 1,
	)

	elem := get_element_ptr(&ctx.elements, element_ref)

	if name != "" {
		alloc_err: mem.Allocator_Error
		elem.name, alloc_err = strings.clone(name, ctx.frame_allocator)
		assert(alloc_err == .None)
	} else {
		elem.name = ""
	}

	// Reset animations if this element was absent on the previous frame
	// (check before updating last_frame_idx, using + 1 avoids u64 underflow at frame 0)
	was_absent := elem.last_frame_idx + 1 < ctx.frame_idx
	if was_absent {
		elem.hot = 0
		elem.active = 0
	}

	elem.last_frame_idx = ctx.frame_idx
	elem.config = final_config

	if final_config.layout.sizing.x.kind == .Fixed {
		elem.size.x = final_config.layout.sizing.x.value
	}
	if final_config.layout.sizing.y.kind == .Fixed {
		elem.size.y = final_config.layout.sizing.y.value
	}

	if ctx.current_parent_ref != NIL_REF && !detached {
		attach_child(&ctx.elements, ctx.current_parent_ref, element_ref)
	}

	if !small_array.push_back(&ctx.element_ref_stack, element_ref) {
		panic("Unable to push element ref onto stack, panic")
	}

	ctx.current_parent_ref = element_ref

	elem.last_comm = build_comm(&ctx.interaction, &ctx.elements, element_ref)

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
	return get_last_comm(ctx.elements, element_ref)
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
		elem := get_element_ptr(elements, ref)
		sizing_kind := elem.config.layout.sizing[axis].kind
		if sizing_kind == .Fit || sizing_kind == .Grow {
			elem.size[axis] = calculate_element_size_for_axis(elements, ref, axis)
		}
	}
}

@(require_results)
is_main_axis :: proc(layout_direction: Layout_Direction, axis: base.Axis2) -> bool {
	return (axis == .X && layout_direction == .Row) || (axis == .Y && layout_direction == .Column)
}

@(require_results)
get_main_and_cross_axis :: proc(
	layout_direction: Layout_Direction,
) -> (
	main_axis: base.Axis2,
	cross_axis: base.Axis2,
) {
	if layout_direction == .Row {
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
	elem := get_element_ptr(elements, ref)
	main_axis := is_main_axis(elem.config.layout.layout_direction, axis)
	content := content_box(elements, ref)
	available := content.size[axis]
	flow_children := 0

	sharing_buf := elements.grow_scratch
	sharing_count := 0

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child := get_element_ptr(elements, child_ref)
		margins := get_margin_sum_for_axis(child.config.layout.margin, axis)
		sizing := child.config.layout.sizing[axis]

		if main_axis && child.config.layout.position_mode == .Flow {
			flow_children += 1
			available -= margins
			if sizing.kind == .Grow && sizing.grow_factor > 0 {
				assert(sharing_count < len(sharing_buf))
				sharing_buf[sharing_count] = child_ref
				sharing_count += 1
			} else {
				available -= child.size[axis]
			}
		} else if sizing.kind == .Grow {
			// Cross axis or anchored
			child.size[axis] = clamp_to_sizing(content.size[axis] - margins, sizing)
		}
	}

	available -= calc_child_gap(flow_children, elem.config.layout.child_gap)

	unresolved := sharing_buf[:sharing_count]
	progress := true

	for len(unresolved) > 0 && progress {
		sum_factors: f32 = 0
		for child_ref in unresolved {
			child := get_element_ptr(elements, child_ref)
			sum_factors += child.config.layout.sizing[axis].grow_factor
		}

		size_per_factor := available / sum_factors
		total: f32 = 0

		for child_ref in unresolved {
			child := get_element_ptr(elements, child_ref)
			sizing := child.config.layout.sizing[axis]
			child.size[axis] = clamp_to_sizing(sizing.grow_factor * size_per_factor, sizing)
			total += child.size[axis]
		}

		too_big := total > available
		kept := 0
		for child_ref in unresolved {
			child := get_element_ptr(elements, child_ref)
			sizing := child.config.layout.sizing[axis]
			limit := too_big ? sizing.min_value : sizing.max_value
			if child.size[axis] == limit {
				available -= child.size[axis]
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
	content_available_size := content_box(elements, ref).size

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child := get_element_ptr(elements, child_ref)
		sizing_info := child.config.layout.sizing[axis]
		if sizing_info.kind == .Percentage {
			child.size[axis] = clamp_to_sizing(
				content_available_size[axis] * sizing_info.value,
				sizing_info,
			)
		}
	}
}

resolve_dependent_sizes_for_axis :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	axis: base.Axis2,
	window_size: [2]i32,
) {

	element := get_element_ptr(elements, root_ref)
	sizing := element.config.layout.sizing[axis]
	switch sizing.kind {
	case .Grow:
		element.size[axis] = clamp_to_sizing(
			f32(window_size[axis]) - get_margin_sum_for_axis(element.config.layout.margin, axis),
			sizing,
		)
	case .Percentage:
		element.size[axis] = clamp_to_sizing(f32(window_size[axis]) * sizing.value, sizing)
	case .Fit, .Fixed:
	// Do nothing
	}

	iter := make_tree_iterator(elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		if get_first_child(elements^, ref) != NIL_REF {
			resolve_percentage_sizes_for_children(elements, ref, axis)
			resolve_grow_sizes_for_children(elements, ref, axis)
		}
	}
}

@(private = "file")
@(require_results)
text_cache_target :: proc(
	ctx: ^Context,
	elem: ^UI_Element,
	cache: ^Epoch_Arena,
) -> (
	allocator: mem.Allocator,
	epoch: u64,
) {
	if elem.key == ui_key_null() {
		return ctx.frame_allocator, 0
	}
	return mem.arena_allocator(&cache.arena), cache.epoch
}

// Stage 1: shapes all text elements (with epoch-cached results) and sets intrinsic X width
// for elements whose width depends on text content (Fit/Grow). Y height is computed after
// wrapping in wrap_text.
@(require_results)
measure_text_sizes :: proc(ctx: ^Context, root_ref: UI_Element_Ref) -> mem.Allocator_Error {
	iter := make_tree_iterator(&ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		elem := get_element_ptr(&ctx.elements, ref)

		if .Text in elem.config.content_flags {
			text := elem.config.content.text_data.text
			shape_params := Shape_Params {
				text_hash = hash_string(text),
				font_id   = elem.config.layout.font_id,
			}
			entry := &elem.text_layout_cache_entry

			if entry.shape_epoch != ctx.text_shape_cache.epoch ||
			   entry.shape_params != shape_params {
				allocator, epoch := text_cache_target(ctx, elem, &ctx.text_shape_cache)
				entry.shaped = textpkg.shape_text(
					&ctx.text_system,
					text,
					shape_params.font_id,
					allocator,
					ctx.frame_allocator,
				) or_return
				entry.shape_params = shape_params
				entry.shape_epoch = epoch

				// Stage 1 changed: invalidate Stage 2 so layout.glyphs cannot dangle.
				entry.wrap_epoch = 0
				entry.layout = {}
			}

			sizing_x_kind := elem.config.layout.sizing.x.kind
			if sizing_x_kind == .Fit || sizing_x_kind == .Grow {
				inset_x := get_box_sum_for_axis(content_inset(elem.config.layout), .X)
				elem.text_content_size.x = entry.shaped.intrinsic_size.x + inset_x
				elem.size.x = clamp_to_sizing(
					elem.text_content_size.x,
					elem.config.layout.sizing.x,
				)
			}
		}
	}

	return nil
}

@(require_results)
wrap_text :: proc(ctx: ^Context, root_ref: UI_Element_Ref) -> mem.Allocator_Error {
	iter := make_tree_iterator(&ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		elem := get_element_ptr(&ctx.elements, ref)

		if .Text in elem.config.content_flags {
			inset := content_inset(elem.config.layout)
			text_wrap_mode := elem.config.layout.text_wrap_mode

			sizing_x_kind := elem.config.layout.sizing.x.kind
			parent_ref := get_parent(ctx.elements, ref)

			if parent_ref != NIL_REF && sizing_x_kind == .Fit && text_wrap_mode != .None {
				parent_available := content_box(&ctx.elements, parent_ref).size
				margin_sum_x := get_margin_sum_for_axis(elem.config.layout.margin, .X)
				if parent_available.x < elem.size.x + margin_sum_x {
					elem.size.x = clamp_to_sizing(
						parent_available.x - margin_sum_x,
						elem.config.layout.sizing.x,
					)
				}
			}

			wrap_width := content_box(&ctx.elements, ref).size.x

			// Stage 2: wrap shaped text (Stage 1 already ran in measure_text_sizes).
			wrap_params := textpkg.Wrap_Params {
				available_width = wrap_width,
				alignment_x     = elem.config.layout.text_alignment_x,
				wrap_mode       = text_wrap_mode,
			}

			entry := &elem.text_layout_cache_entry
			if entry.wrap_epoch != ctx.text_wrap_cache.epoch || entry.wrap_params != wrap_params {
				allocator, epoch := text_cache_target(ctx, elem, &ctx.text_wrap_cache)
				entry.layout = textpkg.wrap_shaped_text(
					entry.shaped,
					wrap_params,
					allocator,
					ctx.frame_allocator,
				) or_return
				entry.wrap_params = wrap_params
				entry.wrap_epoch = epoch
			}

			// Update text_content_size.y based on wrapped height
			final_height := entry.layout.size.y + get_box_sum_for_axis(inset, .Y)
			elem.text_content_size.y = final_height

			// Update element size for Fit and Grow sizing (not Fixed)
			sizing_y_kind := elem.config.layout.sizing.y.kind
			if sizing_y_kind == .Fit || sizing_y_kind == .Grow {
				elem.size.y = clamp_to_sizing(final_height, elem.config.layout.sizing.y)
			}
		}
	}

	return nil
}

@(require_results)
element_rect :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) -> base.Rect {
	elem := get_element_ptr(elements, ref)
	return base.Rect {
		i32(elem.position.x),
		i32(elem.position.y),
		i32(elem.size.x),
		i32(elem.size.y),
	}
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
content_box :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) -> Content_Box {
	elem := get_element_ptr(elements, ref)
	inset := content_inset(elem.config.layout)
	size := elem.size

	available := size - get_box_sum(inset)
	result_size := base.Vec2 {
		math.clamp(available.x, 0, size.x),
		math.clamp(available.y, 0, size.y),
	}

	assert(result_size.x >= 0)
	assert(result_size.y >= 0)

	return Content_Box{origin = elem.position + {inset.left, inset.top}, size = result_size}
}

// Text origin in screen space
@(require_results)
text_origin :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	text_layout: textpkg.Text_Layout,
) -> base.Vec2 {
	elem := get_element_ptr(elements, ref)
	box := content_box(elements, ref)
	start_pos := box.origin - elem.scroll_region.offset

	align_y := get_alignment_factor(elem.config.layout.text_alignment_y)
	start_pos.y += (box.size.y - text_layout.size.y) * align_y
	return start_pos
}

position_anchored_children :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	box := content_box(elements, ref)

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child := get_element_ptr(elements, child_ref)
		if child.config.layout.position_mode == .Anchored {
			child_margin := child.config.layout.margin
			relative_position := child.config.layout.relative_position

			factors := get_alignment_factors(
				child.config.layout.alignment_x,
				child.config.layout.alignment_y,
			)
			margin_size := get_box_sum(Box(child_margin))

			// Gives natural alignment, e.g. left side of child is aligned with left side of parent
			// when .Left for alignment_x, and right side of child is aligned with right side of parent
			// when .Right for alignment_x. Same for .Top and .Bottom for alignment_y.
			remaining :=
				base.Vec2{child_margin.left, child_margin.top} +
				(box.size - child.size - margin_size) * factors

			child.position = box.origin + remaining + relative_position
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
	elem := get_element_ptr(elements, ref)
	dir := elem.config.layout.layout_direction
	main_axis, cross_axis := get_main_and_cross_axis(dir)

	flow_children := 0
	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child := get_element_ptr(elements, child_ref)
		if child.config.layout.position_mode == .Flow {
			flow_children += 1
			child_margin := child.config.layout.margin
			margin_main := get_margin_sum_for_axis(child_margin, main_axis)
			margin_cross := get_margin_sum_for_axis(child_margin, cross_axis)

			content_size[main_axis] += child.size[main_axis] + margin_main
			content_size[cross_axis] = max(
				content_size[cross_axis],
				child.size[cross_axis] + margin_cross,
			)
		}
	}

	content_size[main_axis] += calc_child_gap(flow_children, elem.config.layout.child_gap)
	return
}

update_scroll_region :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	elem := get_element_ptr(elements, ref)
	scroll_axes := elem.config.scroll

	if scroll_axes != {} {
		available_size := content_box(elements, ref).size
		content_size := measure_flow_content_size(elements, ref)

		if .Text in elem.config.content_flags {
			text_layout := elem.text_layout_cache_entry.layout
			content_size.x = max(content_size.x, text_layout.size.x)
			content_size.y = max(content_size.y, text_layout.size.y)

			// Keep the caret inside the visible horizontal viewport for editable text.
			_, is_editable := elem.text_state.variant.(textpkg.Text_Edit_State)
			if .X in scroll_axes && is_editable {
				caret_pos, _ := textpkg.text_layout_caret_pos(
					text_layout,
					elem.text_state.selection.active,
				)
				content_size.x = max(content_size.x, caret_pos.x)
				clamped := clamp(
					elem.scroll_region.offset.x,
					caret_pos.x - available_size.x,
					caret_pos.x,
				)
				if clamped != elem.scroll_region.offset.x {
					elem.scroll_region.offset.x = clamped
					elem.scroll_region.target_offset.x = clamped
				}
			}
		}

		max_offset := base.Vec2 {
			max(0.0, content_size.x - available_size.x),
			max(0.0, content_size.y - available_size.y),
		}

		if .X not_in scroll_axes do max_offset.x = 0
		if .Y not_in scroll_axes do max_offset.y = 0

		elem.scroll_region.content_size = content_size
		elem.scroll_region.max_offset = max_offset
		for axis in base.Axis2 {
			elem.scroll_region.offset[axis] = clamp(
				elem.scroll_region.offset[axis],
				0,
				max_offset[axis],
			)
			elem.scroll_region.target_offset[axis] = clamp(
				elem.scroll_region.target_offset[axis],
				0,
				max_offset[axis],
			)
		}
	}
}

position_flow_children :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	elem := get_element_ptr(elements, ref)

	// Setup Axes
	dir := elem.config.layout.layout_direction
	main_axis, cross_axis := get_main_and_cross_axis(dir)

	box := content_box(elements, ref)
	available_size := box.size

	// Content size
	content_size := measure_flow_content_size(elements, ref)
	remaining_space_main := available_size[main_axis] - content_size[main_axis]

	// Determine starting position
	start_pos := box.origin
	align_factors := get_alignment_factors(
		elem.config.layout.alignment_x,
		elem.config.layout.alignment_y,
	)
	main_pos := start_pos[main_axis] + (remaining_space_main * align_factors[main_axis])

	// Adjust for scroll
	main_pos -= elem.scroll_region.offset[main_axis]

	// Position children
	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child := get_element_ptr(elements, child_ref)
		if child.config.layout.position_mode == .Flow {
			child_margin := child.config.layout.margin
			margin_main_start, margin_main_end := get_margin_for_axis(child_margin, main_axis)
			margin_cross_start, margin_cross_end := get_margin_for_axis(child_margin, cross_axis)

			// Main axis (apply start margin)
			child.position[main_axis] = main_pos + margin_main_start
			main_pos +=
				child.size[main_axis] +
				margin_main_start +
				margin_main_end +
				elem.config.layout.child_gap

			// Cross axis (apply start margin)
			remaining_space_cross :=
				available_size[cross_axis] -
				child.size[cross_axis] -
				margin_cross_start -
				margin_cross_end

			child.position[cross_axis] =
				start_pos[cross_axis] +
				margin_cross_start +
				(remaining_space_cross * align_factors[cross_axis]) -
				elem.scroll_region.offset[cross_axis]
		}
	}
}

// The clip rect of the child must always at least be as restrictive as the clip rect of the parent
update_clip_rect :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	window_size: base.Vector2i32,
) {
	elem := get_element_ptr(elements, ref)
	parent_ref := get_parent(elements^, ref)

	// root element
	if parent_ref == NIL_REF {
		elem.clip_rect = base.Rect{0, 0, window_size.x, window_size.y}
	} else {
		parent := get_element_ptr(elements, parent_ref)
		clip_axes := elem.config.clip

		if clip_axes != {} {
			new_constraint := element_rect(elements, ref)

			// NOTE(Thomas): If X clipping is disabled, we ignore the element's width constraint
			// and use the parent's width constraint instead.
			if .X not_in clip_axes {
				new_constraint.x = parent.clip_rect.x
				new_constraint.w = parent.clip_rect.w
			}

			// NOTE(Thomas): If Y clipping is disabled, we ignore the element's height constraint
			// and use the parent's height constraint instead.
			if .Y not_in clip_axes {
				new_constraint.y = parent.clip_rect.y
				new_constraint.h = parent.clip_rect.h
			}

			elem.clip_rect = base.intersect_rects(parent.clip_rect, new_constraint)
		} else {
			elem.clip_rect = parent.clip_rect
		}
	}
}

update_layout_geometry :: proc(ctx: ^Context, root_ref: UI_Element_Ref) {
	iter := make_tree_iterator(&ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		elem := get_element_ptr(&ctx.elements, ref)
		base.animate_vec2(
			&elem.scroll_region.offset,
			elem.scroll_region.target_offset,
			ctx.dt,
			20.0,
		)

		update_scroll_region(&ctx.elements, ref)
		position_flow_children(&ctx.elements, ref)
		position_anchored_children(&ctx.elements, ref)
		update_clip_rect(&ctx.elements, ref, ctx.window_size)
	}
}

// Helper to get an element ref by key.
@(require_results)
get_element_by_key :: proc(ctx: ^Context, key: UI_Key) -> (UI_Element_Ref, bool) {
	return find_element_by_key(ctx.elements, key)
}

// Helper to print all the elements in the hierarchy
print_element_hierarchy :: proc(elements: ^UI_Elements, root_ref: UI_Element_Ref) {
	iter := make_tree_iterator(elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		elem := get_element_ptr(elements, ref)
		log.infof("name: %v, size: %v, pos: %v", elem.name, elem.size, elem.position)
	}
}
