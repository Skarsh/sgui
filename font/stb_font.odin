package font

import "core:mem"
import "core:os"

import stbtt "vendor:stb/truetype"

import "../base"
import textpkg "../text"

@(private)
Font_Metrics :: struct {
	ascent:      f32,
	descent:     f32,
	line_gap:    f32,
	space_width: f32,
}

@(private)
Font_Desc :: struct {
	font_info:    stbtt.fontinfo,
	font_data:    []byte,
	font_size:    f32,
	font_metrics: Font_Metrics,
	packed_chars: [NUM_PACKED_CODEPOINTS]stbtt.packedchar,
}

@(private)
@(require_results)
load_font_descs :: proc(
	descs: []Font_Desc,
	font_configs: []base.Font_Config,
	allocator: mem.Allocator,
) -> Atlas_Error {
	assert(len(descs) == len(font_configs))

	for &desc, i in descs {
		cfg := font_configs[i]
		assert(cfg.size > 0 && len(cfg.path) > 0)

		font_data, read_err := os.read_entire_file_from_path(cfg.path, allocator)
		if read_err != nil {
			return .Font_Load_Failed
		}

		if !stbtt.InitFont(&desc.font_info, raw_data(font_data), 0) {
			delete(font_data, allocator)
			return .Font_Init_Failed
		}

		desc.font_data = font_data
		desc.font_size = cfg.size
		desc.font_metrics = compute_font_metrics(&desc.font_info, cfg.size)
	}

	return .None
}

@(private)
@(require_results)
compute_font_metrics :: proc(font_info: ^stbtt.fontinfo, font_size: f32) -> Font_Metrics {
	scale := stbtt.ScaleForPixelHeight(font_info, font_size)
	ascent, descent, line_gap: i32
	stbtt.GetFontVMetrics(font_info, &ascent, &descent, &line_gap)

	space_advance: i32
	stbtt.GetCodepointHMetrics(font_info, ' ', &space_advance, nil)

	return Font_Metrics {
		ascent      = f32(ascent) * scale,
		descent     = f32(descent) * scale,
		line_gap    = f32(line_gap) * scale,
		space_width = f32(space_advance) * scale,
	}
}

@(private)
stb_font_metrics :: proc(user_data: rawptr) -> textpkg.Font_Metrics {
	desc := cast(^Font_Desc)user_data
	m := desc.font_metrics
	return textpkg.Font_Metrics {
		ascent      = m.ascent,
		descent     = m.descent,
		line_height = m.ascent - m.descent + m.line_gap,
	}
}

@(private)
stb_measure_codepoint :: proc(codepoint: rune, user_data: rawptr) -> textpkg.Codepoint_Metrics {
	desc := cast(^Font_Desc)user_data
	metrics: textpkg.Codepoint_Metrics

	switch codepoint {
	case '\n':
		// Newline has no visual width; the renderer skips it.
	case '\t':
		// Tab width comes from ' ', matching the renderer.
		metrics.width = base.calculate_tab_width(desc.font_metrics.space_width)
	case:
		// Look up the same packed glyph (or '?' fallback) that get_glyph_quad renders.
		pc_idx, _ := packed_char_index(codepoint)
		pc := desc.packed_chars[pc_idx]
		metrics = {width = pc.xadvance, left_bearing = pc.xoff}
	}

	return metrics
}
