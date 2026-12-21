package font

import stbrp "vendor:stb/rect_pack"
import stbtt "vendor:stb/truetype"

import "../base"
import textpkg "../text"

// The atlas packs one contiguous codepoint range, so packed_chars[i] always
// holds the glyph for codepoint FIRST_PACKED_CODEPOINT + i. The range covers
// ASCII printables and the Latin-1 supplement (32 ..= 287).
@(private)
FIRST_PACKED_CODEPOINT :: 32
@(private)
NUM_PACKED_CODEPOINTS :: 256

DEFAULT_ATLAS_WIDTH :: 1024
DEFAULT_ATLAS_HEIGHT :: 1024
DEFAULT_OVERSAMPLE_X :: 1
DEFAULT_OVERSAMPLE_Y :: 1

Atlas_Error :: enum {
	None = 0,
	Empty_Font_Configs,
	Invalid_Font_Config,
	Invalid_Atlas_Config,
	Alloc_Failed,
	Font_Load_Failed,
	Font_Init_Failed,
	Atlas_Too_Small,
}

// Zero-valued fields fall back to DEFAULT_ATLAS_* / DEFAULT_OVERSAMPLE_*.
Atlas_Config :: struct {
	width:        i32,
	height:       i32,
	oversample_x: u32,
	oversample_y: u32,
}

// Single-channel (R8) alpha bitmap ready for upload to any graphics API.
Bitmap :: struct {
	data:   []u8,
	width:  i32,
	height: i32,
}

Atlas :: struct {
	bitmap:     Bitmap,
	font_descs: []Font_Desc,
}

Glyph_Quad :: struct {
	x0, y0, s0, t0: f32, // top-left
	x1, y1, s1, t1: f32, // bottom-right
}

Glyph_Iterator :: struct {
	packed_chars: [^]stbtt.packedchar,
	atlas_width:  i32,
	atlas_height: i32,
	glyphs:       []textpkg.Glyph,
	index:        int,
	x:            f32,
	y:            f32,
	tab_width:    f32,
}

@(private = "file")
@(require_results)
validate_and_resolve_inputs :: proc(
	font_configs: []base.Font_Config,
	config: Atlas_Config,
) -> (
	resolved: Atlas_Config,
	err: Atlas_Error,
) {
	if len(font_configs) == 0 {
		return {}, .Empty_Font_Configs
	}
	for cfg in font_configs {
		if cfg.size <= 0 || len(cfg.path) == 0 {
			return {}, .Invalid_Font_Config
		}
	}
	if config.width < 0 || config.height < 0 {
		return {}, .Invalid_Atlas_Config
	}

	resolved = Atlas_Config {
		width        = config.width if config.width > 0 else DEFAULT_ATLAS_WIDTH,
		height       = config.height if config.height > 0 else DEFAULT_ATLAS_HEIGHT,
		oversample_x = config.oversample_x if config.oversample_x > 0 else DEFAULT_OVERSAMPLE_X,
		oversample_y = config.oversample_y if config.oversample_y > 0 else DEFAULT_OVERSAMPLE_Y,
	}
	return resolved, .None
}

