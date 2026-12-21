package ui

import "core:fmt"
import "core:mem"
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
		container(ctx, {width = 100, height = data.element_height}, name = "resizable_box")
	}

	// --- Frame 1: Initial Render ---
	begin(ctx)
	build_ui(ctx, &data)
	end(ctx)

	// Verify Frame 1
	if count_children(&ctx.elements, ctx.root_element_ref) != 1 {
		testing.fail_now(t, "Frame 1: Element 'resizable_box' not found")
	}
	elem_f1 := get_first_child(ctx.elements, ctx.root_element_ref)
	testing.expect_value(t, get_size(ctx.elements, elem_f1).y, 100)

	// --- Frame 2: Update Configuration ---
	data.element_height = 50

	begin(ctx)
	build_ui(ctx, &data)
	end(ctx)

	// Verify Frame 2
	if count_children(&ctx.elements, ctx.root_element_ref) != 1 {
		testing.fail_now(t, "Frame 2: Element 'resizable_box' not found")
	}
	elem_f2 := get_first_child(ctx.elements, ctx.root_element_ref)
	size_y := get_size(ctx.elements, elem_f2).y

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
		capabilities = Capability_Flags{.Focusable},
	}

	begin(ctx)
	// Element 1 does not set capability flags, gets default_style flags.
	_ = open_element(ctx, ui_key_current_loc(), {}, default_style, name = "element_1")
	close_element(ctx)

	// Element 2 explicitly clears capability flags, overrides default_style.
	_ = open_element(
		ctx,
		ui_key_current_loc(),
		Style{capabilities = Capability_Flags{}},
		default_style,
		name = "element_2",
	)
	close_element(ctx)

	// Element 3 sets its own capability flags, overrides default_style.
	_ = open_element(
		ctx,
		ui_key_current_loc(),
		Style{capabilities = Capability_Flags{.Focusable, .Clickable}},
		default_style,
		name = "element_3",
	)
	close_element(ctx)
	end(ctx)

	if count_children(&ctx.elements, ctx.root_element_ref) != 3 {
		testing.fail_now(t, "expected three elements under root")
	}

	iter := make_child_element_iterator(&ctx.elements, ctx.root_element_ref)
	child_0, ok_0 := next_child_element(&iter)
	child_1, ok_1 := next_child_element(&iter)
	child_2, ok_2 := next_child_element(&iter)
	assert(ok_0 && ok_1 && ok_2)

	check_capability_flags(t, ctx.elements, child_0, {.Focusable})
	check_capability_flags(t, ctx.elements, child_1, Capability_Flags{})
	check_capability_flags(t, ctx.elements, child_2, {.Focusable, .Clickable})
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
	push_text_color(ctx, outer_color)
	// 1: inherits outer stack (note: container avoids text_system font_id bounds check)
	container(ctx, name = "outer")

	push_font(ctx, 5)
	push_text_color(ctx, inner_color)
	// 2: inherits inner stack
	container(ctx, name = "inner")
	// 3: explicit user style overrides inner stack
	container(ctx, {font_id = 9, text_color = override_color}, name = "override")
	pop_text_color(ctx)
	pop_font(ctx)

	// 4: restored to outer stack after pop
	container(ctx, name = "restored")
	pop_text_color(ctx)
	pop_font(ctx)
	end(ctx)

	iter := make_child_element_iterator(&ctx.elements, ctx.root_element_ref)
	c0, _ := next_child_element(&iter)
	c1, _ := next_child_element(&iter)
	c2, _ := next_child_element(&iter)
	c3, _ := next_child_element(&iter)
	c4, _ := next_child_element(&iter)

	testing.expect_value(t, get_config(ctx.elements, c0).layout.font_id, 0)
	testing.expect_value(t, get_config(ctx.elements, c0).text_fill, ctx.theme.text.text_color)

	testing.expect_value(t, get_config(ctx.elements, c1).layout.font_id, 2)
	testing.expect_value(t, get_config(ctx.elements, c1).text_fill, outer_color)

	testing.expect_value(t, get_config(ctx.elements, c2).layout.font_id, 5)
	testing.expect_value(t, get_config(ctx.elements, c2).text_fill, inner_color)

	testing.expect_value(t, get_config(ctx.elements, c3).layout.font_id, 9)
	testing.expect_value(t, get_config(ctx.elements, c3).text_fill, override_color)

	testing.expect_value(t, get_config(ctx.elements, c4).layout.font_id, 2)
	testing.expect_value(t, get_config(ctx.elements, c4).text_fill, outer_color)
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
	container(ctx, {scroll = {.Y}}, name = "scroll_default_clip")
	// 2: explicit clip overrides implied scroll clipping
	container(ctx, {scroll = {.Y}, clip = {.Y}}, name = "scroll_custom_clip")
	// 3: explicit empty Axis_Set{} disables clipping even when scrollable
	container(ctx, {scroll = {.Y}, clip = Axis_Set{}}, name = "scroll_no_clip")
	// 4: clearing capabilities on text must not clear .Text content_flag
	text(ctx, "hello", {capabilities = Capability_Flags{}}, name = "text_cleared_caps")
	end(ctx)

	iter := make_child_element_iterator(&ctx.elements, ctx.root_element_ref)
	c0, _ := next_child_element(&iter)
	c1, _ := next_child_element(&iter)
	c2, _ := next_child_element(&iter)
	c3, _ := next_child_element(&iter)
	c4, _ := next_child_element(&iter)

	testing.expect_value(t, get_config(ctx.elements, c0).scroll, Axis_Set{})
	testing.expect_value(t, get_config(ctx.elements, c0).clip, Axis_Set{})

	testing.expect_value(t, get_config(ctx.elements, c1).scroll, Axis_Set{.Y})
	testing.expect_value(t, get_config(ctx.elements, c1).clip, Axis_Set{.X, .Y})

	testing.expect_value(t, get_config(ctx.elements, c2).scroll, Axis_Set{.Y})
	testing.expect_value(t, get_config(ctx.elements, c2).clip, Axis_Set{.Y})

	testing.expect_value(t, get_config(ctx.elements, c3).scroll, Axis_Set{.Y})
	testing.expect_value(t, get_config(ctx.elements, c3).clip, Axis_Set{})

	testing.expect_value(t, get_config(ctx.elements, c4).content_flags, Content_Flags{.Text})
	testing.expect_value(t, get_config(ctx.elements, c4).capability_flags, Capability_Flags{})
}

