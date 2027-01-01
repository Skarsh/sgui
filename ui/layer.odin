package ui

import "core:container/small_array"

import base "../base"

MAX_LAYERS :: 64

Anchor_Point :: struct {
	x: base.Alignment_X,
	y: base.Alignment_Y,
}

Layer :: struct {
	root_ref:            UI_Element_Ref,
	target:              UI_Element_Ref,
	target_anchor_point: Anchor_Point,
	self_anchor_point:   Anchor_Point,
	offset:              base.Vec2,
}

begin_layer :: proc(
	ctx: ^Context,
	style: Style = {},
	name: string = "",
	id: string = "",
	target: UI_Element_Ref = {},
	target_anchor_point: Anchor_Point = {},
	self_anchor_point: Anchor_Point = {},
	offset: base.Vec2 = {},
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	element_ref := open_element(ctx, key, style, name = name, detached = true)
	push_ok := small_array.push_back(
		&ctx.layers,
		Layer {
			root_ref = element_ref,
			target = target,
			target_anchor_point = target_anchor_point,
			self_anchor_point = self_anchor_point,
			offset = offset,
		},
	)
	assert(push_ok)
	return get_last_comm(ctx.elements, element_ref)
}

end_layer :: proc(ctx: ^Context) {
	close_element(ctx)
}

position_layer :: proc(ctx: ^Context, layer: Layer) {
	root_ref := layer.root_ref

	elem := get_element_ptr(&ctx.elements, root_ref)
	target := layer.target

	target_pos: base.Vec2 = {0, 0}
	target_size: base.Vec2 = {f32(ctx.window_size.x), f32(ctx.window_size.y)}

	if is_valid_ref(ctx.elements, layer.target) {
		target_elem := get_element_ptr(&ctx.elements, target)
		if target_elem.last_frame_idx == ctx.frame_idx {
			target_pos = target_elem.position
			target_size = target_elem.size
		}
	}

	target_alignment_factors := get_alignment_factors(
		layer.target_anchor_point.x,
		layer.target_anchor_point.y,
	)

	target_anchor_point_pos := target_pos + target_size * target_alignment_factors

	self_alignment_factors := get_alignment_factors(
		layer.self_anchor_point.x,
		layer.self_anchor_point.y,
	)

	self_local_anchor_point_pos := elem.size * self_alignment_factors
	layer_pos := target_anchor_point_pos - self_local_anchor_point_pos + layer.offset

	elem.position = layer_pos
}
