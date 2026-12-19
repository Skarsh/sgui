package text

// Font-agnostic vertical font metrics
Font_Metrics :: struct {
	ascent:      f32,
	descent:     f32,
	line_height: f32,
}

// TODO(Thomas): This is very temporary, and should be replaced by glyph type eventually
// Font-agnostic codepoint metrics
Codepoint_Metrics :: struct {
	width:        f32,
	left_bearing: f32,
}

// Function pointer for vertical font metrics
Font_Metrics_Proc :: proc(user_data: rawptr) -> Font_Metrics

// Function pointer for glyph measurement
Measure_Codepoint_Proc :: proc(codepoint: rune, user_data: rawptr) -> Codepoint_Metrics

Text_Measurement :: struct {
	font_metrics_proc:      Font_Metrics_Proc,
	measure_codepoint_proc: Measure_Codepoint_Proc,
}
