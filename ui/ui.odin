package ui

import "core:container/small_array"
import "core:fmt"
import "core:mem"

import "../base"
import textpkg "../text"

ELEMENT_STACK_SIZE :: 64
STYLE_STACK_SIZE :: 64
ID_STACK_SIZE :: 64

Epoch_Arena :: struct {
	arena: mem.Arena,
	epoch: u64,
}

Shape_Params :: struct {
	text_hash: u64,
	font_id:   int,
}

Text_Layout_Cache_Entry :: struct {
	shape_epoch:  u64,
	shape_params: Shape_Params,
	shaped:       textpkg.Shaped_Text,

	wrap_epoch:   u64,
	wrap_params:  textpkg.Wrap_Params,
	// layout.glyphs is a non-owning view into shaped.glyphs.
	layout:       textpkg.Text_Layout,
}

@(private = "file")
init_epoch_arena :: proc(ea: ^Epoch_Arena, backing_mem: []u8) {
	assert(len(backing_mem) > 0)
	mem.arena_init(&ea.arena, backing_mem)
	ea.epoch = 1
}

@(private = "file")
reset_epoch_arena_if_needed :: proc(ea: ^Epoch_Arena) {
	if ea.arena.offset >= len(ea.arena.data) / 2 {
		mem.arena_free_all(&ea.arena)
		ea.epoch += 1
	}
}

Context :: struct {
	persistent_allocator: mem.Allocator,
	frame_allocator:      mem.Allocator,
	font_stack:           small_array.Small_Array(STYLE_STACK_SIZE, int),
	text_color_stack:     small_array.Small_Array(STYLE_STACK_SIZE, base.Fill),
	theme:                Theme,
	// Id stack for making unique keys
	id_stack:             small_array.Small_Array(ID_STACK_SIZE, u64),
	draw_state:           Draw_State,
	interaction:          Interaction,
	frame_idx:            u64,
	total_ns:             u64,
	dt_ns:                u64,
	dt:                   f32,
	text_system:          textpkg.Text_System,
	text_shape_cache:     Epoch_Arena,
	text_wrap_cache:      Epoch_Arena,
	window_size:          [2]i32,
	elements:             ^UI_Elements,
	current_parent_ref:   UI_Element_Ref,
	root_element_ref:     UI_Element_Ref,
	element_ref_stack:    small_array.Small_Array(ELEMENT_STACK_SIZE, UI_Element_Ref),
}

Content_Flag :: enum {
	Text,
	Image,
	Shape,
}

Content_Flags :: bit_set[Content_Flag]

Capability :: enum {
	Active_Animation,
	Hot_Animation,
	Click_Animation,
	Clickable,
	Focusable,
	Selectable,
}

Capability_Flags :: bit_set[Capability]

init :: proc(
	ctx: ^Context,
	input: ^base.Input,
	text_measurement: ^textpkg.Text_Measurement,
	persistent_allocator: mem.Allocator,
	frame_allocator: mem.Allocator,
	draw_command_buffer: []Draw_Command,
	text_cache_mem: []u8,
	screen_size: [2]i32,
	font_configs: []base.Font_Config,
) {
	assert(len(draw_command_buffer) > 0)
	ctx^ = {} // zero memory
	ctx.interaction = Interaction {
		input = input,
	}
	ctx.persistent_allocator = persistent_allocator
	ctx.frame_allocator = frame_allocator
	ctx.window_size = screen_size
	ctx.theme = default_theme()

	// TODO(Thomas): Not sure if allocating LAOTs array using persistent allocator is the best
	// option, might be to have usage code specify the max number of elements, then pass in a
	// statically allocated array.
	ctx.elements = new(UI_Elements, persistent_allocator)
	init_ui_elements(ctx.elements)

	ts_err := textpkg.init_text_system(
		&ctx.text_system,
		text_measurement^,
		font_configs,
		persistent_allocator,
	)
	assert(ts_err == .None)

	// Split text_cache_mem 80/20 between shape and wrap arenas.
	shape_bytes := len(text_cache_mem) * 4 / 5
	assert(shape_bytes > 0 && shape_bytes < len(text_cache_mem))
	init_epoch_arena(&ctx.text_shape_cache, text_cache_mem[:shape_bytes])
	init_epoch_arena(&ctx.text_wrap_cache, text_cache_mem[shape_bytes:])

	init_draw_state(&ctx.draw_state, draw_command_buffer)
}

window_resize :: proc(ctx: ^Context, window_size: base.Vector2i32) {
	ctx.window_size = window_size
}

deinit :: proc(ctx: ^Context) {
	// Deinit text system
	textpkg.deinit_text_system(&ctx.text_system, ctx.persistent_allocator)

	// TODO(Thomas): The elements should probably be statically allocated and provided by the user
	// so this is just temporary while refactoring to LAOTs is being done.
	iter := make_element_iterator(ctx.elements)
	for ref in next_element(&iter) {
		deinit_element_resources(ctx.elements, ref, ctx.persistent_allocator)
	}
	free(ctx.elements, ctx.persistent_allocator)
}

