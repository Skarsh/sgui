package text

import "core:container/small_array"

import "../base"

MAX_FONTS :: 32

Font_Entry :: struct {
	metrics:   Font_Metrics,
	user_data: rawptr,
}

Text_System :: struct {
	measurement: Text_Measurement,
	fonts:       small_array.Small_Array(MAX_FONTS, Font_Entry),
}

init_text_system :: proc(
	ts: ^Text_System,
	measurement: Text_Measurement,
	font_configs: []base.Font_Config,
) {
	assert(measurement.font_metrics_proc != nil)
	assert(measurement.measure_codepoint_proc != nil)
	assert(len(font_configs) <= MAX_FONTS)

	ts^ = {
		measurement = measurement,
	}

	for config in font_configs {
		ok := small_array.push_back(
			&ts.fonts,
			Font_Entry {
				metrics   = measurement.font_metrics_proc(config.user_data),
				user_data = config.user_data,
			},
		)
		assert(ok)
	}
}

@(require_results)
glyph_metrics :: proc(ts: ^Text_System, font_id: int, r: rune) -> Codepoint_Metrics {
	assert(font_id >= 0 && font_id < small_array.len(ts.fonts), "font_id is out of range")
	font := small_array.get(ts.fonts, font_id)
	return ts.measurement.measure_codepoint_proc(r, font.user_data)
}

@(require_results)
font_line_height :: proc(ts: ^Text_System, font_id: int) -> f32 {
	assert(font_id >= 0 && font_id < small_array.len(ts.fonts), "font_id is out of range")
	return small_array.get(ts.fonts, font_id).metrics.line_height
}