// Initializes a CPU-side font atlas from font_configs, packs all glyphs into
// atlas.bitmap, and binds font_configs[i].user_data so they can be passed
// directly to ui.init / text.init_text_system.
@(require_results)
init_atlas :: proc(
	atlas: ^Atlas,
	font_configs: []base.Font_Config,
	config: Atlas_Config = {},
	allocator := context.allocator,
	scratch_allocator := context.temp_allocator,
) -> (
	err: Atlas_Error,
) {
	// 1. Validate inputs and resolve defaults before allocating or doing I/O.
	resolved := validate_and_resolve_inputs(font_configs, config) or_return

	atlas^ = {}
	defer if err != .None {
		deinit_atlas(atlas, allocator)
	}

	// 2. Allocate all persistent and scratch storage upfront.
	font_descs, descs_err := make([]Font_Desc, len(font_configs), allocator)
	if descs_err != .None {
		return .Alloc_Failed
	}
	atlas.font_descs = font_descs

	bitmap_data, bitmap_err := make([]u8, int(resolved.width) * int(resolved.height), allocator)
	if bitmap_err != .None {
		return .Alloc_Failed
	}
	atlas.bitmap = Bitmap {
		data   = bitmap_data,
		width  = resolved.width,
		height = resolved.height,
	}

	total_rects := len(font_configs) * NUM_PACKED_CODEPOINTS
	rects, rects_err := make([]stbrp.Rect, total_rects, scratch_allocator)
	if rects_err != .None {
		return .Alloc_Failed
	}
	defer delete(rects, scratch_allocator)

	pack_ranges, ranges_err := make([]stbtt.pack_range, len(font_configs), scratch_allocator)
	if ranges_err != .None {
		return .Alloc_Failed
	}
	defer delete(pack_ranges, scratch_allocator)

	// 3. Load fonts and pack/rasterize into the atlas bitmap.
	load_font_descs(atlas.font_descs, font_configs, allocator) or_return
	pack_fonts(atlas, rects, pack_ranges, resolved.oversample_x, resolved.oversample_y) or_return

	// 4. Bind font_configs to the packed descriptors.
	for &desc, i in atlas.font_descs {
		font_configs[i].user_data = &desc
	}

	return .None
}

deinit_atlas :: proc(atlas: ^Atlas, allocator := context.allocator) {
	for desc in atlas.font_descs {
		delete(desc.font_data, allocator)
	}
	delete(atlas.font_descs, allocator)
	delete(atlas.bitmap.data, allocator)
	atlas^ = {}
}

@(require_results)
text_measurement :: proc() -> textpkg.Text_Measurement {
	return textpkg.Text_Measurement {
		font_metrics_proc      = stb_font_metrics,
		measure_codepoint_proc = stb_measure_codepoint,
	}
}

@(private)
@(require_results)
pack_fonts :: proc(
	atlas: ^Atlas,
	rects: []stbrp.Rect,
	pack_ranges: []stbtt.pack_range,
	oversample_x: u32,
	oversample_y: u32,
) -> Atlas_Error {
	assert(len(rects) == len(atlas.font_descs) * NUM_PACKED_CODEPOINTS)
	assert(len(pack_ranges) == len(atlas.font_descs))

	for &desc, i in atlas.font_descs {
		pack_ranges[i] = stbtt.pack_range {
			font_size                        = desc.font_size,
			first_unicode_codepoint_in_range = FIRST_PACKED_CODEPOINT,
			chardata_for_range               = raw_data(desc.packed_chars[:]),
			num_chars                        = NUM_PACKED_CODEPOINTS,
		}
	}

	pack_ctx := stbtt.pack_context{}
	if !stbtt.PackBegin(
		&pack_ctx,
		raw_data(atlas.bitmap.data),
		atlas.bitmap.width,
		atlas.bitmap.height,
		0,
		1,
		nil,
	) {
		return .Alloc_Failed
	}
	defer stbtt.PackEnd(&pack_ctx)

	stbtt.PackSetOversampling(&pack_ctx, oversample_x, oversample_y)

	offset: int
	for &desc, i in atlas.font_descs {
		n := stbtt.PackFontRangesGatherRects(
			&pack_ctx,
			&desc.font_info,
			&pack_ranges[i],
			1,
			raw_data(rects[offset:]),
		)
		assert(int(n) == NUM_PACKED_CODEPOINTS)
		offset += int(n)
	}

	stbtt.PackFontRangesPackRects(&pack_ctx, raw_data(rects), i32(offset))

	// Check packing success up front before rasterizing any glyphs into the bitmap.
	for r in rects {
		if !r.was_packed {
			return .Atlas_Too_Small
		}
	}

	// Every rect fit; rasterization cannot fail.
	offset = 0
	for &desc, i in atlas.font_descs {
		render_ok := stbtt.PackFontRangesRenderIntoRects(
			&pack_ctx,
			&desc.font_info,
			&pack_ranges[i],
			1,
			raw_data(rects[offset:]),
		)
		assert(bool(render_ok))
		offset += NUM_PACKED_CODEPOINTS
	}

	return .None
}

