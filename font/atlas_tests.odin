package font

import "core:strings"
import "core:testing"

import "../base"
import textpkg "../text"

@(private = "file")
TEST_FONT_MONO :: "data/fonts/JetBrains_Mono/JetBrainsMono-Regular.ttf"
@(private = "file")
TEST_FONT_SANS :: "data/fonts/Roboto/Roboto-Regular.ttf"

@(private = "file")
Font_Fixture :: struct {
	atlas: Atlas,
	ts:    textpkg.Text_System,
}

@(private = "file")
init_fixture :: proc(t: ^testing.T, loc := #caller_location) -> (fixture: Font_Fixture, ok: bool) {
	configs := [?]base.Font_Config{{TEST_FONT_MONO, 24, nil}}
	if !testing.expect_value(t, init_atlas(&fixture.atlas, configs[:]), Atlas_Error.None, loc = loc) {
		return {}, false
	}
	textpkg.init_text_system(&fixture.ts, text_measurement(), configs[:])
	return fixture, true
}

@(private = "file")
collect_run :: proc(
	t: ^testing.T,
	fixture: ^Font_Fixture,
	input: string,
	out: []Glyph_Quad,
	loc := #caller_location,
) -> (
	quads: []Glyph_Quad,
	pen_advance: f32,
	shaped_width: f32,
) {
	shaped, err := textpkg.shape_text(&fixture.ts, input, 0, context.allocator, context.temp_allocator)
	if !testing.expect_value(t, err, nil, loc = loc) {
		return nil, 0, 0
	}
	defer textpkg.deinit_shaped_text(&shaped, context.allocator)

	count := 0
	iter := make_glyph_iterator(&fixture.atlas, 0, shaped.glyphs, 0, 0)
	for quad in next_glyph_quad(&iter) {
		if count < len(out) {
			out[count] = quad
		}
		count += 1
	}
	testing.expect(t, count <= len(out), "output quad buffer too small", loc = loc)

	return out[:min(count, len(out))], iter.x, shaped.intrinsic_size.x
}

@(private = "file")
check_init_atlas :: proc(
	t: ^testing.T,
	fonts: []base.Font_Config,
	expected_size: [2]i32,
	config: Atlas_Config = {},
	loc := #caller_location,
) {
	configs_buf: [8]base.Font_Config
	assert(len(fonts) <= len(configs_buf))
	copy(configs_buf[:], fonts)
	configs := configs_buf[:len(fonts)]

	atlas: Atlas
	err := init_atlas(&atlas, configs, config)
	defer deinit_atlas(&atlas)

	if !testing.expect_value(t, err, Atlas_Error.None, loc = loc) {
		return
	}

	testing.expect_value(t, atlas.bitmap.width, expected_size.x, loc = loc)
	testing.expect_value(t, atlas.bitmap.height, expected_size.y, loc = loc)
	testing.expect_value(t, len(atlas.bitmap.data), int(expected_size.x) * int(expected_size.y), loc = loc)

	has_ink := false
	for px in atlas.bitmap.data {
		if px != 0 {
			has_ink = true
			break
		}
	}
	testing.expect(t, has_ink, "expected rasterized pixels in atlas bitmap", loc = loc)

	// Every configured font should be usable through the public text measurement API.
	ts: textpkg.Text_System
	textpkg.init_text_system(&ts, text_measurement(), configs)
	for font_id in 0 ..< len(configs) {
		shaped, shape_err := textpkg.shape_text(&ts, "Abc", font_id, context.allocator, context.temp_allocator)
		if testing.expect_value(t, shape_err, nil, loc = loc) {
			testing.expect(t, shaped.intrinsic_size.x > 0, "expected positive shaped width", loc = loc)
			testing.expect(t, shaped.intrinsic_size.y > 0, "expected positive shaped height", loc = loc)
			textpkg.deinit_shaped_text(&shaped, context.allocator)
		}
	}
}

@(private = "file")
check_init_atlas_error :: proc(
	t: ^testing.T,
	fonts: []base.Font_Config,
	expected_err: Atlas_Error,
	config: Atlas_Config = {},
	loc := #caller_location,
) {
	configs_buf: [8]base.Font_Config
	assert(len(fonts) <= len(configs_buf))
	copy(configs_buf[:], fonts)
	configs := configs_buf[:len(fonts)]

	atlas: Atlas
	err := init_atlas(&atlas, configs, config)
	defer deinit_atlas(&atlas)

	testing.expect_value(t, err, expected_err, loc = loc)
	testing.expect_value(t, atlas.bitmap.width, i32(0), loc = loc)
	testing.expect_value(t, atlas.bitmap.height, i32(0), loc = loc)
	testing.expect_value(t, len(atlas.bitmap.data), 0, loc = loc)
}

