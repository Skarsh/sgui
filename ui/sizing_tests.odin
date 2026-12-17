package ui

import "core:math"
import "core:testing"

import base "../base"

@(test)
test_fit_container_no_children :: proc(t: ^testing.T) {
	// An empty Fit container collapses to just its padding and border.
	check_layout(
		t,
		Element_Spec {
			name = "empty_panel",
			style = {
				width = fit(),
				height = fit(),
				direction = .Row,
				padding = Box{left = 10, top = 20, right = 15, bottom = 25},
				border = 2,
				gap = 5,
			},
		},
		Expected_Element{name = "empty_panel", pos = {0, 0}, size = {29, 49}},
	)
}


@(test)
test_fit_container_nonzero_gap_only_anchored_children :: proc(t: ^testing.T) {
	// Anchored children don't add to Fit sizing and their gap is ignored.
	check_layout(
		t,
		Element_Spec {
			name = "anchored_panel",
			style = {
				width = fit(),
				height = fit(),
				padding = 10,
				gap = 10,
			},
			children = {
				{
					name = "anchor_child_1",
					style = {
						width = 50,
						height = 50,
						align = {.Left, .Top},
						position = .Anchored,
					},
				},
				{
					name = "anchor_child_2",
					style = {
						width = 50,
						height = 50,
						align = {.Left, .Top},
						offset = base.Vec2{100, 0},
						position = .Anchored,
					},
				},
			},
		},
		Expected_Element {
			name = "anchored_panel",
			pos = {0, 0},
			size = {20, 20},
			children = {
				{name = "anchor_child_1", pos = {10, 10}, size = {50, 50}},
				{name = "anchor_child_2", pos = {110, 10}, size = {50, 50}},
			},
		},
	)
}


@(test)
test_fit_sizing_ltr :: proc(t: ^testing.T) {
	// A Fit LTR panel sums child widths and takes the tallest child for height.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = fit(),
				height = fit(),
				direction = .Row,
				padding = 10,
				border = 5,
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = 100, height = 100},
				},
				{
					name = "container_2",
					style = {width = 50, height = 150},
				},
				{
					name = "container_3",
					style = {width = 150, height = 150},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {350, 180},
			children = {
				{name = "container_1", pos = {15, 15}, size = {100, 100}},
				{name = "container_2", pos = {125, 15}, size = {50, 150}},
				{name = "container_3", pos = {185, 15}, size = {150, 150}},
			},
		},
	)
}


@(test)
test_fit_sizing_ttb :: proc(t: ^testing.T) {
	// A Fit TTB panel sums child heights and takes the widest child for width.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = fit(),
				height = fit(),
				direction = .Column,
				padding = 10,
				border = 5,
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = 100, height = 100},
				},
				{
					name = "container_2",
					style = {width = 50, height = 150},
				},
				{
					name = "container_3",
					style = {width = 150, height = 150},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {180, 450},
			children = {
				{name = "container_1", pos = {15, 15}, size = {100, 100}},
				{name = "container_2", pos = {15, 125}, size = {50, 150}},
				{name = "container_3", pos = {15, 285}, size = {150, 150}},
			},
		},
		window_size = {500, 500},
	)
}

@(test)
test_grow_sizing_ltr :: proc(t: ^testing.T) {
	// A grow child takes the leftover primary space in an LTR panel.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 600,
				height = 400,
				direction = .Row,
				padding = 10,
				border = 3,
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = 100, height = 100},
				},
				{
					name = "container_2",
					style = {width = grow(), height = grow()},
				},
				{
					name = "container_3",
					style = {width = 150, height = 150},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {600, 400},
			children = {
				{name = "container_1", pos = {13, 13}, size = {100, 100}},
				{name = "container_2", pos = {123, 13}, size = {304, 374}},
				{name = "container_3", pos = {437, 13}, size = {150, 150}},
			},
		},
	)
}


@(test)
test_grow_sizing_max_value_ltr :: proc(t: ^testing.T) {
	// Grow-x children clamp to their max and leave the extra space unused.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 600,
				height = 400,
				direction = .Row,
				padding = Box{left = 11, top = 12, right = 13, bottom = 14},
				border = 4,
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = grow(max = 150), height = grow()},
				},
				{
					name = "container_2",
					style = {width = grow(max = 50), height = grow()},
				},
				{
					name = "container_3",
					style = {width = 150, height = 150},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {600, 400},
			children = {
				{name = "container_1", pos = {15, 16}, size = {150, 366}},
				{name = "container_2", pos = {175, 16}, size = {50, 366}},
				{name = "container_3", pos = {235, 16}, size = {150, 150}},
			},
		},
	)
}


