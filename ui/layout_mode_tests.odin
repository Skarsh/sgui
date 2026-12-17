package ui

import "core:testing"

import base "../base"

@(private = "file")
Alignment_Case :: struct {
	alignment_x:  base.Alignment_X,
	alignment_y:  base.Alignment_Y,
	expected_pos: base.Vec2,
}

@(test)
test_basic_container_alignments_ltr :: proc(t: ^testing.T) {
	// alignment_x and alignment_y place a child inside its parent.

	cases := []Alignment_Case {
		{.Left, .Top, {0, 0}},
		{.Center, .Top, {25, 0}},
		{.Right, .Top, {50, 0}},
		{.Left, .Center, {0, 25}},
		{.Center, .Center, {25, 25}},
		{.Right, .Center, {50, 25}},
		{.Left, .Bottom, {0, 50}},
		{.Center, .Bottom, {25, 50}},
		{.Right, .Bottom, {50, 50}},
	}

	for c in cases {
		check_layout(
			t,
			Element_Spec {
				name = "parent",
				style = {width = 100, height = 100, align = {c.alignment_x, c.alignment_y}},
				children = {{name = "container", style = {width = 50, height = 50}}},
			},
			Expected_Element {
				name = "parent",
				pos = {0, 0},
				size = {100, 100},
				children = {{name = "container", pos = c.expected_pos, size = {50, 50}}},
			},
		)
	}
}


@(test)
test_relative_layout_anchoring :: proc(t: ^testing.T) {
	// An anchored child pins to a corner of its parent and takes no flow space.

	check_layout(
		t,
		Element_Spec {
			name = "relative_parent",
			style = {width = 200, height = 200},
			children = {
				{
					name = "child_tl",
					style = {width = 50, height = 50, align = {.Left, .Top}, position = .Anchored},
				},
				{
					name = "child_tr",
					style = {width = 50, height = 50, align = {.Right, .Top}, position = .Anchored},
				},
				{
					name = "child_br",
					style = {
						width = 50,
						height = 50,
						align = {.Right, .Bottom},
						position = .Anchored,
					},
				},
				{
					name = "child_bl",
					style = {
						width = 50,
						height = 50,
						align = {.Left, .Bottom},
						position = .Anchored,
					},
				},
			},
		},
		Expected_Element {
			name = "relative_parent",
			pos = {0, 0},
			size = {200, 200},
			children = {
				{name = "child_tl", pos = {0, 0}, size = {50, 50}},
				{name = "child_tr", pos = {150, 0}, size = {50, 50}},
				{name = "child_br", pos = {150, 150}, size = {50, 50}},
				{name = "child_bl", pos = {0, 150}, size = {50, 50}},
			},
		},
		window_size = {500, 500},
	)
}

@(test)
test_anchored_alignment_with_margins :: proc(t: ^testing.T) {

	cases := []Alignment_Case {
		{.Left, .Top, {35, 20}},
		{.Center, .Center, {80, 35}},
		{.Right, .Bottom, {125, 50}},
	}

	for c in cases {
		check_layout(
			t,
			Element_Spec {
				name = "parent",
				style = {width = 200, height = 100, padding = 10, border = 5},
				children = {
					{
						name = "container",
						style = {
							width = 50,
							height = 20,
							margin = trbl(5, 10, 15, 20),
							position = .Anchored,
							align = {c.alignment_x, c.alignment_y},
						},
					},
				},
			},
			Expected_Element {
				name = "parent",
				pos = {0, 0},
				size = {200, 100},
				children = {{name = "container", pos = c.expected_pos, size = {50, 20}}},
			},
		)
	}
}

@(test)
test_relative_layout_with_offsets :: proc(t: ^testing.T) {
	// relative_position offsets an anchored child from its corner.

	check_layout(
		t,
		Element_Spec {
			name = "relative_parent",
			style = {width = 100, height = 100},
			children = {
				{
					name = "child_offset_tl",
					style = {
						width = 20,
						height = 20,
						align = {.Left, .Top},
						position = .Anchored,
						offset = base.Vec2{10, 15},
					},
				},
				{
					name = "child_offset_tr",
					style = {
						width = 20,
						height = 20,
						align = {.Right, .Top},
						position = .Anchored,
						offset = base.Vec2{-5, 10},
					},
				},
				{
					name = "child_offset_br",
					style = {
						width = 20,
						height = 20,
						align = {.Right, .Bottom},
						position = .Anchored,
						offset = base.Vec2{-5, -5},
					},
				},
				{
					name = "child_offset_bl",
					style = {
						width = 20,
						height = 20,
						align = {.Left, .Bottom},
						position = .Anchored,
						offset = base.Vec2{10, -5},
					},
				},
			},
		},
		Expected_Element {
			name = "relative_parent",
			pos = {0, 0},
			size = {100, 100},
			children = {
				{name = "child_offset_tl", pos = {10, 15}, size = {20, 20}},
				{name = "child_offset_tr", pos = {75, 10}, size = {20, 20}},
				{name = "child_offset_br", pos = {75, 75}, size = {20, 20}},
				{name = "child_offset_bl", pos = {10, 75}, size = {20, 20}},
			},
		},
		window_size = {500, 500},
	)
}


@(test)
test_relative_layout_padding_and_border_influence :: proc(t: ^testing.T) {
	// An anchored child anchors to the content box so padding and border push it inward.

	check_layout(
		t,
		Element_Spec {
			name = "relative_parent",
			style = {
				width = 100,
				height = 100,
				padding = Box{left = 10, right = 20, top = 5, bottom = 15},
				border = Box{left = 5, right = 7, top = 8, bottom = 10},
			},
			children = {
				{
					name = "child_tl",
					style = {width = 20, height = 20, align = {.Left, .Top}, position = .Anchored},
				},
				{
					name = "child_tr",
					style = {width = 20, height = 20, align = {.Right, .Top}, position = .Anchored},
				},
				{
					name = "child_br",
					style = {
						width = 20,
						height = 20,
						align = {.Right, .Bottom},
						position = .Anchored,
					},
				},
				{
					name = "child_bl",
					style = {
						width = 20,
						height = 20,
						align = {.Left, .Bottom},
						position = .Anchored,
					},
				},
			},
		},
		Expected_Element {
			name = "relative_parent",
			pos = {0, 0},
			size = {100, 100},
			children = {
				{name = "child_tl", pos = {15, 13}, size = {20, 20}},
				{name = "child_tr", pos = {53, 13}, size = {20, 20}},
				{name = "child_br", pos = {53, 55}, size = {20, 20}},
				{name = "child_bl", pos = {15, 55}, size = {20, 20}},
			},
		},
		window_size = {500, 500},
	)
}
