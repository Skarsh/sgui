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

	default_style := Style {
		capability_flags = Capability_Flags{.Focusable},
	}

	begin(ctx)
	// Element 1 does not set capability flags, gets default_style flags.
	_ = open_element(ctx, ui_key_current_loc(), {}, default_style, name = "element_1")
	close_element(ctx)

	// Element 2 explicitly clears capability flags, overrides default_style.
	_ = open_element(
		ctx,
		ui_key_current_loc(),
		Style{capability_flags = Capability_Flags{}},
		default_style,
		name = "element_2",
	)
	close_element(ctx)

	// Element 3 sets its own capability flags, overrides default_style.
	_ = open_element(
		ctx,
		ui_key_current_loc(),
		Style{capability_flags = Capability_Flags{.Focusable, .Clickable}},
		default_style,
		name = "element_3",
	)
	close_element(ctx)
	end(ctx)

	if count_children(ctx.elements, ctx.root_element_ref) != 3 {
		testing.fail_now(t, "expected three elements under root")
	}

	iter := make_child_element_iterator(ctx.elements, ctx.root_element_ref)
	child_0, ok_0 := next_child_element(&iter)
	child_1, ok_1 := next_child_element(&iter)
	child_2, ok_2 := next_child_element(&iter)
	assert(ok_0 && ok_1 && ok_2)

	check_capability_flags(t, ctx.elements^, child_0, {.Focusable})
	check_capability_flags(t, ctx.elements^, child_1, Capability_Flags{})
	check_capability_flags(t, ctx.elements^, child_2, {.Focusable, .Clickable})
}

@(test)
test_typography_stacks_inheritance_and_override :: proc(t: ^testing.T) {
	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	outer_color := base.fill_color(100, 150, 200)
	inner_color := base.fill_color(200, 100, 50)
	override_color := base.fill_color(10, 20, 30)

	begin(ctx)
	// 0: no stack, falls back to widget default text_fill and font_id 0
	text(ctx, "default", name = "default_text")

	push_font(ctx, 2)
	push_text_fill(ctx, outer_color)
	// 1: inherits outer stack (note: container avoids text_system font_id bounds check)
	container(ctx, name = "outer")

	push_font(ctx, 5)
	push_text_fill(ctx, inner_color)
	// 2: inherits inner stack
	container(ctx, name = "inner")
	// 3: explicit user style overrides inner stack
	container(ctx, Style{font_id = 9, text_fill = override_color}, name = "override")
	pop_text_fill(ctx)
	pop_font(ctx)

	// 4: restored to outer stack after pop
	container(ctx, name = "restored")
	pop_text_fill(ctx)
	pop_font(ctx)
	end(ctx)

	iter := make_child_element_iterator(ctx.elements, ctx.root_element_ref)
	c0, _ := next_child_element(&iter)
	c1, _ := next_child_element(&iter)
	c2, _ := next_child_element(&iter)
	c3, _ := next_child_element(&iter)
	c4, _ := next_child_element(&iter)

	testing.expect_value(t, get_config(ctx.elements^, c0).layout.font_id, 0)
	testing.expect_value(t, get_config(ctx.elements^, c0).text_fill, ctx.theme.text.text_fill)

	testing.expect_value(t, get_config(ctx.elements^, c1).layout.font_id, 2)
	testing.expect_value(t, get_config(ctx.elements^, c1).text_fill, outer_color)

	testing.expect_value(t, get_config(ctx.elements^, c2).layout.font_id, 5)
	testing.expect_value(t, get_config(ctx.elements^, c2).text_fill, inner_color)

	testing.expect_value(t, get_config(ctx.elements^, c3).layout.font_id, 9)
	testing.expect_value(t, get_config(ctx.elements^, c3).text_fill, override_color)

	testing.expect_value(t, get_config(ctx.elements^, c4).layout.font_id, 2)
	testing.expect_value(t, get_config(ctx.elements^, c4).text_fill, outer_color)
}

@(test)
test_scroll_implies_clip_and_allows_override :: proc(t: ^testing.T) {
	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	begin(ctx)
	// 0: plain container — no scroll, no clip
	container(ctx, name = "plain")
	// 1: scroll = {.Y} implies clip = {.X, .Y}
	container(ctx, Style{scroll = {.Y}}, name = "scroll_default_clip")
	// 2: explicit clip overrides implied scroll clipping
	container(ctx, Style{scroll = {.Y}, clip = {.Y}}, name = "scroll_custom_clip")
	// 3: explicit empty Axis_Set{} disables clipping even when scrollable
	container(ctx, Style{scroll = {.Y}, clip = Axis_Set{}}, name = "scroll_no_clip")
	// 4: clearing capability_flags on text must not clear .Text content_flag
	text(ctx, "hello", Style{capability_flags = Capability_Flags{}}, name = "text_cleared_caps")
	end(ctx)

	iter := make_child_element_iterator(ctx.elements, ctx.root_element_ref)
	c0, _ := next_child_element(&iter)
	c1, _ := next_child_element(&iter)
	c2, _ := next_child_element(&iter)
	c3, _ := next_child_element(&iter)
	c4, _ := next_child_element(&iter)

	testing.expect_value(t, get_config(ctx.elements^, c0).scroll, Axis_Set{})
	testing.expect_value(t, get_config(ctx.elements^, c0).clip, Axis_Set{})

	testing.expect_value(t, get_config(ctx.elements^, c1).scroll, Axis_Set{.Y})
	testing.expect_value(t, get_config(ctx.elements^, c1).clip, Axis_Set{.X, .Y})

	testing.expect_value(t, get_config(ctx.elements^, c2).scroll, Axis_Set{.Y})
	testing.expect_value(t, get_config(ctx.elements^, c2).clip, Axis_Set{.Y})

	testing.expect_value(t, get_config(ctx.elements^, c3).scroll, Axis_Set{.Y})
	testing.expect_value(t, get_config(ctx.elements^, c3).clip, Axis_Set{})

	testing.expect_value(t, get_config(ctx.elements^, c4).content_flags, Content_Flags{.Text})
	testing.expect_value(t, get_config(ctx.elements^, c4).capability_flags, Capability_Flags{})
}
