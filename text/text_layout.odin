package text

import "core:mem"
import "core:unicode"
import "core:unicode/utf8"

import base "../base"

Text_Wrap_Mode :: enum {
	None,
	Truncate,
	Wrap,
}

// Range is in bytes
Text_Run :: struct {
	range: base.Range,
}

Paragraph :: struct {
	text_range:     base.Range,
	text_run_range: base.Range,
	glyph_range:    base.Range,
}

Text_Style :: struct {
	font_id:   int,
	font_size: f32,
	color:     base.Color,
}

// TODO(Thomas): Is Style_Span or Style_Run a better name?
Style_Range :: struct {
	style:      Text_Style,
	text_range: base.Range,
}

// TODO(Thomas): codepoint isn't really a rune, this should probably be something else.
// Not sure what yet though.
Glyph :: struct {
	codepoint:  rune,
	byte_range: base.Range,
	metrics:    Codepoint_Metrics,
}

Linebreak_Kind :: enum {
	Word,
	Hyphen,
	Grapheme_Cluster,
}

// TODO(Thomas): Should this be a byte range instead, e.g. for Grapheme_Cluster in the future.
Linebreak_Candidate :: struct {
	kind:      Linebreak_Kind,
	glyph_idx: int,
}

Positioned_Row :: struct {
	pos:           base.Vec2,
	// The size of the visual content (width without trailing whitespace)
	size:          base.Vec2,
	// The width of the row, counting trailing whitespace
	advance_width: f32,
	glyph_range:   base.Range,
}

Text_Layout :: struct {
	size:   base.Vec2,
	rows:   []Positioned_Row,
	glyphs: []Glyph,
}

Shape_Params :: struct {
	text_hash: u64,
	font_id:   int,
}

Shaped_Text :: struct {
	intrinsic_size:       base.Vec2,
	line_height:          f32,
	paragraphs:           []Paragraph,
	glyphs:               []Glyph,
	linebreak_candidates: []Linebreak_Candidate,
}

Wrap_Params :: struct {
	available_width: f32,
	alignment_x:     base.Alignment_X,
	wrap_mode:       Text_Wrap_Mode,
}

deinit_text_layout :: proc(layout: ^Text_Layout, allocator: mem.Allocator) {
	delete(layout.rows, allocator)
	delete(layout.glyphs, allocator)
	layout^ = {}
}

@(require_results)
count_paragraphs :: proc(text: string) -> (count: int) {
	if len(text) > 0 {
		count = 1
		for b, i in transmute([]u8)text {
			if b == '\n' && i + 1 < len(text) {
				count += 1
			}
		}
	}
	return
}

paragraph_segmentation :: proc(text: string, paragraphs: []Paragraph) {
	byte_pos := 0
	start := 0
	idx := 0
	for byte_pos < len(text) {
		r, width := utf8.decode_rune_in_string(text[byte_pos:])
		assert(width > 0)

		byte_pos += width

		if r == '\n' {
			paragraphs[idx] = Paragraph {
				text_range = {start = start, end = byte_pos},
			}
			start = byte_pos
			idx += 1
		}

	}

	if start < byte_pos {
		paragraphs[idx] = Paragraph {
			text_range = {start = start, end = len(text)},
		}
		idx += 1
	}
	assert(idx == len(paragraphs))
}


// TODO(Thomas): Better name?
style_analysis :: proc(paragraphs: []Paragraph, text_runs: []Text_Run) {
	// TODO(Thomas): This looks a little dumb right now, but sets us up for being able
	// to deal with multiple Text_Runs in a single paragraph later.
	assert(len(text_runs) == len(paragraphs))
	for &paragraph, i in paragraphs {
		text_runs[i] = Text_Run {
			range = paragraph.text_range,
		}
		paragraph.text_run_range = {
			start = i,
			end   = i + 1,
		}
	}
}

// TODO(Thomas): We won't really do anything here to begin with I think.
// We'll try to stub it out though, so the pipeline and data types is right.
bidi_analysis :: proc() {}

