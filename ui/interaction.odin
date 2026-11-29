package ui

import "core:container/small_array"
import "core:fmt"
import "core:log"
import "core:math"
import "core:mem"

import "../base"
import textpkg "../text"
import "../text/fixed_buffer"

MAX_ANIMATABLE_ELEMENTS :: 64

Comm :: struct {
	element_ref: UI_Element_Ref,
	active:      bool,
	hot:         bool,
	clicked:     bool,
	held:        bool,
	hovering:    bool,
	text:        string,
}

Interaction :: struct {
	// input is owned by app
	input:                   ^base.Input,
	hot_id:                  UI_Key,
	clicked_id:              UI_Key,
	pressed_id:              UI_Key,
	focused_id:              UI_Key,
	animatable_element_refs: small_array.Small_Array(MAX_ANIMATABLE_ELEMENTS, UI_Element_Ref),
}

reset_interaction :: proc(interaction: ^Interaction) {
	small_array.clear(&interaction.animatable_element_refs)
}

Hit_Result :: struct {
	clickable:     UI_Element_Ref,
	scrollable:    UI_Element_Ref,
	focusable:     UI_Element_Ref,
	hot_animation: UI_Element_Ref,
}

// TODO(Thomas): @Perf - There for sure are some optimizations that can be done here
// instead of doing DFS on the entire element hierarchy.
@(require_results)
hit_test :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	pos: base.Vector2i32,
) -> Hit_Result {
	result: Hit_Result

	iter := make_tree_iterator(elements, root_ref, .Reverse_Post_Order)
	for ref in next_tree_element(&iter) {
		in_clip_rect := base.point_in_rect(pos, get_clip_rect(elements^, ref))
		in_element_rect := base.point_in_rect(pos, element_rect(elements^, ref))
		if in_clip_rect && in_element_rect {
			flags := get_config(elements^, ref).capability_flags

			if result.clickable == NIL_REF && .Clickable in flags {
				result.clickable = ref
			}

			if result.scrollable == NIL_REF && (.Scrollable_X in flags || .Scrollable_Y in flags) {
				result.scrollable = ref
			}

			if result.focusable == NIL_REF && .Focusable in flags {
				result.focusable = ref
			}

			if result.hot_animation == NIL_REF && .Hot_Animation in flags {
				result.hot_animation = ref
			}

			if result.clickable != NIL_REF &&
			   result.scrollable != NIL_REF &&
			   result.focusable != NIL_REF &&
			   result.hot_animation != NIL_REF {
				break
			}
		}
	}

	return result
}

update_interaction_ids :: proc(
	interaction: ^Interaction,
	elements: UI_Elements,
	hit_result: Hit_Result,
) {
	// Clear clicked id from previous frame
	interaction.clicked_id = {}

	// hot_animation
	if hit_result.hot_animation != NIL_REF {
		interaction.hot_id = get_key(elements, hit_result.hot_animation)
	} else {
		interaction.hot_id = {}
	}

	// TODO(Thomas): Needs to be expanded for right and middle mouse button too
	if base.is_mouse_pressed(interaction.input^, .Left) {
		// clickable
		if hit_result.clickable != NIL_REF {
			interaction.pressed_id = get_key(elements, hit_result.clickable)
		} else {
			interaction.pressed_id = {}
		}

		// focusable
		if hit_result.focusable != NIL_REF {
			interaction.focused_id = get_key(elements, hit_result.focusable)
		} else {
			interaction.focused_id = {}
		}
	}

	if base.is_mouse_released(interaction.input^, .Left) {
		if hit_result.clickable != NIL_REF &&
		   get_key(elements, hit_result.clickable) == interaction.pressed_id {
			interaction.clicked_id = interaction.pressed_id
		}
		interaction.pressed_id = {}
	}
}

dispatch_mouse_to_focused :: proc(ctx: ^Context, focused_ref: UI_Element_Ref) {
	it := &ctx.interaction

	// Press sets the caret (collapsing the selection),
	// holding / dragging extends it.
	pressed := base.is_mouse_pressed(it.input^, .Left)
	held := base.is_mouse_down(it.input^, .Left)

	if pressed || held {
		mouse_pos := base.Vec2{f32(it.input.mouse_pos.x), f32(it.input.mouse_pos.y)}
		text_layout := get_text_layout_cache_entry(ctx.elements^, focused_ref).layout
		origin := text_origin(ctx.elements^, focused_ref, text_layout)
		start_pos := mouse_pos - origin

		byte_pos := textpkg.text_layout_byte_pos_from_point(text_layout, start_pos)

		state := get_text_state(ctx.elements^, focused_ref)
		textpkg.text_cursor_set_caret(&state, textpkg.Cursor_Set_Caret{byte_pos, !pressed})
		set_text_state(ctx.elements, focused_ref, state)
	}
}