// Returns the packed_chars index for codepoint if it is in the packed printable
// ranges (ASCII 32..=126 or Latin-1 supplement 160..=255), otherwise falls back
// to '?' and returns found = false.
@(private)
@(require_results)
packed_char_index :: proc(codepoint: rune) -> (idx: i32, found: bool) {
	if (codepoint >= 32 && codepoint <= 126) || (codepoint >= 160 && codepoint <= 255) {
		return i32(codepoint) - FIRST_PACKED_CODEPOINT, true
	}
	return i32('?') - FIRST_PACKED_CODEPOINT, false
}

@(private = "file")
@(require_results)
packed_glyph_quad :: proc(
	packed_chars: [^]stbtt.packedchar,
	atlas_width, atlas_height: i32,
	codepoint: rune,
	x, y: ^f32,
) -> (
	Glyph_Quad,
	bool,
) {
	pc_idx, found := packed_char_index(codepoint)
	q: stbtt.aligned_quad
	stbtt.GetPackedQuad(packed_chars, atlas_width, atlas_height, pc_idx, x, y, &q, true)
	return Glyph_Quad{q.x0, q.y0, q.s0, q.t0, q.x1, q.y1, q.s1, q.t1}, found
}

@(require_results)
get_glyph_quad :: proc(
	atlas: ^Atlas,
	font_id: int,
	codepoint: rune,
	x, y: ^f32,
) -> (
	Glyph_Quad,
	bool,
) {
	assert(font_id >= 0 && font_id < len(atlas.font_descs), "font_id is out of range")
	desc := &atlas.font_descs[font_id]
	return packed_glyph_quad(&desc.packed_chars[0], atlas.bitmap.width, atlas.bitmap.height, codepoint, x, y)
}

// Creates an iterator that yields positioned Glyph_Quads for a Command_Text's
// glyph slice starting at top-left (x, y), handling baseline ascent, newlines,
// tabs, and skipping zero-area glyphs (like spaces) after advancing the pen.
@(require_results)
make_glyph_iterator :: proc(
	atlas: ^Atlas,
	font_id: int,
	glyphs: []textpkg.Glyph,
	x, y: f32,
) -> Glyph_Iterator {
	assert(font_id >= 0 && font_id < len(atlas.font_descs), "font_id is out of range")
	desc := &atlas.font_descs[font_id]
	return Glyph_Iterator {
		packed_chars = &desc.packed_chars[0],
		atlas_width  = atlas.bitmap.width,
		atlas_height = atlas.bitmap.height,
		glyphs       = glyphs,
		index        = 0,
		x            = x,
		y            = y + desc.font_metrics.ascent,
		tab_width    = base.calculate_tab_width(desc.font_metrics.space_width),
	}
}

@(require_results)
next_glyph_quad :: proc(it: ^Glyph_Iterator) -> (quad: Glyph_Quad, ok: bool) {
	for it.index < len(it.glyphs) {
		codepoint := it.glyphs[it.index].codepoint
		it.index += 1

		if codepoint == '\n' {
			continue
		}
		if codepoint == '\t' {
			it.x += it.tab_width
			continue
		}

		glyph_quad, _ := packed_glyph_quad(
			it.packed_chars,
			it.atlas_width,
			it.atlas_height,
			codepoint,
			&it.x,
			&it.y,
		)
		if glyph_quad.x1 <= glyph_quad.x0 || glyph_quad.y1 <= glyph_quad.y0 {
			continue
		}

		return glyph_quad, true
	}

	return {}, false
}
