package text

import "core:mem"
import "core:unicode/utf8"

import gap_buffer "../gap_buffer"
import fixed_buffer "fixed_buffer"

Backing_Buffer :: union {
	gap_buffer.Gap_Buffer,
	fixed_buffer.Fixed_Buffer,
}

// Text_Buffer is meant to be an abstraction providing a simple text manipulation
// API on top of varying data structures e.g. Gap_Buffer, Rope etc.
Text_Buffer :: struct {
	buf: Backing_Buffer,
}

Text_Buffer_Error :: union #shared_nil {
	fixed_buffer.Fixed_Buffer_Error,
	mem.Allocator_Error,
}

@(require_results)
make_fixed_text_buffer :: proc(storage: []u8, initial: string = "") -> Text_Buffer {
	fb: fixed_buffer.Fixed_Buffer
	fixed_buffer.init_with_content(&fb, storage, transmute([]u8)initial)
	return Text_Buffer{buf = fb}
}


text_buffer_deinit :: proc(tb: ^Text_Buffer) {
	switch &buf in tb.buf {
	case gap_buffer.Gap_Buffer:
		gap_buffer.deinit(&buf)
	case fixed_buffer.Fixed_Buffer:
	// Nothing to free, the caller owns the storage
	}
}


text_buffer_clear :: proc(tb: ^Text_Buffer) {
	text_buffer_delete_range(tb, 0, text_buffer_byte_length(tb^))
}

@(require_results)
text_buffer_set :: proc(tb: ^Text_Buffer, content: string) -> Text_Buffer_Error {
	return text_buffer_replace_range(tb, 0, text_buffer_byte_length(tb^), content)
}

text_buffer_delete_range :: proc(tb: ^Text_Buffer, byte_pos: int, byte_count: int) {
	switch &buf in tb.buf {
	case gap_buffer.Gap_Buffer:
		gap_buffer.delete_range(&buf, byte_pos, byte_count)
	case fixed_buffer.Fixed_Buffer:
		fixed_buffer.delete_range(&buf, byte_pos, byte_count)
	}
}

@(require_results)
text_buffer_replace_range :: proc(
	tb: ^Text_Buffer,
	byte_start, byte_end: int,
	replacement: string,
) -> (
	err: Text_Buffer_Error,
) {
	current_len := text_buffer_byte_length(tb^)
	assert(0 <= byte_start && byte_start <= byte_end && byte_end <= current_len)

	removed_len := byte_end - byte_start
	replacement_len := len(replacement)
	new_len := current_len - removed_len + replacement_len

	switch &buf in tb.buf {
	case gap_buffer.Gap_Buffer:
		gap_buffer.reserve(&buf, new_len) or_return
		gap_buffer.delete_range(&buf, byte_start, removed_len)
		gap_buffer.insert_at(&buf, byte_start, replacement) or_return

	case fixed_buffer.Fixed_Buffer:
		if new_len <= fixed_buffer.capacity(buf) {
			fixed_buffer.delete_range(&buf, byte_start, removed_len)
			err = fixed_buffer.insert_at(&buf, byte_start, replacement)
		} else {
			err = fixed_buffer.Fixed_Buffer_Error.Buffer_Full
		}
	}

	return
}

@(require_results)
text_buffer_byte_length :: proc(tb: Text_Buffer) -> int {
	byte_len: int
	switch buf in tb.buf {
	case gap_buffer.Gap_Buffer:
		byte_len = gap_buffer.byte_length(buf)
	case fixed_buffer.Fixed_Buffer:
		byte_len = buf.len
	}
	return byte_len
}

@(require_results)
text_buffer_text :: proc(
	tb: Text_Buffer,
	allocator: mem.Allocator,
) -> (
	string,
	mem.Allocator_Error,
) {
	str: string
	alloc_err: mem.Allocator_Error
	switch buf in tb.buf {
	case gap_buffer.Gap_Buffer:
		str, alloc_err = gap_buffer.get_text(buf, allocator)
	case fixed_buffer.Fixed_Buffer:
		str = fixed_buffer.get_text(buf)
	}

	return str, alloc_err
}

@(require_results)
text_buffer_get_byte_at :: proc(tb: Text_Buffer, byte_idx: int) -> (u8, bool) {
	b: u8 = 0
	ok: bool = false
	switch buf in tb.buf {
	case gap_buffer.Gap_Buffer:
		b, ok = gap_buffer.get_byte_at(buf, byte_idx)
	case fixed_buffer.Fixed_Buffer:
		b, ok = fixed_buffer.get_byte_at(buf, byte_idx)
	}

	return b, ok
}

@(private)
@(require_results)
get_prev_rune :: proc(buf: Text_Buffer, byte_idx: int) -> (rune, int) {
	if byte_idx <= 0 {
		return 0, 0
	}

	start := byte_idx - 1
	for _ in 0 ..< utf8.UTF_MAX {
		if start < 0 {
			break
		}

		b, ok := text_buffer_get_byte_at(buf, start)
		assert(ok)

		if utf8.rune_start(b) {
			break
		}

		start -= 1
	}

	return peek_rune_at_byte_offset(buf, start)
}

@(private)
@(require_results)
peek_rune_at_byte_offset :: proc(tb: Text_Buffer, byte_idx: int) -> (rune, int) {
	r: rune = utf8.RUNE_ERROR
	width: int = 0
	switch buf in tb.buf {
	case gap_buffer.Gap_Buffer:
		r, width = gap_buffer.peek_rune_at(buf, byte_idx)
	case fixed_buffer.Fixed_Buffer:
		r, width = fixed_buffer.peek_rune_at(buf, byte_idx)
	}

	return r, width
}
