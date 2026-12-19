package text

import "core:strings"
import "core:testing"

import "../base"

MOCK_CHAR_WIDTH :: 10
MOCK_LINE_HEIGHT :: 10
MOCK_FONT_ID :: 0

mock_measure_codepoint_proc :: proc(codepoint: rune, user_data: rawptr) -> Codepoint_Metrics {
	if codepoint == '\n' {
		return {}
	}
	return {width = MOCK_CHAR_WIDTH, left_bearing = MOCK_CHAR_WIDTH}
}

mock_font_metrics_proc :: proc(user_data: rawptr) -> Font_Metrics {
	return {line_height = MOCK_LINE_HEIGHT}
}

mock_text_measurement :: Text_Measurement {
	font_metrics_proc      = mock_font_metrics_proc,
	measure_codepoint_proc = mock_measure_codepoint_proc,
}

@(private = "file")
expect_text_layout :: proc(
	t: ^testing.T,
	text: string,
	available_width: f32,
	wrap_mode: Text_Wrap_Mode,
	layout: Text_Layout,
	expected_rows: []string,
	measurement: Text_Measurement,
	loc := #caller_location,
) {
	if !testing.expectf(
		t,
		len(layout.rows) == len(expected_rows),
		"laying out %q (width=%v, wrap=%v): expected %v rows, got %v",
		text,
		available_width,
		wrap_mode,
		len(expected_rows),
		len(layout.rows),
		loc = loc,
	) {
		return
	}

	prev_end := 0
	expected_max_width: f32 = 0
	for exp_text, i in expected_rows {
		actual := layout.rows[i]
		row_glyphs := base.slice_from_range(layout.glyphs, actual.glyph_range)
		actual_text := ""
		if len(row_glyphs) > 0 {
			byte_start := row_glyphs[0].byte_range.start
			byte_end := row_glyphs[len(row_glyphs) - 1].byte_range.end
			actual_text = text[byte_start:byte_end]
		}

		testing.expectf(
			t,
			actual.glyph_range.start >= prev_end,
			"row %v of %q: glyph_range %v overlaps previous row ending at %v",
			i,
			text,
			actual.glyph_range,
			prev_end,
			loc = loc,
		)
		prev_end = actual.glyph_range.end

		testing.expectf(
			t,
			actual_text == exp_text,
			"row %v of %q (width=%v, wrap=%v): expected text %q, got %q",
			i,
			text,
			available_width,
			wrap_mode,
			exp_text,
			actual_text,
			loc = loc,
		)

		expected_content_width: f32 = 0
		for r in strings.trim_right_space(exp_text) {
			expected_content_width += measurement.measure_codepoint_proc(r, nil).width
		}
		expected_advance_width: f32 = 0
		for r in exp_text {
			expected_advance_width += measurement.measure_codepoint_proc(r, nil).width
		}
		expected_max_width = max(expected_max_width, expected_content_width)

		expected_pos := base.Vec2{0, f32(i) * MOCK_LINE_HEIGHT}
		testing.expectf(
			t,
			actual.pos == expected_pos,
			"row %v of %q: expected pos %v, got %v",
			i,
			text,
			expected_pos,
			actual.pos,
			loc = loc,
		)

		expected_row_size := base.Vec2{expected_content_width, MOCK_LINE_HEIGHT}
		testing.expectf(
			t,
			actual.size == expected_row_size,
			"row %v of %q: expected size %v, got %v",
			i,
			text,
			expected_row_size,
			actual.size,
			loc = loc,
		)

		testing.expectf(
			t,
			actual.advance_width == expected_advance_width,
			"row %v of %q: expected advance_width %v, got %v",
			i,
			text,
			expected_advance_width,
			actual.advance_width,
			loc = loc,
		)
	}

	expected_size := base.Vec2{expected_max_width, f32(len(expected_rows)) * MOCK_LINE_HEIGHT}
	testing.expectf(
		t,
		layout.size == expected_size,
		"laying out %q (width=%v, wrap=%v): expected size %v, got %v",
		text,
		available_width,
		wrap_mode,
		expected_size,
		layout.size,
		loc = loc,
	)
}