@(test)
test_grow_sizing_ttb :: proc(t: ^testing.T) {
	// A grow child takes the leftover primary space in a TTB panel.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 600,
				height = 400,
				direction = .Column,
				padding = 10,
				border = Box{left = 1, top = 2, right = 3, bottom = 4},
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = 100, height = 100},
				},
				{
					name = "container_2",
					style = {width = grow(), height = grow()},
				},
				{
					name = "container_3",
					style = {width = 150, height = 150},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {600, 400},
			children = {
				{name = "container_1", pos = {11, 12}, size = {100, 100}},
				{name = "container_2", pos = {11, 122}, size = {576, 104}},
				{name = "container_3", pos = {11, 236}, size = {150, 150}},
			},
		},
	)
}


@(test)
test_grow_sizing_max_value_ttb :: proc(t: ^testing.T) {
	// Grow-y children clamp to their max and leave the extra space unused.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 600,
				height = 400,
				direction = .Column,
				padding = 10,
				border = Box{left = 2, top = 3, right = 2, bottom = 3},
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = grow(), height = grow(max = 100)},
				},
				{
					name = "container_2",
					style = {width = grow(), height = grow(max = 50)},
				},
				{
					name = "container_3",
					style = {width = 150, height = 150},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {600, 400},
			children = {
				{name = "container_1", pos = {12, 13}, size = {576, 100}},
				{name = "container_2", pos = {12, 123}, size = {576, 50}},
				{name = "container_3", pos = {12, 183}, size = {150, 150}},
			},
		},
	)
}


@(test)
test_grow_sizing_max_value_on_non_primary_axis_ltr :: proc(t: ^testing.T) {
	// A capped grow child's surplus goes to the only uncapped sibling (LTR).
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 600,
				height = 400,
				direction = .Row,
				padding = 10,
				border = 6,
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = grow(max = 100), height = grow(max = 100)},
				},
				{
					name = "container_2",
					style = {width = grow(), height = grow(max = 75)},
				},
				{
					name = "container_3",
					style = {width = grow(max = 150), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {600, 400},
			children = {
				{name = "container_1", pos = {16, 16}, size = {100, 100}},
				{name = "container_2", pos = {126, 16}, size = {298, 75}},
				{name = "container_3", pos = {434, 16}, size = {150, 368}},
			},
		},
	)
}


@(test)
test_grow_sizing_max_value_on_non_primary_axis_ttb :: proc(t: ^testing.T) {
	// A capped grow child's surplus is spread over the uncapped siblings (TTB).
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 600,
				height = 400,
				direction = .Column,
				padding = 10,
				border = Box{left = 7, top = 8, right = 9, bottom = 10},
				gap = 10,
			},
			children = {
				{
					name = "container_1",
					style = {width = grow(max = 100), height = grow(max = 100)},
				},
				{
					name = "container_2",
					style = {width = grow(max = 75), height = grow()},
				},
				{
					name = "container_3",
					style = {width = grow(), height = grow(max = 150)},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {600, 400},
			children = {
				{name = "container_1", pos = {17, 18}, size = {100, 100}},
				{name = "container_2", pos = {17, 128}, size = {75, 121}},
				{name = "container_3", pos = {17, 259}, size = {564, 121}},
			},
		},
	)
}


@(test)
test_grow_sizing_equal_factors_reach_equal_size_ltr :: proc(t: ^testing.T) {
	// Two equal-factor grow children split the parent evenly.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {width = 100, height = 100},
			children = {
				{
					name = "child_1",
					style = {width = grow(min = 50), height = grow()},
				},
				{name = "child_2", style = {width = grow(), height = grow()}},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {100, 100},
			children = {
				{name = "child_1", pos = {0, 0}, size = {50, 100}},
				{name = "child_2", pos = {50, 0}, size = {50, 100}},
			},
		},
	)
}