@(private)
@(require_results)
copy_selection_to_clipboard :: proc(
	state: ^textpkg.Text_State,
	clipboard: base.Clipboard_Text_Procs,
	allocator: mem.Allocator,
) -> (
	copied: bool,
	error: base.Clipboard_Error,
) {
	selection := state.selection
	start := textpkg.selection_start(selection)
	end := textpkg.selection_end(selection)

	// Selection is collapsed, so have nothing to copy
	if start == end {
		return false, nil
	}

	text, text_error := textpkg.text_cursor_get_text(state, allocator)
	if text_error != .None {
		return false, text_error
	}

	clipboard_error := clipboard.set_clipboard_text_proc(text[start:end], allocator)
	if clipboard_error != nil {
		return false, clipboard_error
	}

	return true, nil
}

// TODO(Thomas): Find a better way than just pass the frame_allocator here?
// TODO(Thomas): Clean up error handling here, it's a little messy.
// TODO(Thomas): @Speed This runs every frame when an element is focused, which most likely is wasteful
dispatch_keyboard_to_focused :: proc(ctx: ^Context, focused_ref: UI_Element_Ref) {
	interaction := &ctx.interaction
	frame_allocator := ctx.frame_allocator

	state := get_text_state(ctx.elements^, focused_ref)
	defer set_text_state(ctx.elements, focused_ref, state)

	// Text Input
	if interaction.input.text_input.len > 0 {
		text := string(interaction.input.text_input.data[:interaction.input.text_input.len])

		text_buffer_error := textpkg.text_cursor_insert(&state, textpkg.Cursor_Insert{text = text})

		switch text_buffer_error {
		case fixed_buffer.Fixed_Buffer_Error.None, .Buffer_Full:
		case mem.Allocator_Error.None:
		case:
			panic(fmt.tprintf("Error when inserting text into text buffer: %v", text_buffer_error))
		}
	}

	// Key handling
	keymod := interaction.input.keymod_down_bits
	keys := interaction.input.key_pressed_bits

	clipboard_command, text_handle_keys_error := textpkg.text_cursor_handle_keys(
		&state,
		keys,
		keymod,
	)

	switch text_handle_keys_error {
	// Fixed buffer errors should be ignored
	case fixed_buffer.Fixed_Buffer_Error.None, .Buffer_Full:
	case mem.Allocator_Error.None:
	case:
		panic(fmt.tprintf("Error when trying handling keys: %v", text_handle_keys_error))
	}

	switch clipboard_command {
	case .None:
	case .Copy:
		_, copy_error := copy_selection_to_clipboard(
			&state,
			interaction.input.clipboard_text_procs,
			frame_allocator,
		)

		if copy_error != nil {
			log.error("Could not copy selection: ", copy_error)
		}

	case .Paste:
		// TODO(Thomas): This can cause OOM for the frame_allocator if copying
		// very large text. We can think about using a fallback strategy of
		// persistent allocator or some general purpose allocator in those cases
		// when it has first failed with the frame allocator
		text_to_paste, clipboard_error :=
			interaction.input.clipboard_text_procs.get_clipboard_text_proc(frame_allocator)
		if clipboard_error == nil {
			// We don't crash just because someone tries to copy paste very large text
			text_insert_err := textpkg.text_cursor_insert(
				&state,
				textpkg.Cursor_Insert{text = text_to_paste},
			)
			switch text_insert_err {
			case fixed_buffer.Fixed_Buffer_Error.None, mem.Allocator_Error.None:
			case .Buffer_Full:
				log.error("Cannot paste because fixed buffer is full error:", text_insert_err)
			case .Out_Of_Memory:
				log.error("Cannot paste because of Out Of Memory error:", text_insert_err)
			case:
				panic(fmt.tprintf("Unexpected error, cannot proceed: %v", text_insert_err))
			}
		} else {
			log.error("Failed to get clipboard text")
		}

	case .Cut:
		// Cut should not work for read-only text, just be a no-op
		switch _ in state.variant {
		case textpkg.Text_Edit_State:
			copied, copy_error := copy_selection_to_clipboard(
				&state,
				interaction.input.clipboard_text_procs,
				frame_allocator,
			)

			if copy_error != nil {
				log.error("Failed to cut")
			} else if copied {
				textpkg.text_cursor_delete(&state, textpkg.Cursor_Delete{translation = .Left})
			}
		case textpkg.Text_Read_Only_State:
		// no-op
		}
	}
}