@(test)
test_style_unions_and_partial_align_override :: proc(t: ^testing.T) {
	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	defaults := Style {
		width      = 100,
		padding    = 10,
		radius     = 8,
		text_align = {.Center, .Center},
	}

	begin(ctx)
	// 0: empty user style inherits all defaults
	_ = open_element(ctx, ui_key_current_loc(), {}, defaults, name = "inherit_defaults")
	close_element(ctx)

	// 1: explicit 0 overrides non-zero defaults, xy maps (h, v) -> (l/r, t/b), partial align keeps y
	_ = open_element(
		ctx,
		ui_key_current_loc(),
		{width = 0, padding = xy(12, 6), radius = 0, text_align = {x = .Left}},
		defaults,
		name = "override_defaults",
	)
	close_element(ctx)
	end(ctx)

	iter := make_child_element_iterator(&ctx.elements, ctx.root_element_ref)
	c0, _ := next_child_element(&iter)
	c1, _ := next_child_element(&iter)

	cfg0 := get_config(ctx.elements, c0)
	testing.expect_value(t, cfg0.layout.sizing[base.Axis2.X], fixed(100))
	testing.expect_value(t, cfg0.layout.padding, Padding{10, 10, 10, 10})
	testing.expect_value(t, cfg0.layout.border_radius, base.Vec4{8, 8, 8, 8})
	testing.expect_value(t, cfg0.layout.text_alignment_x, base.Alignment_X.Center)
	testing.expect_value(t, cfg0.layout.text_alignment_y, base.Alignment_Y.Center)

	cfg1 := get_config(ctx.elements, c1)
	testing.expect_value(t, cfg1.layout.sizing[base.Axis2.X], fixed(0))
	testing.expect_value(
		t,
		cfg1.layout.padding,
		Padding{top = 6, right = 12, bottom = 6, left = 12},
	)
	testing.expect_value(t, cfg1.layout.border_radius, base.Vec4{0, 0, 0, 0})
	testing.expect_value(t, cfg1.layout.text_alignment_x, base.Alignment_X.Left)
	testing.expect_value(t, cfg1.layout.text_alignment_y, base.Alignment_Y.Center)
}