deinit_element_resources :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	persistent_allocator: mem.Allocator,
) {
	elem := get_element_ptr(elements, ref)
	if elem.key == ui_key_null() {
		return
	}

	if elem.name != "" {
		delete(elem.name, persistent_allocator)
	}
}

begin :: proc(ctx: ^Context) {
	// Checked here rather than in end() so callers can use `defer pop_*`
	// in the same scope as begin()/end().
	fmt.assertf(
		small_array.len(ctx.font_stack) == 0,
		"expected font_stack to be empty at the start of the frame, got %v open",
		small_array.len(ctx.font_stack),
	)
	fmt.assertf(
		small_array.len(ctx.text_color_stack) == 0,
		"expected text_color_stack to be empty at the start of the frame, got %v open",
		small_array.len(ctx.text_color_stack),
	)

	// Interaction runs against the tree that was laid out last frame.
	// Widgets see the input from this frame.
	// It is very important that this is the first thing that happens this frame
	// to make sure that memory from the previous frame is valid for this to use.
	if ctx.root_element_ref != NIL_REF {
		process_interaction(ctx)
	}

	clear_hierarchy(ctx.elements)
	ctx.root_element_ref = NIL_REF
	small_array.clear(&ctx.id_stack)

	ctx.frame_idx += 1

	free_frame_alloc_err := free_all(ctx.frame_allocator)
	assert(free_frame_alloc_err == .None)

	reset_epoch_arena_if_needed(&ctx.text_shape_cache)
	reset_epoch_arena_if_needed(&ctx.text_wrap_cache)

	reset_draw_state(&ctx.draw_state, ctx.window_size)

	// Open the root element
	ctx.root_element_ref = open_element(
		ctx,
		ui_key_current_loc(),
		Style{width = f32(ctx.window_size.x), height = f32(ctx.window_size.y)},
		name = "root",
	)
}

end :: proc(ctx: ^Context) {
	// Order of the operations we need to follow:
	// 1. Measure text sizes
	// 2. Measure intrinsic widths
	// 3. Resolve dependent sizes widths
	// 4. Wrap text
	// 5. Measure intrinsic heights
	// 6. Resolve dependent sizes heights
	// 7. Positions
	// 8. Draw commands

	open_count := small_array.len(ctx.element_ref_stack)
	assert(
		open_count != 0,
		"expected the root element to be open at the end of the frame, got 0 open",
	)
	if open_count > 1 {
		top_ref := small_array.get(ctx.element_ref_stack, open_count - 1)
		top_elem := get_element_ptr(ctx.elements, top_ref)
		fmt.assertf(
			false,
			"expected only the root element to be open at the end of the frame, got %v open (top: %q)",
			open_count,
			top_elem.name,
		)
	}

	fmt.assertf(
		small_array.len(ctx.id_stack) == 0,
		"expected the id_stack to be empty at the end of the frame, got %v open",
		small_array.len(ctx.id_stack),
	)

	// Close the root element
	close_element(ctx)
	assert(ctx.current_parent_ref == NIL_REF)

	// Measure text sizes, intrinsic sizes of the text elements
	measure_text_alloc_err := measure_text_sizes(ctx, ctx.root_element_ref)
	assert(measure_text_alloc_err == .None)

	// Measure intrinsic widths
	measure_intrinsic_size_for_axis(ctx.elements, ctx.root_element_ref, .X)

	// Resolve dependent widths
	resolve_dependent_sizes_for_axis(ctx.elements, ctx.root_element_ref, .X)

	// Wrap text
	wrap_text_alloc_err := wrap_text(ctx, ctx.root_element_ref)
	assert(wrap_text_alloc_err == .None)

	// Measure intrinsic heights
	measure_intrinsic_size_for_axis(ctx.elements, ctx.root_element_ref, .Y)

	// Resolve dependent heights
	resolve_dependent_sizes_for_axis(ctx.elements, ctx.root_element_ref, .Y)

	update_layout_geometry(ctx, ctx.root_element_ref)

	draw_all_elements(ctx, ctx.root_element_ref)

	base.clear_input(ctx.interaction.input)

	prune_dead_elements(ctx.elements, ctx.frame_idx, ctx.persistent_allocator)
}

// Prunes dead elements from the pool.
// Temporary (null-key) elements are pruned after the frame they were created in.
// Keyed elements get a 1-frame grace period before being pruned.
prune_dead_elements :: proc(
	elements: ^UI_Elements,
	frame_idx: u64,
	persistent_allocator: mem.Allocator,
) {
	iter := make_element_iterator(elements)
	for ref in next_element(&iter) {
		elem := get_element_ptr(elements, ref)

		is_dead: bool
		if elem.key == ui_key_null() {
			is_dead = elem.last_frame_idx < frame_idx
		} else {
			is_dead = elem.last_frame_idx + 1 < frame_idx
		}

		if is_dead {
			deinit_element_resources(elements, ref, persistent_allocator)
			remove_element(elements, ref)
		}
	}
}