@(test)
test_grow_sizing_with_mixed_elements_reach_equal_size_ltr :: proc(t: ^testing.T) {
	// Grow text and box children reach equal widths in an LTR panel.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 300,
				height = 100,
				direction = .Row,
				padding = 10,
				border = Box{left = 3, top = 4, right = 5, bottom = 6},
				gap = 10,
			},
			children = {
				{
					name = "text_1",
					text = "First",
					style = {width = grow(min = 10), height = grow()},
				},
				{
					name = "grow_box",
					style = {width = grow(min = 5), height = grow()},
				},
				{
					name = "text_2",
					text = "Last",
					style = {width = grow(min = 0), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {300, 100},
			children = {
				{name = "text_1", pos = {13, 14}, size = {84, 70}},
				{name = "grow_box", pos = {107, 14}, size = {84, 70}},
				{name = "text_2", pos = {201, 14}, size = {84, 70}},
			},
		},
	)
}


@(test)
test_grow_sizing_with_mixed_elements_reach_equal_size_ttb :: proc(t: ^testing.T) {
	// Grow text and box children reach equal heights in a TTB panel.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 100,
				height = 100,
				direction = .Column,
				padding = Box{left = 10, top = 11, right = 12, bottom = 13},
				border = 2,
				gap = 10,
			},
			children = {
				{
					name = "text_1",
					text = "First",
					style = {width = grow(), height = grow(min = 10)},
				},
				{
					name = "grow_box",
					style = {width = grow(), height = grow(min = 5)},
				},
				{
					name = "text_2",
					text = "Last",
					style = {width = grow(), height = grow(min = 10)},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {100, 100},
			children = {
				{name = "text_1", pos = {12, 13}, size = {74, 17.333}},
				{name = "grow_box", pos = {12, 40.333}, size = {74, 17.333}},
				{name = "text_2", pos = {12, 67.667}, size = {74, 17.333}},
			},
		},
	)
}


@(test)
test_basic_percentage_of_parent_sizing_ltr :: proc(t: ^testing.T) {
	// Percentage children take a fraction of the parent inner box side by side.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = 100,
				height = 100,
				direction = .Row,
				border = 2,
			},
			children = {
				{
					name = "child_1",
					style = {width = pct(0.5), height = pct(0.5)},
				},
				{
					name = "child_2",
					style = {width = pct(0.5), height = pct(0.5)},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {100, 100},
			children = {
				{name = "child_1", pos = {2, 2}, size = {48, 48}},
				{name = "child_2", pos = {50, 2}, size = {48, 48}},
			},
		},
	)
}


@(test)
test_basic_percentage_of_parent_sizing_ttb :: proc(t: ^testing.T) {
	// Percentage children take a fraction of the parent inner box stacked.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = 100,
				height = 100,
				direction = .Column,
				border = 3,
			},
			children = {
				{
					name = "child_1",
					style = {width = pct(0.5), height = pct(0.5)},
				},
				{
					name = "child_2",
					style = {width = pct(0.5), height = pct(0.5)},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {100, 100},
			children = {
				{name = "child_1", pos = {3, 3}, size = {47, 47}},
				{name = "child_2", pos = {3, 50}, size = {47, 47}},
			},
		},
	)
}


@(test)
test_pct_of_parent_sizing_with_min_and_pref_width_grow_elments_inside :: proc(t: ^testing.T) {
	// A grow child's min steals space from its equal-factor sibling.
	check_layout(
		t,
		Element_Spec {
			name = "main_container",
			style = {
				width = 100,
				height = 100,
				border = 1,
			},
			children = {
				{
					name = "grouping_container",
					style = {width = pct(1.0), height = pct(1.0)},
					children = {
						{
							name = "first_child",
							style = {width = grow(min = 50), height = grow()},
						},
						{
							name = "second_child",
							style = {width = grow(), height = grow()},
						},
					},
				},
			},
		},
		Expected_Element {
			name = "main_container",
			pos = {0, 0},
			size = {100, 100},
			children = {
				{
					name = "grouping_container",
					pos = {1, 1},
					size = {98, 98},
					children = {
						{name = "first_child", pos = {1, 1}, size = {50, 98}},
						{name = "second_child", pos = {51, 1}, size = {48, 98}},
					},
				},
			},
		},
	)
}


@(test)
test_pct_of_parent_sizing_with_fit_sizing_element_inside :: proc(t: ^testing.T) {
	// A Fit child inside a full-size percentage panel collapses to its padding.
	directions := [?]Layout_Direction{.Row, .Column}
	for direction in directions {
		check_layout(
			t,
			Element_Spec {
				name = "main_container",
				style = {
					width = 100,
					height = 100,
					border = 2,
				},
				children = {
					{
						name = "panel_container",
						style = {
							width = pct(1.0),
							height = pct(1.0),
							direction = direction,
						},
						children = {
							{
								name = "fit_element",
								style = {
									width = fit(),
									height = fit(),
									padding = 20,
								},
							},
						},
					},
				},
			},
			Expected_Element {
				name = "main_container",
				pos = {0, 0},
				size = {100, 100},
				children = {
					{
						name = "panel_container",
						pos = {2, 2},
						size = {96, 96},
						children = {{name = "fit_element", pos = {2, 2}, size = {40, 40}}},
					},
				},
			},
		)
	}
}


