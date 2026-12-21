package ui

import "core:mem"
import "core:mem/virtual"
import "core:testing"

import base "../base"
import textpkg "../text"

// TODO(Thomas): Update with the allocators that the library uses, e.g. if we settle on
// Pool_Allocator etc.
Test_Environment :: struct {
	ctx:                   Context,
	input:                 base.Input,
	text_measurement:      textpkg.Text_Measurement,
	frame_arena:           virtual.Arena,
	frame_arena_allocator: mem.Allocator,
	elements_mem:          []u8,
	draw_command_buffer:   []Draw_Command,
	text_cache_mem:        []u8,
}

setup_test_environment :: proc(
	window_size: [2]i32,
	text_cache_size := 80 * mem.Kilobyte,
	max_elements := 256,
	draw_command_cap := 1024,
) -> ^Test_Environment {
	env := new(Test_Environment)

	// Text measurement
	env.text_measurement = textpkg.mock_text_measurement

	// Setup arenas and allocators
	env.frame_arena = virtual.Arena{}
	frame_arena_alloc_err := virtual.arena_init_static(&env.frame_arena)
	assert(frame_arena_alloc_err == .None)
	env.frame_arena_allocator = virtual.arena_allocator(&env.frame_arena)

	env.elements_mem = make([]u8, elements_memory_size(max_elements), context.allocator)
	env.draw_command_buffer = make([]Draw_Command, draw_command_cap, context.allocator)
	env.text_cache_mem = make([]u8, text_cache_size, context.allocator)

	init(
		&env.ctx,
		&env.input,
		&env.text_measurement,
		env.frame_arena_allocator,
		env.elements_mem,
		env.draw_command_buffer,
		env.text_cache_mem,
		window_size,
		{{"", 0, nil}},
	)

	return env
}

cleanup_test_environment :: proc(env: ^Test_Environment) {
	virtual.arena_destroy(&env.frame_arena)
	delete(env.elements_mem)
	delete(env.draw_command_buffer)
	delete(env.text_cache_mem)
	free(env)
}

Element_Spec :: struct {
	style:    Style,
	text:     string,
	children: []Element_Spec,
	name:     string,
}

Expected_Element :: struct {
	pos:      base.Vec2,
	size:     base.Vec2,
	children: []Expected_Element,
	name:     string,
}

DEFAULT_TESTING_WINDOW_SIZE :: [2]i32{480, 360}

MOCK_CHAR_WIDTH :: 10
MOCK_LINE_HEIGHT :: 10

count_children :: proc(elements: ^UI_Elements, parent_ref: UI_Element_Ref) -> int {
	count := 0
	iter := make_child_element_iterator(elements, parent_ref)
	for _ in next_child_element(&iter) {
		count += 1
	}
	return count
}

check_layout :: proc(
	t: ^testing.T,
	spec: Element_Spec,
	expected: Expected_Element,
	window_size := DEFAULT_TESTING_WINDOW_SIZE,
	loc := #caller_location,
) {
	env := setup_test_environment(window_size)
	defer cleanup_test_environment(env)

	begin(&env.ctx)
	build_spec(&env.ctx, spec)
	end(&env.ctx)

	child_count := count_children(&env.ctx.elements, env.ctx.root_element_ref)
	if testing.expectf(
		t,
		child_count == 1,
		"expected a single top-level element under root, got %d",
		child_count,
		loc = loc,
	) {
		first_child := get_first_child(env.ctx.elements, env.ctx.root_element_ref)
		expect_layout(t, &env.ctx.elements, first_child, expected, loc = loc)
	}
}

build_spec :: proc(ctx: ^Context, spec: Element_Spec, loc := #caller_location) {
	if spec.text != "" {
		text(ctx, spec.text, spec.style, name = spec.name, loc = loc)
	} else {
		begin_container(ctx, spec.style, name = spec.name, loc = loc)
		for child, i in spec.children {
			push_id(ctx, i)
			build_spec(ctx, child)
			pop_id(ctx)
		}
		end_container(ctx)
	}
}

expect_layout :: proc(
	t: ^testing.T,
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	expected: Expected_Element,
	epsilon: f32 = EPSILON,
	loc := #caller_location,
) {
	pos := get_position(elements^, ref)
	size := get_size(elements^, ref)

	// Testing position
	testing.expectf(
		t,
		base.approx_equal_vec2(pos, expected.pos, epsilon),
		"element '%s': expected position %v, got %v",
		expected.name,
		expected.pos,
		pos,
		loc = loc,
	)

	// Testing size
	testing.expectf(
		t,
		base.approx_equal_vec2(size, expected.size, epsilon),
		"element '%s': expected size %v, got %v",
		expected.name,
		expected.size,
		size,
		loc = loc,
	)

	// Testing children count
	child_count := count_children(elements, ref)
	if testing.expectf(
		t,
		child_count == len(expected.children),
		"element '%s': expected %d children, got %d",
		expected.name,
		len(expected.children),
		child_count,
		loc = loc,
	) {
		// Testing children layout
		iter := make_child_element_iterator(elements, ref)
		for expected_child in expected.children {
			child_ref, ok := next_child_element(&iter)
			assert(ok)
			expect_layout(t, elements, child_ref, expected_child, epsilon, loc)
		}
	}
}