// TODO(Thomas): Should aim for having actual correct clusters even for simple v0 version,
// but might prove hard without actual shaping library.
shaping :: proc(
	text: string,
	paragraphs: []Paragraph,
	text_runs: []Text_Run,
	glyphs: []Glyph,
	ts: ^Text_System,
	font_id: int,
) -> (
	max_paragraph_width: f32,
) {
	glyph_start := 0
	glyph_idx := 0
	for &paragraph in paragraphs {
		paragraph_width: f32 = 0
		runs := text_runs[paragraph.text_run_range.start:paragraph.text_run_range.end]
		for run in runs {
			sub := text[run.range.start:run.range.end]
			// TODO(Thomas): We emit one glyph per rune here. Real shaping needs grapheme
			// clusters and ligatures, where runes and glyphs are not one to one.
			for r, i in sub {

				byte_start := run.range.start + i
				byte_end := byte_start + utf8.rune_size(r)

				codepoint_metrics := glyph_metrics(ts, font_id, r)
				glyphs[glyph_idx] = Glyph {
					codepoint = r,
					byte_range = {start = byte_start, end = byte_end},
					metrics = codepoint_metrics,
				}

				paragraph_width += codepoint_metrics.width
				glyph_idx += 1
			}
		}
		max_paragraph_width = max(paragraph_width, max_paragraph_width)
		paragraph.glyph_range = base.Range {
			start = glyph_start,
			end   = glyph_idx,
		}
		glyph_start = glyph_idx
	}

	assert(glyph_idx == len(glyphs))
	return
}

@(private = "file")
@(require_results)
is_linebreak_candidate :: proc(r: rune) -> (kind: Linebreak_Kind, ok: bool) {
	if unicode.is_white_space(r) {
		return .Word, true
	}
	return {}, false
}

@(private = "file")
@(require_results)
count_linebreak_candidates :: proc(glyphs: []Glyph) -> (count: int) {
	for glyph in glyphs {
		if _, ok := is_linebreak_candidate(glyph.codepoint); ok {
			count += 1
		}
	}
	return
}

// TODO(Thomas): Implement other linebreak kinds too.
// TODO(Thomas): Think about whether Glyph is the right level here,
// grapheme clusters are the more correct version. This means that
// could / should happen before shaping, where we produce the Glyphs.
// Using glyph here now just makes it easy to have a pipeline setup
// that can replace the old text setup
find_linebreak_candidates :: proc(
	paragraphs: []Paragraph,
	glyphs: []Glyph,
	linebreak_candidates: []Linebreak_Candidate,
) {
	glyph_idx := 0
	idx := 0
	for paragraph in paragraphs {
		paragraph_glyphs := glyphs[paragraph.glyph_range.start:paragraph.glyph_range.end]
		for glyph in paragraph_glyphs {
			if kind, ok := is_linebreak_candidate(glyph.codepoint); ok {
				linebreak_candidates[idx] = Linebreak_Candidate {
					kind      = kind,
					glyph_idx = glyph_idx,
				}
				idx += 1
			}
			glyph_idx += 1
		}
	}
	assert(idx == len(linebreak_candidates))
}

// Produces the content_width (the width of the visual content without trailing whitespace),
// and the advance_width (the width of all the glyphs on the row, with trailing whitespace).
@(private)
measure_row_widths :: proc(glyphs: []Glyph) -> (content_width: f32, advance_width: f32) {
	for glyph in glyphs {
		advance_width += glyph.metrics.width
		if !unicode.is_white_space(glyph.codepoint) {
			content_width = advance_width
		}
	}

	return
}

// Sentinel width that means "no width constraint", used when measuring intrinsic size.
// TODO(Thomas): We could use a Maybe(f32) instead, so the no-constraint case is
// enforced by the type instead of a sentinel value.
UNBOUNDED_WIDTH :: max(f32)

