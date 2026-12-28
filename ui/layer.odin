package ui

import "core:container/small_array"

MAX_LAYERS :: 64

Layer :: struct {
	root_ref: UI_Element_Ref,
}

begin_layer :: proc(
	ctx: ^Context,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm {
	key := ui_key(ctx, id, loc)
	element_ref := open_element(ctx, key, style, name = name, detached = true)
	push_ok := small_array.push_back(&ctx.layers, Layer{root_ref = element_ref})
	assert(push_ok)
	return get_last_comm(ctx.elements, element_ref)
}

end_layer :: proc(ctx: ^Context) {
	close_element(ctx)
}
