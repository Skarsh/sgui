package ui

import "core:container/small_array"
import "core:fmt"
import "core:mem"

import "../base"
import textpkg "../text"

ELEMENT_STACK_SIZE :: 64
STYLE_STACK_SIZE :: 64
ID_STACK_SIZE :: 64

Color_Type :: enum u32 {
	Text,
	Selection_BG,
	Window_BG,
	Hot,
	Active,
	Base,
	Click,
}

Color_Style :: [Color_Type]base.Color

Context :: struct {
	persistent_allocator: mem.Allocator,
	frame_allocator:      mem.Allocator,
	// Style stack for cascading styles. Use push_style/pop_style.
	style_stack:          small_array.Small_Array(STYLE_STACK_SIZE, Style),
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
	window_size:          [2]i32,
	elements:             ^UI_Elements,
	current_parent_ref:   UI_Element_Ref,
	root_element_ref:     UI_Element_Ref,
	element_ref_stack:    small_array.Small_Array(ELEMENT_STACK_SIZE, UI_Element_Ref),
}

Capability :: enum {
	Background,
	Text,
	Image,
	Shape,
	Active_Animation,
	Hot_Animation,
	Click_Animation,
	Clickable,
	Focusable,
	Selectable,
	Scrollable_X,
	Scrollable_Y,
}

Capability_Flags :: bit_set[Capability]

default_color_style := Color_Style {
	.Text         = {230, 230, 230, 255},
	.Selection_BG = {90, 90, 90, 255},
	.Window_BG    = {50, 50, 50, 255},
	.Hot          = {95, 95, 95, 255},
	.Active       = {115, 115, 115, 255},
	.Base         = {30, 30, 30, 255},
	.Click        = {200, 200, 200, 255},
}

init :: proc(
	ctx: ^Context,
	input: ^base.Input,
	text_measurement: ^textpkg.Text_Measurement,
	persistent_allocator: mem.Allocator,
	frame_allocator: mem.Allocator,
	draw_command_buffer: []Draw_Command,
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

	init_draw_state(&ctx.draw_state, draw_command_buffer)
}

window_resize :: proc(ctx: ^Context, window_size: base.Vector2i32) {
	ctx.window_size = window_size
}

deinit :: proc(ctx: ^Context) {
	// Deinit text system
	textpkg.deinit_text_system(&ctx.text_system)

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

	textpkg.deinit_text_layout(&elem.text_layout_cache_entry.layout, persistent_allocator)
	textpkg.deinit_text_state(&elem.text_state)
}

begin :: proc(ctx: ^Context) {
	// Checked here rather than in end() so callers can use `defer pop_style(ctx)`
	// in the same scope as begin()/end().
	fmt.assertf(
		small_array.len(ctx.style_stack) == 0,
		"expected style_stack to be empty at the start of the frame, got %v open",
		small_array.len(ctx.style_stack),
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

	reset_interaction(&ctx.interaction)
	reset_draw_state(&ctx.draw_state, ctx.window_size)

	// Open the root element
	root_element_ref := open_element(
		ctx,
		ui_key_current_loc(),
		Style {
			sizing_x = sizing_fixed(f32(ctx.window_size.x)),
			sizing_y = sizing_fixed(f32(ctx.window_size.y)),
			background_fill = base.fill_color(128, 128, 128),
		},
		name = "root",
	)

	// NOTE(Thomas): Root element size needs to be updated every frame, meaning not cached like other elements.
	// TODO(Thomas): We can maybe remove this special case by making the root be a NULL key type element, like a spacer.
	if root_element_ref != NIL_REF {
		get_element_ptr(ctx.elements, root_element_ref).size = {
			f32(ctx.window_size.x),
			f32(ctx.window_size.y),
		}
	}

	ctx.root_element_ref = root_element_ref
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

	// TODO(Thomas): Properly Log the name of the element that is not closed.
	if small_array.len(ctx.element_ref_stack) != 1 {
		panic(
			fmt.tprintf(
				"expected only the root element to be open at the end of the frame, got %v open",
				small_array.len(ctx.element_ref_stack),
			),
		)
	}

	if small_array.len(ctx.id_stack) != 0 {
		panic(
			fmt.tprintf(
				"expected the id_stack to be empty at the end of the frame, got %v open",
				small_array.len(ctx.id_stack),
			),
		)
	}

	// Close the root element
	close_element(ctx)
	assert(ctx.current_parent_ref == NIL_REF)

	// Measure text sizes, intrinsic sizes of the text elements
	measure_text_sizes(ctx, ctx.root_element_ref)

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