@(private)
@(require_results)
calc_aligned_row_x_pos :: proc(
	alignment_x: base.Alignment_X,
	available_width: f32,
	row_width: f32,
) -> f32 {

	// Alignment needs a bounded width to align within. With no width constraint there
	// is no box edge, so we treat it as left aligned.
	if available_width == UNBOUNDED_WIDTH {
		return 0
	}

	row_x: f32
	switch alignment_x {
	case .Left:
	// Do nothing
	case .Center:
		row_x = (available_width - row_width) / 2
	case .Right:
		row_x = available_width - row_width
	}
	return row_x
}


// TODO(Thomas): Epsilon is for f32 accumulation error,
// the proper fix is integer/fixed-point glyph metrics (e.g. FreeType 26.6 or Pango units).
@(private = "file")
DEFAULT_EPSILON :: 0.001

@(require_results)
layout_rows_unwrapped :: proc(
	paragraphs: []Paragraph,
	glyphs: []Glyph,
	rows: []Positioned_Row,
	available_width: f32,
	line_height: f32,
	alignment_x: base.Alignment_X,
	text_wrap_mode: Text_Wrap_Mode,
	epsilon: f32,
) -> (
	row_count: int,
) {
	line_height_offset: f32 = 0
	row_count = 0
	for paragraph in paragraphs {
		row_range := paragraph.glyph_range

		if text_wrap_mode == .Truncate {
			width: f32 = 0
			for i in row_range.start ..< row_range.end {
				width += glyphs[i].metrics.width
				if width > available_width + epsilon {
					row_range.end = i
					break
				}
			}
		}

		content_width, advance_width := measure_row_widths(
			base.slice_from_range(glyphs, row_range),
		)
		row_x := calc_aligned_row_x_pos(alignment_x, available_width, content_width)
		rows[row_count] = Positioned_Row {
			pos           = {row_x, line_height_offset},
			size          = {content_width, line_height},
			advance_width = advance_width,
			glyph_range   = row_range,
		}
		row_count += 1

		line_height_offset += line_height
	}
	return
}

@(require_results)
layout_rows_wrapped :: proc(
	paragraphs: []Paragraph,
	glyphs: []Glyph,
	linebreak_candidates: []Linebreak_Candidate,
	rows: []Positioned_Row,
	available_width: f32,
	line_height: f32,
	alignment_x: base.Alignment_X,
	epsilon: f32,
) -> (
	row_count: int,
) {

	candidate_cursor := 0
	line_height_offset: f32 = 0
	row_count = 0

	for paragraph in paragraphs {
		row_start := paragraph.glyph_range.start
		row_width: f32 = 0
		break_candidate_idx := -1

		// Algorithm outline:
		// Greedily accumulate glyphs until we overflow the max width or run out of glyphs.
		// If we overflow, we look for the previous line break candidate
		// These are last whitespace before new word e.g. word wrapping, hyphens or grapheme cluster boundaries.

		for i in paragraph.glyph_range.start ..< paragraph.glyph_range.end {
			glyph := glyphs[i]

			// Keep track of the latest line break candidate
			for candidate_cursor < len(linebreak_candidates) &&
			    linebreak_candidates[candidate_cursor].glyph_idx <= i {
				candidate := linebreak_candidates[candidate_cursor]
				if candidate.glyph_idx == i {
					break_candidate_idx = i
				}
				candidate_cursor += 1
			}

			if row_width + glyph.metrics.width > available_width + epsilon {
				break_at_idx: int
				if break_candidate_idx >= row_start {
					break_at_idx = break_candidate_idx
				} else {
					break_at_idx = max(i - 1, row_start)
				}

				// Find the row widths
				content_width, advance_width := measure_row_widths(
					glyphs[row_start:break_at_idx + 1],
				)

				row_x := calc_aligned_row_x_pos(alignment_x, available_width, content_width)
				rows[row_count] = Positioned_Row {
					pos = {row_x, line_height_offset},
					size = {content_width, line_height},
					advance_width = advance_width,
					glyph_range = {start = row_start, end = break_at_idx + 1},
				}
				row_count += 1

				row_start = break_at_idx + 1
				line_height_offset += line_height

				row_width = 0
				for j in row_start ..= i {
					row_width += glyphs[j].metrics.width
				}
			} else {
				row_width += glyph.metrics.width
			}
		}

		if row_start < paragraph.glyph_range.end {
			content_width, advance_width := measure_row_widths(
				glyphs[row_start:paragraph.glyph_range.end],
			)

			row_x := calc_aligned_row_x_pos(alignment_x, available_width, content_width)
			rows[row_count] = Positioned_Row {
				pos = {row_x, line_height_offset},
				size = {content_width, line_height},
				advance_width = advance_width,
				glyph_range = {start = row_start, end = paragraph.glyph_range.end},
			}
			row_count += 1
			line_height_offset += line_height
		}
	}
	return
}

