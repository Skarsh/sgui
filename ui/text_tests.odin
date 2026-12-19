package ui

import "core:testing"

import base "../base"


@(test)
test_fit_element_with_multiple_rows_of_text_and_pure_grow_sizing_elements :: proc(t: ^testing.T) {
	// A grow element inside a Fit row only takes the space that row has to give.
	check_layout(
		t,
		Element_Spec {
			name = "main",
			style = {width = fit(), height = fit(), padding = 10, gap = 5, direction = .Column},
			children = {
				{
					name = "row_1",
					style = {padding = 5, gap = 2},
					children = {
						{name = "text_1", text = "AAAA"},
						{name = "grow_1", style = {width = grow(), height = grow()}},
					},
				},
				{
					name = "row_2",
					style = {padding = 5, gap = 2},
					children = {
						{name = "text_2", text = "AA"},
						{name = "grow_2", style = {width = grow(), height = grow()}},
					},
				},
			},
		},
		Expected_Element {
			name = "main",
			pos = {0, 0},
			size = {72, 65},
			children = {
				{
					name = "row_1",
					pos = {10, 10},
					size = {52, 20},
					children = {
						{name = "text_1", pos = {15, 15}, size = {40, 10}},
						{name = "grow_1", pos = {57, 15}, size = {0, 10}},
					},
				},
				{
					name = "row_2",
					pos = {10, 35},
					size = {32, 20},
					children = {
						{name = "text_2", pos = {15, 40}, size = {20, 10}},
						{name = "grow_2", pos = {37, 40}, size = {0, 10}},
					},
				},
			},
		},
	)
}

// TODO(Thomas): Add other tests where we overflow the max sizing within and outside
// of a fit sizing container.
// TODO(Thomas): The tests below that use a text_fit_wrapper container do so to
// make sure the element doesn't have to deal with the root's fixed size. I'm not
// sure if that's exactly what we want.

@(test)
test_basic_text_element_sizing :: proc(t: ^testing.T) {
	// A grow text sizes to its own text when min and max do not bind.
	check_layout(
		t,
		Element_Spec {
			name = "text_fit_wrapper",
			style = {width = fit(), height = fit()},
			children = {
				{
					name = "text",
					text = "012345",
					style = {width = grow(0, min = 50, max = 100), height = grow(0)},
				},
			},
		},
		Expected_Element {
			name = "text_fit_wrapper",
			pos = {0, 0},
			size = {60, 10},
			children = {{name = "text", pos = {0, 0}, size = {60, 10}}},
		},
	)
}


@(test)
test_text_element_sizing_with_newlines :: proc(t: ^testing.T) {
	// A newline splits text into rows and the width is the widest row.
	check_layout(
		t,
		Element_Spec {
			name = "text_fit_wrapper",
			style = {width = fit(), height = fit()},
			children = {{name = "text", text = "One\nTwo"}},
		},
		Expected_Element {
			name = "text_fit_wrapper",
			pos = {0, 0},
			size = {30, 20},
			children = {{name = "text", pos = {0, 0}, size = {30, 20}}},
		},
	)
}


@(test)
test_text_element_sizing_with_whitespace_overflowing_with_padding_and_text_wrapping :: proc(
	t: ^testing.T,
) {
	// Text wraps to fit the width its parent leaves after padding.
	check_layout(
		t,
		Element_Spec {
			name = "container",
			style = {width = 60, height = fit(), padding = 10},
			children = {{name = "text", text = "Button 1", style = {text_wrap = .Wrap}}},
		},
		Expected_Element {
			name = "container",
			pos = {0, 0},
			size = {60, 40},
			children = {{name = "text", pos = {10, 10}, size = {40, 20}}},
		},
	)
}

@(test)
test_basic_text_element_underflow_sizing :: proc(t: ^testing.T) {
	// A min clamps a grow text up when its own text is smaller.
	check_layout(
		t,
		Element_Spec {
			name = "text_fit_wrapper",
			style = {width = fit(), height = fit()},
			children = {
				{
					name = "text",
					text = "01",
					style = {width = grow(0, min = 50), height = grow(0, min = 20)},
				},
			},
		},
		Expected_Element {
			name = "text_fit_wrapper",
			pos = {0, 0},
			size = {50, 20},
			children = {{name = "text", pos = {0, 0}, size = {50, 20}}},
		},
	)
}