@(private = "file")
check_glyph_run :: proc(
	t: ^testing.T,
	fixture: ^Font_Fixture,
	input: string,
	expected_quads: int,
	loc := #caller_location,
) {
	buf: [32]Glyph_Quad
	quads, pen_advance, shaped_width := collect_run(t, fixture, input, buf[:], loc)

	testing.expect_value(t, len(quads), expected_quads, loc = loc)

	for quad, i in quads {
		testing.expect(t, quad.x1 > quad.x0 && quad.y1 > quad.y0, "expected positive quad size", loc = loc)
		testing.expect(t, quad.s0 >= 0 && quad.s1 > quad.s0 && quad.s1 <= 1, "expected valid horizontal UVs", loc = loc)
		testing.expect(t, quad.t0 >= 0 && quad.t1 > quad.t0 && quad.t1 <= 1, "expected valid vertical UVs", loc = loc)
		if i > 0 {
			testing.expect(t, quad.x0 >= quads[i - 1].x0, "expected left-to-right quad progression", loc = loc)
		}
	}

	// On single-line runs, iterator pen advance must match text shaping width.
	if !strings.contains_rune(input, '\n') {
		testing.expectf(
			t,
			base.approx_equal(pen_advance, shaped_width, 0.001),
			"expected pen advance (%v) to match shaped width (%v) for %q",
			pen_advance,
			shaped_width,
			input,
			loc = loc,
		)
		if len(input) > 0 {
			testing.expect(t, pen_advance > 0, "expected non-empty run to advance pen", loc = loc)
		}
	}
}

@(private = "file")
check_glyph_runs_equal :: proc(
	t: ^testing.T,
	fixture: ^Font_Fixture,
	a: string,
	b: string,
	loc := #caller_location,
) {
	buf_a, buf_b: [32]Glyph_Quad
	quads_a, adv_a, _ := collect_run(t, fixture, a, buf_a[:], loc)
	quads_b, adv_b, _ := collect_run(t, fixture, b, buf_b[:], loc)

	testing.expect(t, base.approx_equal(adv_a, adv_b, 0.001), "expected matching pen advances", loc = loc)
	if testing.expect_value(t, len(quads_a), len(quads_b), loc = loc) {
		for i in 0 ..< len(quads_a) {
			testing.expect_value(t, quads_a[i], quads_b[i], loc = loc)
		}
	}
}

@(test)
test_init_atlas_valid :: proc(t: ^testing.T) {
	// Zero config falls back to default atlas dimensions.
	check_init_atlas(t, {{TEST_FONT_MONO, 24, nil}}, {DEFAULT_ATLAS_WIDTH, DEFAULT_ATLAS_HEIGHT})

	// Custom dimensions and 2x2 oversampling with multiple fonts.
	check_init_atlas(
		t,
		{{TEST_FONT_MONO, 16, nil}, {TEST_FONT_SANS, 20, nil}},
		{1024, 512},
		{width = 1024, height = 512, oversample_x = 2, oversample_y = 2},
	)
}

@(test)
test_init_atlas_invalid :: proc(t: ^testing.T) {
	check_init_atlas_error(t, nil, .Empty_Font_Configs)
	check_init_atlas_error(t, {{"", 24, nil}}, .Invalid_Font_Config)
	check_init_atlas_error(t, {{TEST_FONT_MONO, 0, nil}}, .Invalid_Font_Config)
	check_init_atlas_error(t, {{TEST_FONT_MONO, -12, nil}}, .Invalid_Font_Config)
	check_init_atlas_error(t, {{TEST_FONT_MONO, 24, nil}}, .Invalid_Atlas_Config, {width = -1})
	check_init_atlas_error(t, {{"data/fonts/does_not_exist.ttf", 24, nil}}, .Font_Load_Failed)
	check_init_atlas_error(t, {{TEST_FONT_MONO, 48, nil}}, .Atlas_Too_Small, {width = 16, height = 16})
}

@(test)
test_glyph_runs :: proc(t: ^testing.T) {
	fixture, ok := init_fixture(t)
	if !ok {
		return
	}
	defer deinit_atlas(&fixture.atlas)

	check_glyph_run(t, &fixture, "", 0)
	check_glyph_run(t, &fixture, " ", 0)
	check_glyph_run(t, &fixture, "\t ", 0)
	check_glyph_run(t, &fixture, "Hello", 5)
	check_glyph_run(t, &fixture, "Hello world", 10)
	check_glyph_run(t, &fixture, "café", 4)
	check_glyph_run(t, &fixture, "A B\n\tC", 3)
	check_glyph_run(t, &fixture, "☃", 1)
}

@(test)
test_glyph_run_equivalence :: proc(t: ^testing.T) {
	fixture, ok := init_fixture(t)
	if !ok {
		return
	}
	defer deinit_atlas(&fixture.atlas)

	// Newlines are skipped without emitting quads or moving the pen.
	check_glyph_runs_equal(t, &fixture, "A\nB", "AB")

	// Tabs advance by TAB_WIDTH spaces (4).
	#assert(base.TAB_WIDTH == 4)
	check_glyph_runs_equal(t, &fixture, "A\tB", "A    B")

	// Unmapped codepoints render and advance identically to '?'.
	check_glyph_runs_equal(t, &fixture, "☃", "?")
	check_glyph_runs_equal(t, &fixture, "A☃B", "A?B")
}