@(require_results)
layout_rows :: proc(
	paragraphs: []Paragraph,
	glyphs: []Glyph,
	linebreak_candidates: []Linebreak_Candidate,
	rows: []Positioned_Row,
	available_width: f32,
	line_height: f32,
	alignment_x: base.Alignment_X,
	text_wrap_mode: Text_Wrap_Mode,
	epsilon: f32 = DEFAULT_EPSILON,
) -> (
	row_count: int,
) {
	switch text_wrap_mode {
	case .None, .Truncate:
		row_count = layout_rows_unwrapped(
			paragraphs,
			glyphs,
			rows,
			available_width,
			line_height,
			alignment_x,
			text_wrap_mode,
			epsilon,
		)
	case .Wrap:
		row_count = layout_rows_wrapped(
			paragraphs,
			glyphs,
			linebreak_candidates,
			rows,
			available_width,
			line_height,
			alignment_x,
			epsilon,
		)
	}
	return
}

Text_Layout_Params :: struct {
	available_width: f32,
	font_id:         int,
	alignment_x:     base.Alignment_X,
	wrap_mode:       Text_Wrap_Mode,
}

Text_Layout_Cache_Entry :: struct {
	text_hash: u64,
	params:    Text_Layout_Params,
	layout:    Text_Layout,
}

deinit_shaped_text :: proc(shaped: ^Shaped_Text, allocator: mem.Allocator) {
	delete(shaped.paragraphs, allocator)
	delete(shaped.glyphs, allocator)
	delete(shaped.linebreak_candidates, allocator)
	shaped^ = {}
}

@(require_results)
shape_text :: proc(
	ts: ^Text_System,
	text: string,
	font_id: int,
	allocator: mem.Allocator,
	scratch_allocator: mem.Allocator,
) -> (
	shaped: Shaped_Text,
	alloc_err: mem.Allocator_Error,
) {
	line_height, line_height_ok := font_line_height(ts, font_id)
	assert(line_height_ok)

	paragraph_count := count_paragraphs(text)
	paragraphs: []Paragraph
	if paragraph_count > 0 {
		paragraphs = make([]Paragraph, paragraph_count, allocator) or_return
	}
	defer if alloc_err != .None {
		delete(paragraphs, allocator)
	}
	paragraph_segmentation(text, paragraphs)

	text_runs: []Text_Run
	if paragraph_count > 0 {
		text_runs = make([]Text_Run, paragraph_count, scratch_allocator) or_return
	}
	style_analysis(paragraphs, text_runs)

	glyphs: []Glyph
	rune_count := utf8.rune_count_in_string(text)
	if rune_count > 0 {
		glyphs = make([]Glyph, rune_count, allocator) or_return
	}
	defer if alloc_err != .None {
		delete(glyphs, allocator)
	}

	bidi_analysis()

	max_paragraph_width := shaping(text, paragraphs, text_runs, glyphs, ts, font_id)

	candidate_count := count_linebreak_candidates(glyphs)
	linebreak_candidates: []Linebreak_Candidate
	if candidate_count > 0 {
		linebreak_candidates = make([]Linebreak_Candidate, candidate_count, allocator) or_return
	}
	find_linebreak_candidates(paragraphs, glyphs, linebreak_candidates)

	intrinsic_size := base.Vec2{max_paragraph_width, f32(len(paragraphs)) * line_height}
	return Shaped_Text {
			intrinsic_size = intrinsic_size,
			line_height = line_height,
			paragraphs = paragraphs,
			glyphs = glyphs,
			linebreak_candidates = linebreak_candidates,
		},
		nil
}