@(private = "file")
Cache_Expect :: enum {
	Hit,
	Miss,
	Reset,
}

@(private = "file")
Text_Cache_Frame :: struct {
	content:       string,
	style:         Style,
	expected_size: base.Vec2,
	shape:         Cache_Expect,
	wrap:          Cache_Expect,
}

@(private = "file")
expect_cache_state :: proc(
	t: ^testing.T,
	label: string,
	frame_idx: int,
	prev_epoch: u64,
	prev_offset: int,
	cache: Epoch_Arena,
	expected: Cache_Expect,
	loc := #caller_location,
) {
	switch expected {
	case .Hit:
		testing.expectf(
			t,
			cache.epoch == prev_epoch && cache.arena.offset == prev_offset,
			"frame %d %s: expected Hit (epoch=%d, offset=%d), got (epoch=%d, offset=%d)",
			frame_idx,
			label,
			prev_epoch,
			prev_offset,
			cache.epoch,
			cache.arena.offset,
			loc = loc,
		)
	case .Miss:
		testing.expectf(
			t,
			cache.epoch == prev_epoch && cache.arena.offset > prev_offset,
			"frame %d %s: expected Miss (epoch=%d, offset>%d), got (epoch=%d, offset=%d)",
			frame_idx,
			label,
			prev_epoch,
			prev_offset,
			cache.epoch,
			cache.arena.offset,
			loc = loc,
		)
	case .Reset:
		testing.expectf(
			t,
			cache.epoch == prev_epoch + 1 && cache.arena.offset > 0,
			"frame %d %s: expected Reset (epoch=%d, offset>0), got (epoch=%d, offset=%d)",
			frame_idx,
			label,
			prev_epoch + 1,
			cache.epoch,
			cache.arena.offset,
			loc = loc,
		)
	}
}

// Runs a sequence of frames rendering a single persistent text element and checks its
// laid-out size alongside Stage 1 (shape) and Stage 2 (wrap) cache hits, misses, and resets.
@(private = "file")
check_text_cache :: proc(
	t: ^testing.T,
	frames: []Text_Cache_Frame,
	text_cache_size := 80 * mem.Kilobyte,
	loc := #caller_location,
) {
	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE, text_cache_size)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	for frame, i in frames {
		prev_shape_epoch := ctx.text_shape_cache.epoch
		prev_shape_offset := ctx.text_shape_cache.arena.offset
		prev_wrap_epoch := ctx.text_wrap_cache.epoch
		prev_wrap_offset := ctx.text_wrap_cache.arena.offset

		begin(ctx)
		text(ctx, frame.content, frame.style, name = "item")
		end(ctx)

		child := get_first_child(ctx.elements, ctx.root_element_ref)
		actual_size := get_size(ctx.elements, child)
		testing.expectf(
			t,
			actual_size == frame.expected_size,
			"frame %d (%q): expected size %v, got %v",
			i,
			frame.content,
			frame.expected_size,
			actual_size,
			loc = loc,
		)

		expect_cache_state(
			t,
			"shape",
			i,
			prev_shape_epoch,
			prev_shape_offset,
			ctx.text_shape_cache,
			frame.shape,
			loc = loc,
		)
		expect_cache_state(
			t,
			"wrap",
			i,
			prev_wrap_epoch,
			prev_wrap_offset,
			ctx.text_wrap_cache,
			frame.wrap,
			loc = loc,
		)
	}
}