apply_scroll :: proc(
	interaction: ^Interaction,
	elements: ^UI_Elements,
	scrollable_ref: UI_Element_Ref,
) {
	if scrollable_ref != NIL_REF {
		// Mouse wheel scrolling only makes sense in Y-axis
		flags := get_config(elements^, scrollable_ref).capability_flags
		if .Scrollable_Y in flags {
			if math.abs(interaction.input.scroll_delta.y) > 0 {
				// TODO(Thomas): This should probably be per element
				SCROLL_SPEED :: 30.0
				offset_delta := f32(interaction.input.scroll_delta.y) * SCROLL_SPEED

				scroll_region := get_scroll_region(elements^, scrollable_ref)
				scroll_region.target_offset.y = math.clamp(
					scroll_region.target_offset.y - offset_delta,
					0,
					scroll_region.max_offset.y,
				)
				set_scroll_region(elements, scrollable_ref, scroll_region)
			}
		}
	}
}

// TODO(Thomas): Think about using a get accessor to just get the element to retrieve
// fields like key, config and hot here, so do not have to call get accessor unnecessarily.
tween_animations :: proc(interaction: ^Interaction, elements: ^UI_Elements, dt: f32) {
	FADE_SEC :: 0.2
	rate := (dt / FADE_SEC)

	for ref in small_array.slice(&interaction.animatable_element_refs) {
		key := get_key(elements^, ref)
		config := get_config(elements^, ref)
		flags := config.capability_flags
		hot := get_hot(elements^, ref)
		active := get_active(elements^, ref)

		if .Hot_Animation in flags {
			if key == interaction.hot_id || key == interaction.pressed_id {
				set_hot(elements, ref, math.clamp(hot + rate, 0, 1))
			} else {
				set_hot(elements, ref, math.clamp(hot - rate, 0, 1))
			}
		}

		if .Active_Animation in flags {
			if key == interaction.pressed_id {
				set_active(elements, ref, math.clamp(active + rate, 0, 1))
			} else {
				set_active(elements, ref, math.clamp(active - rate, 0, 1))
			}
		}
	}
}

process_interaction :: proc(ctx: ^Context) {
	// find hits
	mouse_pos := ctx.interaction.input.mouse_pos
	hit_result := hit_test(ctx.elements, ctx.root_element_ref, mouse_pos)

	// update interaction ids, e.g. hot, pressed, focused
	update_interaction_ids(&ctx.interaction, ctx.elements^, hit_result)

	if ctx.interaction.focused_id != ui_key_null() {
		if focused_ref, found := find_element_by_key(ctx.elements^, ctx.interaction.focused_id);
		   found &&
		   get_last_frame_idx(ctx.elements^, focused_ref) == ctx.frame_idx &&
		   .Selectable in get_config(ctx.elements^, focused_ref).capability_flags &&
		   get_text_state(ctx.elements^, focused_ref).variant != nil {
			dispatch_mouse_to_focused(ctx, focused_ref)
			dispatch_keyboard_to_focused(ctx, focused_ref)
		}
	}

	apply_scroll(&ctx.interaction, ctx.elements, hit_result.scrollable)

	tween_animations(&ctx.interaction, ctx.elements, ctx.dt)
}

// TODO(Thomas): Think about using a get accessor to just get the element to retrieve
// fields like key, config and hot here, so do not have to call get accessor unnecessarily.
build_comm :: proc(
	interaction: ^Interaction,
	elements: UI_Elements,
	ref: UI_Element_Ref,
) -> Comm {
	// The interaction ids use the null key to mean "nothing", so a null-key
	// element would match them when there is no interaction at all, so we only
	// set the element ref and leave the rest cleared.
	key := get_key(elements, ref)
	if key == ui_key_null() {
		return Comm{element_ref = ref}
	}

	is_hot := key == interaction.hot_id
	is_pressed := key == interaction.pressed_id
	is_focused := key == interaction.focused_id
	is_clicked := key == interaction.clicked_id

	config := get_config(elements, ref)
	flags := config.capability_flags

	if .Hot_Animation in flags || .Active_Animation in flags {
		small_array.append_elem(&interaction.animatable_element_refs, ref)
	}

	hot := get_hot(elements, ref)

	return Comm {
		element_ref = ref,
		held = is_pressed,
		clicked = is_clicked,
		active = is_focused,
		hovering = is_hot || is_pressed,
		hot = base.approx_equal(hot, 1.0, EPSILON),
	}
}
