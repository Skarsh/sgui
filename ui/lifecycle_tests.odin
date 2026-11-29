package ui

import "core:fmt"
import "core:testing"

import base "../base"

// Tests in this file focus on the UI Context lifecycle, some of which are:
// * Frame-to-frame persistence (Caching)

@(test)
test_get_element_by_key_for_missing_key :: proc(t: ^testing.T) {
	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	_, ok := get_element_by_key(ctx, UI_Key{hash = hash_string("never_built")})
	testing.expect(t, !ok)
}

@(test)
test_fixed_sizing_updates_cached_element :: proc(t: ^testing.T) {
	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	Test_Data :: struct {
		element_height: f32,
	}

	data := Test_Data {
		element_height = 100,
	}

	build_ui :: proc(ctx: ^Context, data: ^Test_Data) {
		container(
			ctx,
			Style{sizing_x = sizing_fixed(100), sizing_y = sizing_fixed(data.element_height)},
			name = "resizable_box",
		)
	}

	// --- Frame 1: Initial Render ---
	begin(ctx)
	build_ui(ctx, &data)
	end(ctx)

	// Verify Frame 1
	if count_children(ctx.elements, ctx.root_element_ref) != 1 {
		testing.fail_now(t, "Frame 1: Element 'resizable_box' not found")
	}
	elem_f1 := get_first_child(ctx.elements^, ctx.root_element_ref)
	testing.expect_value(t, get_size(ctx.elements^, elem_f1).y, 100)

	// --- Frame 2: Update Configuration ---
	data.element_height = 50

	begin(ctx)
	build_ui(ctx, &data)
	end(ctx)

	// Verify Frame 2
	if count_children(ctx.elements, ctx.root_element_ref) != 1 {
		testing.fail_now(t, "Frame 2: Element 'resizable_box' not found")
	}
	elem_f2 := get_first_child(ctx.elements^, ctx.root_element_ref)
	size_y := get_size(ctx.elements^, elem_f2).y

	if !base.approx_equal(size_y, 50, EPSILON) {
		testing.fail_now(
			t,
			fmt.tprintf(
				"Cache invalidation failed. Expected size 50, got %v.\n" +
				"The cached element retained its old Fixed size despite new config.",
				size_y,
			),
		)
	}

}

@(private)
check_capability_flags :: proc(
	t: ^testing.T,
	elements: UI_Elements,
	ref: UI_Element_Ref,
	expected: Capability_Flags,
	loc := #caller_location,
) {
	flags := get_config(elements, ref).capability_flags
	testing.expectf(
		t,
		flags == expected,
		"%q: expected capabilities %v, got %v",
		get_name(elements, ref),
		expected,
		flags,
		loc = loc,
	)
}

@(test)
test_capabilities :: proc(t: ^testing.T) {

	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	build_ui :: proc(ctx: ^Context) {
		push_style(ctx, Style{capability_flags = Capability_Flags{.Background}})
		defer pop_style(ctx)

		// Element 1 does not set any capability flags itself, should "inherit" the
		// one from the style stack.
		container(ctx, name = "element_1")

		// Element 2 does not have any capability flags, should override what comes
		// from the style stack
		container(ctx, Style{capability_flags = Capability_Flags{}}, name = "element_2")

		// Element 3 is a superset of the capabilities on the style stack
		container(
			ctx,
			Style{capability_flags = Capability_Flags{.Background, .Clickable}},
			name = "element_3",
		)
	}

	begin(ctx)
	build_ui(ctx)
	end(ctx)

	if count_children(ctx.elements, ctx.root_element_ref) != 3 {
		testing.fail_now(t, "expected three elements under root")
	}

	iter := make_child_element_iterator(ctx.elements, ctx.root_element_ref)
	child_0, ok_0 := next_child_element(&iter)
	child_1, ok_1 := next_child_element(&iter)
	child_2, ok_2 := next_child_element(&iter)
	assert(ok_0 && ok_1 && ok_2)

	check_capability_flags(t, ctx.elements^, child_0, {.Background})
	check_capability_flags(t, ctx.elements^, child_1, Capability_Flags{})
	check_capability_flags(t, ctx.elements^, child_2, {.Background, .Clickable})

}