@(test)
test_pct_of_parent_sizing_with_fixed_container_and_grow_container_siblings :: proc(t: ^testing.T) {
	// A percentage child and a fixed child leave the rest for a grow sibling.
	check_layout(
		t,
		Element_Spec {
			name = "main_container",
			style = {
				width = grow(),
				height = 20,
				border = 1,
			},
			children = {
				{
					name = "container_1",
					style = {width = pct(0.1), height = grow()},
				},
				{
					name = "container_2",
					style = {width = 20, height = grow()},
				},
				{
					name = "container_3",
					style = {width = grow(), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "main_container",
			pos = {0, 0},
			size = {500, 20},
			children = {
				{name = "container_1", pos = {1, 1}, size = {49.8, 18}},
				{name = "container_2", pos = {50.8, 1}, size = {20, 18}},
				{name = "container_3", pos = {70.8, 1}, size = {428.2, 18}},
			},
		},
		window_size = {500, 500},
	)
}

@(test)
test_percentage_sizing_respects_min_max :: proc(t: ^testing.T) {
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {width = 100, height = 100},
			children = {
				{
					name = "child",
					style = {
						width = pct(0.5, min = 80),
						height = pct(0.5, max = 30),
					},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {100, 100},
			children = {{name = "child", pos = {0, 0}, size = {80, 30}}},
		},
	)
}

@(test)
test_fit_sizing_respects_max_size_constraint :: proc(t: ^testing.T) {
	// A Fit container respects its maximum, including zero, without resizing fixed children.
	max_sizes := []f32{100, 0}
	for max_size in max_sizes {
		check_layout(
			t,
			Element_Spec {
				name = "fit_container",
				style = {
					width = fit(max = max_size),
					height = fit(max = max_size),
					direction = .Row,
				},
				children = {
					{
						name = "large_child",
						style = {width = 300, height = 300},
					},
				},
			},
			Expected_Element {
				name = "fit_container",
				pos = {0, 0},
				size = {max_size, max_size},
				children = {{name = "large_child", pos = {0, 0}, size = {300, 300}}},
			},
		)
	}
}


@(test)
test_fit_sizing_respects_min_size_constraint :: proc(t: ^testing.T) {
	// A Fit container clamps up to its min instead of shrinking to a small child.
	check_layout(
		t,
		Element_Spec {
			name = "fit_container",
			style = {
				width = fit(200),
				height = fit(200),
				direction = .Row,
			},
			children = {
				{
					name = "small_child",
					style = {width = 50, height = 50},
				},
			},
		},
		Expected_Element {
			name = "fit_container",
			pos = {0, 0},
			size = {200, 200},
			children = {{name = "small_child", pos = {0, 0}, size = {50, 50}}},
		},
	)
}


@(test)
test_text_element_size_includes_border :: proc(t: ^testing.T) {
	// A text element's Fit size includes its text plus padding plus border.
	check_layout(
		t,
		Element_Spec {
			name = "wrapper",
			style = {width = fit(), height = fit()},
			children = {
				{
					name = "bordered_text",
					text = "Button",
					style = {
						width = fit(),
						height = fit(),
						padding = Box{left = 12, top = 8, right = 12, bottom = 8},
						border = 2,
					},
				},
			},
		},
		Expected_Element {
			name = "wrapper",
			pos = {0, 0},
			size = {88, 30},
			children = {{name = "bordered_text", pos = {0, 0}, size = {88, 30}}},
		},
	)
}


@(test)
test_grow_equal_factors :: proc(t: ^testing.T) {
	// Equal supported Grow weights split the width evenly.
	// Cover ordinary weights, tiny positive weights, and the upper limit.
	factors := []f32{1, 0.0001, MAX_GROW_FACTOR}
	for factor in factors {
		check_layout(
			t,
			Element_Spec {
				name = "panel",
				style = {
					width = 300,
					height = 100,
					direction = .Row,
				},
				children = {
					{
						name = "c1",
						style = {
							width = grow(factor),
							height = grow(),
						},
					},
					{
						name = "c2",
						style = {
							width = grow(factor),
							height = grow(),
						},
					},
					{
						name = "c3",
						style = {
							width = grow(factor),
							height = grow(),
						},
					},
				},
			},
			Expected_Element {
				name = "panel",
				pos = {0, 0},
				size = {300, 100},
				children = {
					{name = "c1", pos = {0, 0}, size = {100, 100}},
					{name = "c2", pos = {100, 0}, size = {100, 100}},
					{name = "c3", pos = {200, 0}, size = {100, 100}},
				},
			},
		)
	}
}


@(test)
test_grow_weighted_factors :: proc(t: ^testing.T) {
	// Weighted grow factors split the panel width in proportion.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 400,
				height = 100,
				direction = .Row,
			},
			children = {
				{
					name = "c1",
					style = {width = grow(1), height = grow()},
				},
				{
					name = "c2",
					style = {width = grow(2), height = grow()},
				},
				{
					name = "c3",
					style = {width = grow(1), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {400, 100},
			children = {
				{name = "c1", pos = {0, 0}, size = {100, 100}},
				{name = "c2", pos = {100, 0}, size = {200, 100}},
				{name = "c3", pos = {300, 0}, size = {100, 100}},
			},
		},
	)
}


@(test)
test_shrink_proportional_to_factor :: proc(t: ^testing.T) {
	// Fixed children keep their size even when the panel is too small.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 240,
				height = 100,
				direction = .Row,
			},
			children = {
				{name = "c1", style = {width = 100, height = grow()}},
				{name = "c2", style = {width = 200, height = grow()}},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {240, 100},
			children = {
				{name = "c1", pos = {0, 0}, size = {100, 100}},
				{name = "c2", pos = {100, 0}, size = {200, 100}},
			},
		},
	)
}


@(test)
test_shrink_grow_elements :: proc(t: ^testing.T) {
	// Two equal-factor grow children split the space when the panel is too small.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 240,
				height = 100,
				direction = .Row,
			},
			children = {
				{name = "c1", style = {width = grow(), height = grow()}},
				{name = "c2", style = {width = grow(), height = grow()}},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {240, 100},
			children = {
				{name = "c1", pos = {0, 0}, size = {120, 100}},
				{name = "c2", pos = {120, 0}, size = {120, 100}},
			},
		},
	)
}