// Lays out text and verifies the resulting row strings, glyph ranges, positions,
// content/advance widths, and overall layout size.
@(private = "file")
check_layout :: proc(
	t: ^testing.T,
	text: string,
	available_width: f32,
	wrap_mode: Text_Wrap_Mode,
	expected_rows: []string,
	measurement := mock_text_measurement,
	loc := #caller_location,
) {
	ts: Text_System
	init_text_system(&ts, measurement, {{"", 0, nil}})

	params := Text_Layout_Params {
		available_width = available_width,
		font_id         = MOCK_FONT_ID,
		wrap_mode       = wrap_mode,
	}
	layout, alloc_err := layout_text(
		&ts,
		text,
		params,
		context.temp_allocator,
		context.temp_allocator,
	)
	assert(alloc_err == .None)

	expect_text_layout(
		t,
		text,
		available_width,
		wrap_mode,
		layout,
		expected_rows,
		measurement,
		loc = loc,
	)
}

@(private = "file")
Wrap_Expectation :: struct {
	width:         f32,
	wrap_mode:     Text_Wrap_Mode,
	expected_rows: []string,
}

// Shapes text once, checks intrinsic_size, then wraps that same Shaped_Text across
// multiple width/wrap configurations.
@(private = "file")
check_shape_and_rewrap :: proc(
	t: ^testing.T,
	text: string,
	expected_intrinsic: base.Vec2,
	wraps: []Wrap_Expectation,
	measurement := mock_text_measurement,
	loc := #caller_location,
) {
	ts: Text_System
	init_text_system(&ts, measurement, {{"", 0, nil}})

	shaped, shape_err := shape_text(
		&ts,
		text,
		MOCK_FONT_ID,
		context.allocator,
		context.temp_allocator,
	)
	assert(shape_err == .None)
	defer deinit_shaped_text(&shaped, context.allocator)
	testing.expect_value(t, shaped.intrinsic_size, expected_intrinsic, loc = loc)

	for w in wraps {
		layout, wrap_err := wrap_shaped_text(
			shaped,
			{available_width = w.width, wrap_mode = w.wrap_mode},
			context.allocator,
			context.temp_allocator,
		)
		assert(wrap_err == .None)
		defer delete(layout.rows, context.allocator)
		expect_text_layout(
			t,
			text,
			w.width,
			w.wrap_mode,
			layout,
			w.expected_rows,
			measurement,
			loc = loc,
		)
	}
}

@(test)
test_layout_text_no_wrapping_needed :: proc(t: ^testing.T) {
	check_layout(t, "", 100, .Wrap, {})
	check_layout(t, "a", 100, .Wrap, {"a"})
	check_layout(t, "0123456789", 100, .Wrap, {"0123456789"})
}

@(test)
test_layout_text_wraps :: proc(t: ^testing.T) {
	check_layout(t, "strawberry accomplish", 100, .Wrap, {"strawberry ", "accomplish"})
	check_layout(t, "one two three", 100, .Wrap, {"one two ", "three"})
	check_layout(t, "abc def ghi jkl mno", 100, .Wrap, {"abc def ", "ghi jkl ", "mno"})
}

@(test)
test_layout_text_newlines :: proc(t: ^testing.T) {
	check_layout(t, "Hello\nWorld", 100, .Wrap, {"Hello\n", "World"})
	check_layout(t, "\n", 100, .Wrap, {"\n"})
	check_layout(t, "a\n\nb", 100, .Wrap, {"a\n", "\n", "b"})
}

@(test)
test_layout_text_no_wrap_mode_overflows :: proc(t: ^testing.T) {
	check_layout(t, "01234567890123456789", 100, .None, {"01234567890123456789"})
	// Trailing whitespace: content width excludes spaces, advance_width keeps them
	check_layout(t, "abc   ", 100, .None, {"abc   "})
}