@(test)
test_iterated_texts_layout :: proc(t: ^testing.T) {
	// A Fit parent sums the widths of its text children.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {width = fit(), height = fit()},
			children = {
				{name = "One", text = "One"},
				{name = "Two", text = "Two"},
				{name = "Three", text = "Three"},
				{name = "Four", text = "Four"},
				{name = "Five", text = "Five"},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {190, 10},
			children = {
				{name = "One", pos = {0, 0}, size = {30, 10}},
				{name = "Two", pos = {30, 0}, size = {30, 10}},
				{name = "Three", pos = {60, 0}, size = {50, 10}},
				{name = "Four", pos = {110, 0}, size = {40, 10}},
				{name = "Five", pos = {150, 0}, size = {40, 10}},
			},
		},
	)
}

@(test)
test_text_overflows_parent_when_wrap_mode_none :: proc(t: ^testing.T) {
	// Wrap mode .None keeps the full text width and overflows the parent.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {width = 4 * MOCK_CHAR_WIDTH, height = MOCK_LINE_HEIGHT},
			children = {{name = "text", text = "12345", style = {text_wrap = .None}}},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {40, 10},
			children = {{name = "text", pos = {0, 0}, size = {50, 10}}},
		},
	)
}

@(private = "file")
check_text_rows_x :: proc(
	t: ^testing.T,
	spec: Element_Spec,
	expected_xs: []f32,
	loc := #caller_location,
) {
	env := setup_test_environment(DEFAULT_TESTING_WINDOW_SIZE)
	defer cleanup_test_environment(env)

	begin(&env.ctx)
	build_spec(&env.ctx, spec)
	end(&env.ctx)

	actual_xs: [16]f32
	count := 0
	for cmd in draw_commands(&env.ctx) {
		if text_cmd, ok := cmd.command.(Command_Text); ok {
			assert(count < len(actual_xs))
			actual_xs[count] = text_cmd.x
			count += 1
		}
	}

	if testing.expectf(
		t,
		count == len(expected_xs),
		"expected %d text draw commands, got %d",
		len(expected_xs),
		count,
		loc = loc,
	) {
		for expected_x, i in expected_xs {
			testing.expectf(
				t,
				base.approx_equal(actual_xs[i], expected_x, EPSILON),
				"row %d: expected draw x %v, got %v",
				i,
				expected_x,
				actual_xs[i],
				loc = loc,
			)
		}
	}
}

@(test)
test_fixed_text_wraps_to_own_width_inside_narrower_parent :: proc(t: ^testing.T) {
	// A Fixed text element wraps to its own width rather than a narrower parent
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {width = 40, height = fit()},
			children = {
				{
					name = "text",
					text = "aa bb cc",
					style = {width = 100, padding = 10, text_wrap = .Wrap},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {40, 30},
			children = {{name = "text", pos = {0, 0}, size = {100, 30}}},
		},
	)
}

@(test)
test_fit_text_with_min_wraps_to_min_width_inside_narrower_parent :: proc(t: ^testing.T) {
	// A Fit text element clamped to its min width wraps to that min width, not the parent's.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {width = 40, height = fit()},
			children = {
				{
					name = "text",
					text = "aa bb cc",
					style = {width = fit(min = 100), padding = 10, text_wrap = .Wrap},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {40, 30},
			children = {{name = "text", pos = {0, 0}, size = {100, 30}}},
		},
	)
}

@(test)
test_fit_text_accounts_for_horizontal_margin_when_wrapping :: proc(t: ^testing.T) {
	// A Fit text element shrinks to parent available width minus its horizontal margin.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {width = 80, height = fit()},
			children = {
				{
					name = "text",
					text = "aaaa bbbb",
					style = {margin = xy(15, 0), text_wrap = .Wrap},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {80, 20},
			children = {{name = "text", pos = {15, 0}, size = {50, 20}}},
		},
	)
}
@(test)
test_fit_text_wrap_width_clamps_to_zero_when_inset_exceeds_parent :: proc(t: ^testing.T) {
	// When horizontal inset (60) exceeds parent width (40), content_box clamps wrap_width to 0
	// rather than negative, so right-aligned 10px glyphs draw at inset.left - 10 = 20.
	check_text_rows_x(
		t,
		Element_Spec {
			name = "parent",
			style = {width = 40, height = fit()},
			children = {
				{
					name = "text",
					text = "ab",
					style = {
						width = fit(),
						padding = xy(30, 0),
						text_align = {x = .Right},
						text_wrap = .Wrap,
					},
				},
			},
		},
		{20, 20},
	)
}