@(test)
test_zero_grow_factor_excluded :: proc(t: ^testing.T) {
	// A factor 0 child gets no grow space and the rest split what is left.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 400,
				height = 100,
				direction = .Row,
			},
			children = {
				{
					name = "c1",
					style = {width = grow(1), height = grow()},
				},
				{
					name = "c2",
					style = {width = grow(0), height = grow()},
				},
				{
					name = "c3",
					style = {width = grow(1), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {400, 100},
			children = {
				{name = "c1", pos = {0, 0}, size = {200, 100}},
				{name = "c2", pos = {200, 0}, size = {0, 100}},
				{name = "c3", pos = {200, 0}, size = {200, 100}},
			},
		},
	)
}

@(test)
test_zero_grow_factor_reserves_minimum :: proc(t: ^testing.T) {
	// A factor 0 child keeps its minimum; siblings share only the remaining space.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 400,
				height = 100,
				direction = .Row,
			},
			children = {
				{
					name = "c1",
					style = {width = grow(1), height = grow()},
				},
				{
					name = "c2",
					style = {
						width = grow(0, min = 100),
						height = grow(),
					},
				},
				{
					name = "c3",
					style = {width = grow(1), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {400, 100},
			children = {
				{name = "c1", pos = {0, 0}, size = {150, 100}},
				{name = "c2", pos = {150, 0}, size = {100, 100}},
				{name = "c3", pos = {250, 0}, size = {150, 100}},
			},
		},
	)
}


@(test)
test_weighted_grow_with_max_constraint :: proc(t: ^testing.T) {
	// A weighted grow child that hits its max gives the rest to its sibling.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 400,
				height = 100,
				direction = .Row,
			},
			children = {
				{
					name = "c1",
					style = {width = grow(1, 0, 100), height = grow()},
				},
				{
					name = "c2",
					style = {width = grow(1), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {400, 100},
			children = {
				{name = "c1", pos = {0, 0}, size = {100, 100}},
				{name = "c2", pos = {100, 0}, size = {300, 100}},
			},
		},
	)
}

