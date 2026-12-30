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
	target_pos := get_position(ctx.elements, layer.target)

	target_alignment_factors := get_alignment_factors(
		layer.target_anchor_point.x,
		layer.target_anchor_point.y,
	)

	// CONTINUE HERE:
	// Calculate where the target anchor point position is
	// then the self anchor point position. Then the new root
	// elem position for the layer should follow this equation:
	// layer_pos = target_point - self_point + offset
}
