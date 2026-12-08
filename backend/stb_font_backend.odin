package backend

import "core:log"
import "core:mem"
import "core:os"

import stbtt "vendor:stb/truetype"

import base "../base"
import textpkg "../text"

init_stb_font_ctx :: proc(
	ctx: ^STB_Font_Context,
	path: string,
	font_size: f32,
	allocator: mem.Allocator,
) -> bool {
	font_data, err := os.read_entire_file_from_path(path, allocator)

	if err != nil {
		log.error("Error when loading font file: ", err)
		return false
	}

	// Initialize font
	if !stbtt.InitFont(&ctx.font_info, raw_data(font_data), 0) {
		log.error("Failed to initialize font")
		return false
	}

	ctx.font_data = font_data
	ctx.font_size = font_size
	ctx.font_metrics = get_font_metrics(&ctx.font_info, font_size)

	return true
}

STB_Font_Context :: struct {
	font_info:    stbtt.fontinfo,
	font_data:    []byte,
	font_size:    f32,
	font_metrics: Font_Metrics,
}

stb_measure_text :: proc(text: string, user_data: rawptr) -> textpkg.Text_Metrics {
	desc := cast(^Font_Desc)user_data
	font_metrics := desc.font_ctx.font_metrics
	ascent := font_metrics.ascent
	descent := font_metrics.descent
	line_gap := font_metrics.line_gap
	line_height := f32(ascent - descent + line_gap)

	width: f32
	for r in text {
		width += stb_measure_codepoint(r, user_data).width
	}

	return textpkg.Text_Metrics {
		width = width,
		ascent = ascent,
		descent = descent,
		line_height = line_height,
	}
}

stb_measure_codepoint :: proc(codepoint: rune, user_data: rawptr) -> textpkg.Codepoint_Metrics {
	desc := cast(^Font_Desc)user_data
	metrics: textpkg.Codepoint_Metrics

	switch codepoint {
	case '\n':
		// Newline has no visual width; the renderer skips it.
	case '\t':
		// Tab width comes from ' ', matching the renderer.
		metrics.width = base.calculate_tab_width(desc.font_ctx.font_metrics.space_width)
	case:
		// Look up the same packed glyph (or '?' fallback) that get_glyph_quad renders.
		pc_idx, _ := packed_char_index(codepoint)
		pc := desc.packed_chars[pc_idx]
		metrics = {width = pc.xadvance, left_bearing = pc.xoff}
	}

	return metrics
}