@(test)
test_grow_min_max_constraints_are_order_independent :: proc(t: ^testing.T) {
	Constraint_Case :: struct {
		first:                 Sizing,
		second:                Sizing,
		expected_first_width:  f32,
		expected_second_width: f32,
	}

	cases := []Constraint_Case {
		{
			first = grow(min = 90),
			second = grow(max = 50),
			expected_first_width = 150,
			expected_second_width = 50,
		},
		{
			first = grow(max = 50),
			second = grow(min = 90),
			expected_first_width = 50,
			expected_second_width = 150,
		},
		{
			first = grow(min = 120),
			second = grow(max = 90),
			expected_first_width = 120,
			expected_second_width = 80,
		},
		{
			first = grow(max = 90),
			second = grow(min = 120),
			expected_first_width = 80,
			expected_second_width = 120,
		},
		{
			first = grow(min = 120),
			second = grow(max = 80),
			expected_first_width = 120,
			expected_second_width = 80,
		},
		{
			first = grow(max = 80),
			second = grow(min = 120),
			expected_first_width = 80,
			expected_second_width = 120,
		},
	}

	for c in cases {
		check_layout(
			t,
			Element_Spec {
				name = "parent",
				style = {
					width = 200,
					height = 100,
					direction = .Row,
					align = {.Left, .Top},
				},
				children = {
					{name = "first", style = {width = c.first, height = 20}},
					{name = "second", style = {width = c.second, height = 20}},
				},
			},
			Expected_Element {
				name = "parent",
				pos = {0, 0},
				size = {200, 100},
				children = {
					{name = "first", pos = {0, 0}, size = {c.expected_first_width, 20}},
					{
						name = "second",
						pos = {c.expected_first_width, 0},
						size = {c.expected_second_width, 20},
					},
				},
			},
		)
	}
}

@(test)
test_grow_min_clamped_child_grows_when_round_is_too_small :: proc(t: ^testing.T) {
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = 200,
				height = 100,
				direction = .Row,
				align = {.Left, .Top},
			},
			children = {
				{
					name = "first",
					style = {width = grow(min = 110), height = 20},
				},
				{
					name = "second",
					style = {width = grow(max = 50), height = 20},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {200, 100},
			children = {
				{name = "first", pos = {0, 0}, size = {150, 20}},
				{name = "second", pos = {150, 0}, size = {50, 20}},
			},
		},
	)
}

@(test)
test_grow_exact_fit_survives_extra_rounds :: proc(t: ^testing.T) {
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = 300,
				height = 100,
				direction = .Row,
				align = {.Left, .Top},
			},
			children = {
				{
					name = "min_child",
					style = {width = grow(min = 120), height = 20},
				},
				{
					name = "max_child",
					style = {width = grow(max = 80), height = 20},
				},
				{
					name = "free_child",
					style = {width = grow(), height = 20},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {300, 100},
			children = {
				{name = "min_child", pos = {0, 0}, size = {120, 20}},
				{name = "max_child", pos = {120, 0}, size = {80, 20}},
				{name = "free_child", pos = {200, 0}, size = {100, 20}},
			},
		},
	)
}


@(test)
test_all_zero_factors :: proc(t: ^testing.T) {
	// With all grow factors 0 no space is distributed and children stay at 0.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 400,
				height = 100,
				direction = .Row,
			},
			children = {
				{
					name = "c1",
					style = {width = grow(0), height = grow()},
				},
				{
					name = "c2",
					style = {width = grow(0), height = grow()},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {400, 100},
			children = {
				{name = "c1", pos = {0, 0}, size = {0, 100}},
				{name = "c2", pos = {0, 0}, size = {0, 100}},
			},
		},
	)
}


@(test)
test_weighted_grow_ttb :: proc(t: ^testing.T) {
	// Weighted grow factors split the panel height in proportion.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = 100,
				height = 400,
				direction = .Column,
			},
			children = {
				{
					name = "c1",
					style = {width = grow(), height = grow(1)},
				},
				{
					name = "c2",
					style = {width = grow(), height = grow(2)},
				},
				{
					name = "c3",
					style = {width = grow(), height = grow(1)},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {100, 400},
			children = {
				{name = "c1", pos = {0, 0}, size = {100, 100}},
				{name = "c2", pos = {0, 100}, size = {100, 200}},
				{name = "c3", pos = {0, 300}, size = {100, 100}},
			},
		},
	)
}