@(test)
test_layout_text_truncate_mode_stops_at_max_width :: proc(t: ^testing.T) {
	check_layout(t, "01234567890123456789", 100, .Truncate, {"0123456789"})
	// Width narrower than first glyph -> empty row
	check_layout(t, "abc", 5, .Truncate, {""})
	// Multi-line: truncates each paragraph independently
	check_layout(t, "01234567890123456789\nabc", 100, .Truncate, {"0123456789", "abc"})
	// Trailing whitespace: content width excludes spaces, advance_width keeps them
	check_layout(t, "abc   def", 50, .Truncate, {"abc  "})
}

@(test)
test_layout_text_truncate_stops_at_first_overflow_variable_width :: proc(t: ^testing.T) {
	// 'W' = 20, 'i' = 4, other chars = 10
	// First 'W' (20) fits in 25, second 'W' overflows; later narrow 'i' must not sneak in.
	variable_measure_codepoint :: proc(codepoint: rune, user_data: rawptr) -> Codepoint_Metrics {
		switch codepoint {
		case '\n':
			return {}
		case 'W':
			return {width = 20}
		case 'i':
			return {width = 4}
		case:
			return {width = MOCK_CHAR_WIDTH}
		}
	}

	variable_measurement := Text_Measurement {
		font_metrics_proc      = mock_font_metrics_proc,
		measure_codepoint_proc = variable_measure_codepoint,
	}

	check_layout(t, "WWi", 25, .Truncate, {"W"}, variable_measurement)
}

@(test)
test_layout_text_wraps_mid_word_when_no_candidate :: proc(t: ^testing.T) {
	check_layout(t, "01234567890123456789", 100, .Wrap, {"0123456789", "0123456789"})
}

@(test)
test_layout_text_all_whitespace_row :: proc(t: ^testing.T) {
	check_layout(t, "     ", 100, .Wrap, {"     "})
}

@(test)
test_layout_text_wrap_no_trailing_empty_row :: proc(t: ^testing.T) {
	check_layout(t, "ab", 0, .Wrap, {"a", "b"})
	check_layout(t, "abc ", 30, .Wrap, {"abc "})
}

@(test)
test_shape_once_and_rewrap :: proc(t: ^testing.T) {
	check_shape_and_rewrap(
		t,
		"one two three",
		{130, 10},
		{
			{width = 100, wrap_mode = .Wrap, expected_rows = {"one two ", "three"}},
			{width = 50, wrap_mode = .Wrap, expected_rows = {"one ", "two ", "three"}},
			{width = 60, wrap_mode = .Truncate, expected_rows = {"one tw"}},
		},
	)
	check_shape_and_rewrap(
		t,
		"One\nTwo",
		{30, 20},
		{
			{width = 100, wrap_mode = .Wrap, expected_rows = {"One\n", "Two"}},
			{width = 20, wrap_mode = .Truncate, expected_rows = {"On", "Tw"}},
		},
	)
	check_shape_and_rewrap(
		t,
		"æøå",
		{30, 10},
		{{width = 100, wrap_mode = .Wrap, expected_rows = {"æøå"}}},
	)
	check_shape_and_rewrap(
		t,
		"",
		{0, 0},
		{{width = 100, wrap_mode = .Wrap, expected_rows = {}}},
	)
}

@(test)
test_text_system_retains_font_user_data :: proc(t: ^testing.T) {
	measure_by_user_data :: proc(_: rune, user_data: rawptr) -> Codepoint_Metrics {
		return {width = (cast(^f32)user_data)^}
	}

	make_ts :: proc(width: ^f32) -> Text_System {
		// Stack-local font_configs slice goes out of scope when make_ts returns.
		ts: Text_System
		init_text_system(
			&ts,
			{
				font_metrics_proc      = mock_font_metrics_proc,
				measure_codepoint_proc = measure_by_user_data,
			},
			{{"", 0, width}},
		)
		return ts
	}

	width: f32 = 12
	ts := make_ts(&width)
	testing.expect_value(t, glyph_metrics(&ts, 0, 'æ'), Codepoint_Metrics{width = 12})
}
