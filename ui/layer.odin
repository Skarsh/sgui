package ui

import "core:container/small_array"

import base "../base"

MAX_LAYERS :: 64

Anchor_Point :: struct {
	x: base.Alignment_X,
	y: base.Alignment_Y,
}

Layer_Anchor :: struct {
	target:       UI_Element_Ref,
	target_point: Anchor_Point,
	self_point:   Anchor_Point,
	offset:       base.Vec2,
}

Layer :: struct {
	root_ref: UI_Element_Ref,
	anchor:   Layer_Anchor,
}

begin_layer :: proc(
	ctx: ^Context,
	style: Style = {},
	anchor: Layer_Anchor = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	element_ref := open_element(ctx, key, style, name = name, detached = true)
	push_ok := small_array.push_back(
		&ctx.layers,
		Layer{root_ref = element_ref, anchor = anchor},
	)
	assert(push_ok)
	return get_last_comm(ctx.elements, element_ref)
}

end_layer :: proc(ctx: ^Context) {
	close_element(ctx)
}

@(private)
position_layer :: proc(ctx: ^Context, layer: Layer) {
	elem := get_element_ptr(&ctx.elements, layer.root_ref)
	anchor := layer.anchor
	win_size := base.Vec2{f32(ctx.window_size.x), f32(ctx.window_size.y)}

	target_pos: base.Vec2
	target_size := win_size
	has_valid_target := false

	if is_valid_ref(ctx.elements, anchor.target) {
		target_elem := get_element_ptr(&ctx.elements, anchor.target)
		if target_elem.last_frame_idx == ctx.frame_idx {
			has_valid_target = true
			target_pos = target_elem.position
			target_size = target_elem.size
		}
	}

	target_factors := get_alignment_factors(anchor.target_point.x, anchor.target_point.y)
	self_factors := get_alignment_factors(anchor.self_point.x, anchor.self_point.y)

	layer_pos :=
		target_pos + target_size * target_factors - elem.size * self_factors + anchor.offset
	flipped_pos :=
		target_pos +
		target_size * (base.Vec2{1, 1} - target_factors) -
		elem.size * (base.Vec2{1, 1} - self_factors) -
		anchor.offset

	for axis in base.Axis2 {
		overflows := layer_pos[axis] < 0 || layer_pos[axis] + elem.size[axis] > win_size[axis]

		if has_valid_target && overflows {
			if flipped_pos[axis] >= 0 && flipped_pos[axis] + elem.size[axis] <= win_size[axis] {
				layer_pos[axis] = flipped_pos[axis]
			}
		}

		max_pos := max(0, win_size[axis] - elem.size[axis])
		layer_pos[axis] = clamp(layer_pos[axis], 0, max_pos)
	}

	elem.position = layer_pos
}