@(test)
test_anchored_fit_ltr :: proc(t: ^testing.T) {
	// An anchored child does not add to a Fit panel's size in an LTR panel.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = fit(),
				height = fit(),
				padding = 10,
				gap = 10,
				direction = .Row,
			},
			children = {
				{
					name = "normal",
					style = {width = 200, height = 300},
				},
				{
					name = "anchored",
					style = {
						width = 300,
						height = 200,
						margin = trbl(7, 8, 9, 10),
						position = .Anchored,
					},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {220, 320},
			children = {
				{name = "normal", pos = {10, 10}, size = {200, 300}},
				{name = "anchored", pos = {20, 17}, size = {300, 200}},
			},
		},
	)
}


@(test)
test_anchored_fit_ttb :: proc(t: ^testing.T) {
	// An anchored child does not add to a Fit panel's size in a TTB panel.
	check_layout(
		t,
		Element_Spec {
			name = "panel",
			style = {
				width = fit(),
				height = fit(),
				padding = 10,
				gap = 10,
				direction = .Column,
			},
			children = {
				{
					name = "normal",
					style = {width = 300, height = 200},
				},
				{
					name = "anchored",
					style = {
						width = 200,
						height = 300,
						margin = trbl(7, 8, 9, 10),
						position = .Anchored,
					},
				},
			},
		},
		Expected_Element {
			name = "panel",
			pos = {0, 0},
			size = {320, 220},
			children = {
				{name = "normal", pos = {10, 10}, size = {300, 200}},
				{name = "anchored", pos = {20, 17}, size = {200, 300}},
			},
		},
	)
}

@(test)
test_anchored_grow_size_independent_of_flow_siblings :: proc(t: ^testing.T) {
	children := []Element_Spec {
		{
			name = "anchored",
			style = {
				width = 20,
				height = grow(min = 20),
				position = .Anchored,
				align = {.Left, .Top},
			},
		},
		{name = "flow", style = {width = 10, height = 10}},
	}

	expected_children := []Expected_Element {
		{name = "anchored", pos = {0, 0}, size = {20, 100}},
		{name = "flow", pos = {0, 0}, size = {10, 10}},
	}

	for dir in Layout_Direction {
		for child_count in 1 ..= 2 {
			check_layout(
				t,
				Element_Spec {
					name = "parent",
					style = {
						width = 200,
						height = 100,
						direction = dir,
						align = {.Left, .Top},
					},
					children = children[:child_count],
				},
				Expected_Element {
					name = "parent",
					pos = {0, 0},
					size = {200, 100},
					children = expected_children[:child_count],
				},
			)
		}
	}
}

@(test)
test_fit_parent_minimum_is_not_added_to_child_minimum :: proc(t: ^testing.T) {
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = fit(min = 100),
				height = 50,
				direction = .Row,
			},
			children = {
				{
					name = "child",
					style = {width = fit(min = 50), height = 20},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {100, 50},
			children = {{name = "child", pos = {0, 0}, size = {50, 20}}},
		},
	)
}

@(test)
test_fit_child_does_not_stretch_on_cross_axis :: proc(t: ^testing.T) {
	// A Fit parent's larger minimum must not stretch a Fit child on the cross axis.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = 300,
				height = fit(min = 100),
				direction = .Row,
			},
			children = {
				{
					name = "child",
					style = {width = 100, height = fit(min = 50)},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {300, 100},
			children = {{name = "child", pos = {0, 0}, size = {100, 50}}},
		},
	)
}

@(test)
test_grow_child_fills_fit_parent_minimum_on_cross_axis :: proc(t: ^testing.T) {
	// Grow fills the Fit parent's cross-axis space, including room added by its minimum.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = 300,
				height = fit(min = 100),
				direction = .Row,
			},
			children = {
				{
					name = "child",
					style = {width = 100, height = grow(min = 50)},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {300, 100},
			children = {{name = "child", pos = {0, 0}, size = {100, 100}}},
		},
	)
}

@(test)
test_fit_parent_measures_content_inside_grow_rows :: proc(t: ^testing.T) {
	// Grow rows report their content size before the Fit parent is measured.
	// Both rows then fill the parent's width without stretching their fixed-size content.
	check_layout(
		t,
		Element_Spec {
			name = "parent",
			style = {
				width = fit(),
				height = fit(),
				direction = .Column,
			},
			children = {
				{
					name = "row_1",
					style = {width = grow(), height = 20},
					children = {
						{
							name = "content_1",
							style = {width = 100, height = 20},
						},
					},
				},
				{
					name = "row_2",
					style = {width = grow(), height = 20},
					children = {
						{
							name = "content_2",
							style = {width = 50, height = 20},
						},
					},
				},
			},
		},
		Expected_Element {
			name = "parent",
			pos = {0, 0},
			size = {100, 40},
			children = {
				{
					name = "row_1",
					pos = {0, 0},
					size = {100, 20},
					children = {{name = "content_1", pos = {0, 0}, size = {100, 20}}},
				},
				{
					name = "row_2",
					pos = {0, 20},
					size = {100, 20},
					children = {{name = "content_2", pos = {0, 20}, size = {50, 20}}},
				},
			},
		},
	)
}