@(test)
test_text_cache_hits_and_invalidations :: proc(t: ^testing.T) {
	// Steady-state hit, narrower resize re-wrapping without re-shaping, and text edit.
	check_text_cache(
		t,
		{
			{"one two three", {width = 100, text_wrap = .Wrap}, {100, 20}, .Miss, .Miss},
			{"one two three", {width = 100, text_wrap = .Wrap}, {100, 20}, .Hit, .Hit},
			{"one two three", {width = 50, text_wrap = .Wrap}, {50, 30}, .Hit, .Miss},
			{"hi", {width = 50, text_wrap = .Wrap}, {50, 10}, .Miss, .Miss},
		},
	)

	// Padding change updates element size while reusing both shape and wrap caches.
	check_text_cache(
		t,
		{
			{"hello", {padding = 0}, {50, 10}, .Miss, .Miss},
			{"hello", {padding = 10}, {70, 30}, .Hit, .Hit},
		},
	)
}

@(test)
test_text_cache_epoch_reset_and_recovery :: proc(t: ^testing.T) {
	// 2560 B splits 80/20 into 2048 B shape (reset >= 1024 B) and 512 B wrap (reset >= 256 B).
	check_text_cache(
		t,
		{
			// Wrap churn crosses 256 B and triggers wrap-only reset while shape stays cached.
			{"one two three", {width = 100, text_wrap = .Wrap}, {100, 20}, .Miss, .Miss},
			{"one two three", {width = 50, text_wrap = .Wrap}, {50, 30}, .Hit, .Miss},
			{"one two three", {width = 100, text_wrap = .Wrap}, {100, 20}, .Hit, .Miss},
			{"one two three", {width = 50, text_wrap = .Wrap}, {50, 30}, .Hit, .Reset},
			// Text changes cross 1024 B and trigger shape reset + clean recovery.
			{"alpha beta gamma", {width = 100, text_wrap = .Wrap}, {100, 20}, .Miss, .Miss},
			{"short", {width = 100, text_wrap = .Wrap}, {100, 10}, .Reset, .Miss},
		},
		text_cache_size = 2560,
	)
}

@(test)
test_zero_heap_allocations_during_frames :: proc(t: ^testing.T) {
	test_env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(test_env)
	ctx := &test_env.ctx

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)

	{
		context.allocator = mem.tracking_allocator(&track)
		for frame in 0 ..< 4 {
			begin(ctx)
			begin_container(ctx, {direction = .Column}, name = "panel")
			push_id(ctx, frame)
			text(ctx, "hello world", {width = 80, text_wrap = .Wrap}, name = "dynamic_text")
			button(ctx, "click", name = "dynamic_btn")
			pop_id(ctx)
			spacer(ctx, name = "gap")
			end_container(ctx)
			end(ctx)
		}
	}

	testing.expect_value(t, track.total_allocation_count, i64(0))
}

@(test)
test_large_element_count_and_grow_layout :: proc(t: ^testing.T) {
	ITEM_COUNT :: 1500
	env := setup_test_environment(
		{3000, 100},
		max_elements = 2000,
		draw_command_cap = 4096,
	)
	defer cleanup_test_environment(env)
	ctx := &env.ctx

	begin(ctx)
	begin_container(ctx, {width = 3000, height = 100, direction = .Row}, id = "row")
	for i in 0 ..< ITEM_COUNT {
		push_id(ctx, i)
		container(ctx, {width = grow(), height = 50, bg = base.fill_color(200, 200, 200)})
		pop_id(ctx)
	}
	end_container(ctx)
	end(ctx)

	row_ref, found := get_element_by_key(ctx, ui_key_from_string("row"))
	testing.expect(t, found)
	testing.expect_value(t, count_children(&ctx.elements, row_ref), ITEM_COUNT)

	// Each of the 1500 Grow children should share 3000px equally (2px each).
	first_item := get_first_child(ctx.elements, row_ref)
	testing.expect(t, base.approx_equal(get_size(ctx.elements, first_item).x, 2.0, EPSILON))
	testing.expect_value(t, len(draw_commands(ctx)), ITEM_COUNT)
}
