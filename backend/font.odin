package backend

import "core:mem"

import "../base"

import stbrp "vendor:stb/rect_pack"
import stbtt "vendor:stb/truetype"

// The atlas packs one contiguous codepoint range, so packed_chars[i] always
// holds the glyph for codepoint FIRST_PACKED_CODEPOINT + i. The range covers
// ASCII printables and the Latin-1 supplement (32 ..= 287).
FIRST_PACKED_CODEPOINT :: 32
NUM_PACKED_CODEPOINTS :: 256

// Ascent, descent, line_gap, and space_width are stored
// as scaled to pixel values.
Font_Metrics :: struct {
	scale:       f32,
	ascent:      f32,
	descent:     f32,
	line_gap:    f32,
	space_width: f32,
}

Bitmap :: struct {
	data:   []u8,
	width:  i32,
	height: i32,
}

Font_Desc :: struct {
	font_ctx:     STB_Font_Context,
	packed_chars: [NUM_PACKED_CODEPOINTS]stbtt.packedchar,
}

// TODO(Thomas): Ideally we'd want this to be library agnostic,
// but for now we're just using stb truetype here.
Font_Atlas :: struct {
	font_descs: []Font_Desc,
	bitmap:     Bitmap,
}

@(require_results)
init_font_atlas :: proc(
	atlas: ^Font_Atlas,
	font_configs: []base.Font_Config,
	atlas_width: i32,
	atlas_height: i32,
	allocator: mem.Allocator,
	scratch_allocator: mem.Allocator,
) -> bool {

	atlas.font_descs = make([]Font_Desc, len(font_configs), allocator)

	for &desc, i in atlas.font_descs {
		if !init_stb_font_ctx(
			&desc.font_ctx,
			font_configs[i].path,
			font_configs[i].size,
			allocator,
		) {
			atlas^ = {}
			return false
		}
	}

	atlas.bitmap = Bitmap {
		data   = make([]u8, atlas_width * atlas_height, allocator),
		width  = atlas_width,
		height = atlas_height,
	}

	pack_fonts(atlas, scratch_allocator)

	return true
}

pack_fonts :: proc(atlas: ^Font_Atlas, scratch_allocator: mem.Allocator) {
	total_rects := len(atlas.font_descs) * NUM_PACKED_CODEPOINTS
	rects := make([]stbrp.Rect, total_rects, scratch_allocator)
	pack_ranges := make([]stbtt.pack_range, len(atlas.font_descs), scratch_allocator)

	for &desc, i in atlas.font_descs {
		pack_ranges[i] = stbtt.pack_range {
			font_size                        = desc.font_ctx.font_size,
			first_unicode_codepoint_in_range = FIRST_PACKED_CODEPOINT,
			chardata_for_range               = raw_data(desc.packed_chars[:]),
			num_chars                        = NUM_PACKED_CODEPOINTS,
		}
	}

	pack_ctx := stbtt.pack_context{}
	pack_begin_ok := stbtt.PackBegin(
		&pack_ctx,
		raw_data(atlas.bitmap.data),
		atlas.bitmap.width,
		atlas.bitmap.height,
		0,
		1,
		nil,
	)
	assert(bool(pack_begin_ok))

	stbtt.PackSetOversampling(&pack_ctx, 1, 1)

	offset: int
	for &desc, i in atlas.font_descs {
		n := stbtt.PackFontRangesGatherRects(
			&pack_ctx,
			&desc.font_ctx.font_info,
			&pack_ranges[i],
			1,
			raw_data(rects[offset:]),
		)
		assert(int(n) == NUM_PACKED_CODEPOINTS)
		offset += int(n)
	}

	stbtt.PackFontRangesPackRects(&pack_ctx, raw_data(rects), i32(offset))

	offset = 0
	for &desc, i in atlas.font_descs {
		render_ok := stbtt.PackFontRangesRenderIntoRects(
			&pack_ctx,
			&desc.font_ctx.font_info,
			&pack_ranges[i],
			1,
			raw_data(rects[offset:]),
		)
		assert(bool(render_ok), "font atlas is too small to fit all packed glyphs")
		offset += NUM_PACKED_CODEPOINTS
	}

	stbtt.PackEnd(&pack_ctx)
}


get_font_metrics :: proc(font_info: ^stbtt.fontinfo, font_size: f32) -> Font_Metrics {
	scale := stbtt.ScaleForPixelHeight(font_info, font_size)
	ascent, descent, line_gap: i32
	stbtt.GetFontVMetrics(font_info, &ascent, &descent, &line_gap)

	space_advance: i32
	stbtt.GetCodepointHMetrics(font_info, ' ', &space_advance, nil)

	return Font_Metrics {
		scale       = scale,
		ascent      = f32(ascent) * scale,
		descent     = f32(descent) * scale,
		line_gap    = f32(line_gap) * scale,
		space_width = f32(space_advance) * scale,
	}
}

// Returns the packed_chars index for codepoint if it is in the packed printable
// ranges (ASCII 32..=126 or Latin-1 supplement 160..=255), otherwise falls back
// to '?' and returns found = false.
@(private)
@(require_results)
packed_char_index :: proc(codepoint: rune) -> (idx: i32, found: bool) {
	if (codepoint >= 32 && codepoint <= 126) || (codepoint >= 160 && codepoint <= 255) {
		idx = i32(codepoint) - FIRST_PACKED_CODEPOINT
		found = true
	} else {
		idx = i32('?') - FIRST_PACKED_CODEPOINT
		found = false
	}

	return
}

Glyph_Quad :: struct {
	x0, y0, s0, t0: f32, // top-left
	x1, y1, s1, t1: f32, // bottom-right
}


// TODO(Thomas): Should be agnostic to font rasterization library, e.g. not
// depend on stb truetype
// TODO(Thomas): What to do about font_id being out of range?
get_glyph_quad :: proc(
	atlas: ^Font_Atlas,
	font_id: int,
	codepoint: rune,
	x, y: ^f32,
) -> (
	Glyph_Quad,
	bool,
) {
	assert(font_id >= 0 && font_id < len(atlas.font_descs), "font_id is out of range")
	pc_idx, found := packed_char_index(codepoint)

	q: stbtt.aligned_quad

	desc := &atlas.font_descs[font_id]

	stbtt.GetPackedQuad(
		&desc.packed_chars[0],
		atlas.bitmap.width,
		atlas.bitmap.height,
		pc_idx,
		x,
		y,
		&q,
		true,
	)

	glyph_quad := Glyph_Quad{q.x0, q.y0, q.s0, q.t0, q.x1, q.y1, q.s1, q.t1}

	return glyph_quad, found
}