@(test)
test_sizing_min_max_validation :: proc(t: ^testing.T) {
	// Bounds may be equal, but a minimum cannot exceed a bounded maximum.
	testing.expect(t, is_valid_sizing(fit(min = 50, max = 100)))
	testing.expect(t, is_valid_sizing(fit(min = 100, max = 100)))
	testing.expect(t, !is_valid_sizing(fit(min = 100, max = 50)))

	// An omitted maximum is unbounded, an explicit zero is a real bound.
	testing.expect(t, is_valid_sizing(fit(min = 100)))
	testing.expect(t, is_valid_sizing(fit(min = 0, max = 0)))

	testing.expect(t, !is_valid_sizing(Sizing{kind = .Fit, min_value = 100, max_value = 0}))
}

@(test)
test_sizing_rejects_negative_sizes :: proc(t: ^testing.T) {
	// A fixed size may be zero, but not negative.
	testing.expect(t, is_valid_sizing(fixed(0)))
	testing.expect(t, !is_valid_sizing(fixed(-1)))

	// Physical size bounds must be nonnegative for every bounded sizing mode.
	testing.expect(t, !is_valid_sizing(fit(min = -1)))
	testing.expect(t, !is_valid_sizing(grow(min = -1)))
	testing.expect(t, !is_valid_sizing(pct(0.5, min = -1)))

	// Correctly ordered bounds are still invalid if they are negative.
	testing.expect(t, !is_valid_sizing(fit(min = -20, max = -10)))
}

@(test)
test_sizing_rejects_non_finite_sizes :: proc(t: ^testing.T) {
	// Sizes and bounds must reject NaN, positive and negative infinity
	non_finite_values := []f32{math.nan_f32(), math.inf_f32(1), math.inf_f32(-1)}

	for value in non_finite_values {
		testing.expect(t, !is_valid_sizing(fixed(value)))

		testing.expect(t, !is_valid_sizing(fit(min = value)))
		testing.expect(t, !is_valid_sizing(fit(max = value)))

		testing.expect(t, !is_valid_sizing(grow(min = value)))
		testing.expect(t, !is_valid_sizing(grow(max = value)))

		testing.expect(t, !is_valid_sizing(pct(0.5, min = value)))
		testing.expect(t, !is_valid_sizing(pct(0.5, max = value)))
	}

	// F32_MAX is still valid, since it's our unbounded max
	testing.expect(t, is_valid_sizing(fixed(math.F32_MAX)))
	testing.expect(t, is_valid_sizing(fit(max = math.F32_MAX)))
}

@(test)
test_percentage_sizing_value_validation :: proc(t: ^testing.T) {
	// Percentage values are fractions from zero through one, inclusive.
	testing.expect(t, is_valid_sizing(pct(0)))
	testing.expect(t, is_valid_sizing(pct(0.5)))
	testing.expect(t, is_valid_sizing(pct(1)))

	// Reject out-of-range and non-finite values instead of silently clamping
	invalid_values := []f32{-0.1, 1.1, math.nan_f32(), math.inf_f32(1), math.inf_f32(-1)}

	for value in invalid_values {
		testing.expect(t, !is_valid_sizing(pct(value)))
	}
}

@(test)
test_grow_factor_validation :: proc(t: ^testing.T) {
	// Grow weights may be zero or fractional, up to the supported maximum.
	testing.expect(t, is_valid_sizing(grow(0)))
	testing.expect(t, is_valid_sizing(grow(0.5)))
	testing.expect(t, is_valid_sizing(grow(2)))
	testing.expect(t, is_valid_sizing(grow(MAX_GROW_FACTOR)))

	// Reject out-of-range and non-finite weights.
	invalid_factors := []f32 {
		-1,
		MAX_GROW_FACTOR + 1,
		math.F32_MAX,
		math.nan_f32(),
		math.inf_f32(1),
		math.inf_f32(-1),
	}

	for factor in invalid_factors {
		testing.expect(t, !is_valid_sizing(grow(factor)))
	}
}