@(require_results)
wrap_shaped_text :: proc(
	shaped: Shaped_Text,
	params: Wrap_Params,
	allocator: mem.Allocator,
	scratch_allocator: mem.Allocator,
) -> (
	layout: Text_Layout,
	alloc_err: mem.Allocator_Error,
) {
	rows: []Positioned_Row
	if len(shaped.glyphs) > 0 {
		rows_scratch := make([]Positioned_Row, len(shaped.glyphs), scratch_allocator) or_return
		row_count := layout_rows(
			shaped.paragraphs,
			shaped.glyphs,
			shaped.linebreak_candidates,
			rows_scratch,
			params.available_width,
			shaped.line_height,
			params.alignment_x,
			params.wrap_mode,
		)
		if row_count > 0 {
			if allocator == scratch_allocator {
				rows = rows_scratch[:row_count]
			} else {
				rows = make([]Positioned_Row, row_count, allocator) or_return
				copy(rows, rows_scratch[:row_count])
			}
		}
	}

	layout_size := base.Vec2{}
	for row in rows {
		layout_size.x = max(layout_size.x, row.size.x)
		layout_size.y += row.size.y
	}
	return Text_Layout{size = layout_size, rows = rows, glyphs = shaped.glyphs}, nil
}

layout_text :: proc(
	ts: ^Text_System,
	text: string,
	params: Text_Layout_Params,
	persistent_allocator: mem.Allocator,
	frame_allocator: mem.Allocator,
) -> (
	layout: Text_Layout,
	alloc_err: mem.Allocator_Error,
) {
	shaped := shape_text(ts, text, params.font_id, persistent_allocator, frame_allocator) or_return
	defer {
		delete(shaped.paragraphs, persistent_allocator)
		delete(shaped.linebreak_candidates, persistent_allocator)
		if alloc_err != .None {
			delete(shaped.glyphs, persistent_allocator)
		}
	}

	wrap_params := Wrap_Params {
		available_width = params.available_width,
		alignment_x     = params.alignment_x,
		wrap_mode       = params.wrap_mode,
	}
	layout, alloc_err = wrap_shaped_text(shaped, wrap_params, persistent_allocator, frame_allocator)
	return
}

@(require_results)
text_layout_byte_pos_from_point :: proc(layout: Text_Layout, pos: base.Vec2) -> (byte_pos: int) {

	// Outline of the algorithm
	// Find y-offset / row that is closest to the pos.y
	// Find subslice of the row without trailing newline if there is any
	// Then walk the row to find the glyph that is closest to pos.x
	// Resolve whether to put byte pos on the start or end of the last glyph.

	if len(layout.rows) > 0 {
		// Find the closest row
		row_idx := len(layout.rows) - 1
		for row, i in layout.rows {
			if pos.y < row.pos.y + row.size.y {
				row_idx = i
				break
			}
		}

		// Find glyphs that are hittable, meaning remove trailing newline glyphs
		// since hit testing against them will not result in wanted byte pos.
		row := layout.rows[row_idx]
		row_glyphs := base.slice_from_range(layout.glyphs, row.glyph_range)
		// A trailing newline is a line boundary, so exclude it and the caret stays on this line.
		hit_glyphs := row_glyphs
		row_len := len(row_glyphs)
		if row_len > 0 {
			if row_glyphs[row_len - 1].codepoint == '\n' {
				hit_glyphs = row_glyphs[:row_len - 1]
			}

			// Walk the glyphs left to right and snap to whichever side of a glyph pos.x is closest to
			cursor_x := row.pos.x
			for glyph in hit_glyphs {
				// Using glyph.metrics.width / 2 to find which side of the glyph is closest
				if pos.x < cursor_x + glyph.metrics.width / 2 {
					return glyph.byte_range.start
				} else {
					cursor_x += glyph.metrics.width
				}
			}

			// pos.x is past the last hit glyph, so the caret goes to the line end
			if len(hit_glyphs) < row_len {
				// Byte pos is placed before the trailing newline, if there was any
				byte_pos = row_glyphs[row_len - 1].byte_range.start
			} else {
				// No trailing newline, byte pos is at the end.
				byte_pos = row_glyphs[row_len - 1].byte_range.end
			}
		}
	}

	return
}

@(require_results)
text_layout_caret_pos :: proc(
	layout: Text_Layout,
	byte_pos: int,
) -> (
	pos: base.Vec2,
	height: f32,
) {

	rows := layout.rows
	row_len := len(rows)
	if row_len > 0 {
		// Pick the row where the caret range holds byte_pos, clamping at the last row
		row_idx := row_len - 1

		// We find which row the byte_pos is in by checking against the byte_pos of the
		// last glyph, with handling of whether it's a trailing newline or not.
		for row, i in rows {
			row_glyphs := base.slice_from_range(layout.glyphs, row.glyph_range)

			caret_end := 0
			row_glyphs_len := len(row_glyphs)
			if row_glyphs_len > 0 {
				last := row_glyphs[row_glyphs_len - 1]
				if last.codepoint == '\n' {
					caret_end = last.byte_range.start
				} else {
					caret_end = last.byte_range.end
				}
			}

			// We know that since byte_pos <= caret_end, byte_pos must be on this row.
			if byte_pos <= caret_end {
				row_idx = i
				break
			}
		}

		row := rows[row_idx]

		// Walk the glyphs left-to-right, to the caret x position
		caret_x := row_x_at_byte(
			base.slice_from_range(layout.glyphs, row.glyph_range),
			row.pos.x,
			byte_pos,
		)

		return {caret_x, row.pos.y}, row.size.y
	}

	return
}

@(private = "file")
@(require_results)
row_x_at_byte :: proc(row_glyphs: []Glyph, row_x: f32, byte_pos: int) -> f32 {
	x := row_x
	for glyph in row_glyphs {
		if byte_pos <= glyph.byte_range.start {
			break
		}
		x += glyph.metrics.width
	}
	return x
}

// Only a non-collapsed selection is meaningful
@(require_results)
text_layout_row_selection_rect :: proc(
	layout: Text_Layout,
	row: Positioned_Row,
	selection: Selection,
) -> base.Rect_F32 {

	sel_start := selection_start(selection)
	sel_end := selection_end(selection)

	if sel_start != sel_end {
		row_glyphs := base.slice_from_range(layout.glyphs, row.glyph_range)
		row_glyphs_len := len(row_glyphs)

		if row_glyphs_len > 0 {
			row_start_byte := row_glyphs[0].byte_range.start
			last := row_glyphs[row_glyphs_len - 1]
			row_caret_end := last.byte_range.end

			// If the last glyph is a trailing newline, we put the caret right before it
			if last.codepoint == '\n' {
				row_caret_end = last.byte_range.start
			}

			// Clip the selection to the row byte span
			lo := max(sel_start, row_start_byte)
			hi := min(sel_end, row_caret_end)

			if lo < hi {
				x_lo := row_x_at_byte(row_glyphs, row.pos.x, lo)
				x_hi := row_x_at_byte(row_glyphs, row.pos.x, hi)

				return base.Rect_F32{x = x_lo, y = row.pos.y, w = x_hi - x_lo, h = row.size.y}
			}
		}
	}

	return {}
}

@(require_results)
measure_text_intrinsic :: proc(text: string, ts: ^Text_System, font_id: int) -> base.Vec2 {

	size := base.Vec2{}
	if len(text) > 0 {

		// TODO(Thomas): Do more error handling here when the line hegiht is not ok?
		line_height, line_height_ok := font_line_height(ts, font_id)
		assert(line_height_ok)

		row_width: f32

		for r in text {
			cm := glyph_metrics(ts, font_id, r)

			row_width += cm.width

			if r == '\n' {
				size.x = max(size.x, row_width)
				size.y += line_height
				row_width = 0
			}
		}

		// Final line if the text didn't end with a newline
		if row_width > 0 {
			size.x = max(size.x, row_width)
			size.y += line_height
		}
	}

	return size
}
