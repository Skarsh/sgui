package ui

import "core:container/small_array"
import "core:fmt"
import "core:log"
import "core:math"
import "core:mem"

import "../base"
import textpkg "../text"
import "../text/fixed_buffer"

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
	input:       ^base.Input,
	hot_id:      UI_Key,
	clicked_id:  UI_Key,
	pressed_id:  UI_Key,
	focused_id:  UI_Key,
	hovered_ids: small_array.Small_Array(ELEMENT_STACK_SIZE, UI_Key),
}

Hit_Result :: struct {
	clickable:     UI_Element_Ref,
	scrollable:    UI_Element_Ref,
	focusable:     UI_Element_Ref,
	hot_animation: UI_Element_Ref,
	hovered:       small_array.Small_Array(ELEMENT_STACK_SIZE, UI_Element_Ref),
}

// TODO(Thomas): @Perf - There for sure are some optimizations that can be done here
// instead of doing DFS on the entire element hierarchy.
@(require_results)
hit_test :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	pos: base.Vector2i32,
) -> Hit_Result {
	INTERACTIVE_FLAGS :: Capability_Flags {
		.Clickable,
		.Focusable,
		.Scrollable_X,
		.Scrollable_Y,
		.Hot_Animation,
	}

	// Step 1: Find the topmost blocking element under pos (front-to-back).
	top_hit := NIL_REF
	iter := make_tree_iterator(elements, root_ref, .Reverse_Pre_Order)
	ref, ok := next_tree_element(&iter)
	for ok && top_hit == NIL_REF {
		elem := get_element_ptr(elements, ref)
		in_bounds :=
			base.point_in_rect(pos, elem.clip_rect) &&
			base.point_in_rect(pos, element_rect(elements, ref))

		if in_bounds {
			flags := elem.config.capability_flags

			// Check if .Background has a visible fill (alpha > 0)
			// so transparent layout containers still let hits pass through
			has_visible_bg := false
			if .Background in flags {
				switch v in elem.config.background_fill {
				case base.Color:
					has_visible_bg = v.a > 0
				case base.Gradient:
					has_visible_bg = v.color_start.a > 0 || v.color_end.a > 0
				}
			}

			blocks :=
				(flags & INTERACTIVE_FLAGS) != {} ||
				.Image in flags ||
				.Shape in flags ||
				has_visible_bg

			if blocks {
				top_hit = ref
			}
		}

		if top_hit == NIL_REF {
			ref, ok = next_tree_element(&iter)
		}
	}

	// Step 2: Walk up top_hit's ancestor chain to resolve each capability.
	result: Hit_Result
	curr := top_hit
	hops := 0
	for curr != NIL_REF && hops < MAX_ELEMENTS {
		elem := get_element_ptr(elements, curr)
		in_bounds :=
			base.point_in_rect(pos, elem.clip_rect) &&
			base.point_in_rect(pos, element_rect(elements, curr))

		if in_bounds {

			push_ok := small_array.push_back(&result.hovered, curr)
			assert(push_ok, "hovered chain exceeded ELEMENT_STACK_SIZE")

			flags := elem.config.capability_flags

			if result.clickable == NIL_REF && .Clickable in flags {
				result.clickable = curr
			}

			if result.scrollable == NIL_REF && (.Scrollable_X in flags || .Scrollable_Y in flags) {
				result.scrollable = curr
			}

			if result.focusable == NIL_REF && .Focusable in flags {
				result.focusable = curr
			}

			if result.hot_animation == NIL_REF && .Hot_Animation in flags {
				result.hot_animation = curr
			}
		}

		curr = get_parent(elements^, curr)
		hops += 1
	}

	assert(hops < MAX_ELEMENTS, "cycle detected while climbing parents in hit_test")

	return result
}

update_interaction_ids :: proc(
	interaction: ^Interaction,
	elements: ^UI_Elements,
	hit_result: ^Hit_Result,
) {
	// Clear clicked id from previous frame
	interaction.clicked_id = {}

	small_array.clear(&interaction.hovered_ids)
	for ref in small_array.slice(&hit_result.hovered) {
		key := get_key(elements^, ref)
		if key != ui_key_null() {
			push_ok := small_array.push_back(&interaction.hovered_ids, key)
			assert(push_ok, "hovered_ids exceeded ELEMENT_STACK_SIZE")
		}
	}

	// hot_animation
	if hit_result.hot_animation != NIL_REF {
		interaction.hot_id = get_key(elements^, hit_result.hot_animation)
	} else {
		interaction.hot_id = {}
	}

	// TODO(Thomas): Needs to be expanded for right and middle mouse button too
	if base.is_mouse_pressed(interaction.input^, .Left) {
		// clickable
		if hit_result.clickable != NIL_REF {
			interaction.pressed_id = get_key(elements^, hit_result.clickable)
		} else {
			interaction.pressed_id = {}
		}

		// focusable
		if hit_result.focusable != NIL_REF {
			interaction.focused_id = get_key(elements^, hit_result.focusable)
		} else {
			interaction.focused_id = {}
		}
	}

	if base.is_mouse_released(interaction.input^, .Left) {
		if hit_result.clickable != NIL_REF &&
		   get_key(elements^, hit_result.clickable) == interaction.pressed_id {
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
		focused := get_element_ptr(ctx.elements, focused_ref)
		mouse_pos := base.Vec2{f32(it.input.mouse_pos.x), f32(it.input.mouse_pos.y)}
		text_layout := focused.text_layout_cache_entry.layout
		origin := text_origin(ctx.elements, focused_ref, text_layout)
		start_pos := mouse_pos - origin

		byte_pos := textpkg.text_layout_byte_pos_from_point(text_layout, start_pos)
		textpkg.text_cursor_set_caret(
			&focused.text_state,
			textpkg.Cursor_Set_Caret{byte_pos, !pressed},
		)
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
	focused := get_element_ptr(ctx.elements, focused_ref)
	state := &focused.text_state

	// Text Input
	if interaction.input.text_input.len > 0 {
		text := string(interaction.input.text_input.data[:interaction.input.text_input.len])

		text_buffer_error := textpkg.text_cursor_insert(state, textpkg.Cursor_Insert{text = text})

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
		state,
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
			state,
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
				state,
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
				state,
				interaction.input.clipboard_text_procs,
				frame_allocator,
			)

			if copy_error != nil {
				log.error("Failed to cut")
			} else if copied {
				textpkg.text_cursor_delete(state, textpkg.Cursor_Delete{translation = .Left})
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
		scrollable := get_element_ptr(elements, scrollable_ref)
		// Mouse wheel scrolling only makes sense in Y-axis
		if .Scrollable_Y in scrollable.config.capability_flags {
			if math.abs(interaction.input.scroll_delta.y) > 0 {
				// TODO(Thomas): This should probably be per element
				SCROLL_SPEED :: 30.0
				offset_delta := f32(interaction.input.scroll_delta.y) * SCROLL_SPEED

				scrollable.scroll_region.target_offset.y = math.clamp(
					scrollable.scroll_region.target_offset.y - offset_delta,
					0,
					scrollable.scroll_region.max_offset.y,
				)
			}
		}
	}
}

tween_animations :: proc(
	interaction: ^Interaction,
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	dt: f32,
) {
	FADE_SEC :: 0.2
	rate := (dt / FADE_SEC)

	iter := make_tree_iterator(elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		elem := get_element_ptr(elements, ref)
		if elem.key != ui_key_null() {

			flags := elem.config.capability_flags

			if .Hot_Animation in flags {
				if elem.key == interaction.hot_id || elem.key == interaction.pressed_id {
					elem.hot = math.clamp(elem.hot + rate, 0, 1)
				} else {
					elem.hot = math.clamp(elem.hot - rate, 0, 1)
				}
			}

			if .Active_Animation in flags {
				if elem.key == interaction.pressed_id {
					elem.active = math.clamp(elem.active + rate, 0, 1)
				} else {
					elem.active = math.clamp(elem.active - rate, 0, 1)
				}
			}
		}
	}
}

process_interaction :: proc(ctx: ^Context) {
	// find hits
	mouse_pos := ctx.interaction.input.mouse_pos
	hit_result := hit_test(ctx.elements, ctx.root_element_ref, mouse_pos)

	// update interaction ids, e.g. hot, pressed, focused
	update_interaction_ids(&ctx.interaction, ctx.elements, &hit_result)

	if ctx.interaction.focused_id != ui_key_null() {
		if focused_ref, found := find_element_by_key(ctx.elements^, ctx.interaction.focused_id);
		   found {
			focused := get_element_ptr(ctx.elements, focused_ref)
			if focused.last_frame_idx == ctx.frame_idx &&
			   .Selectable in focused.config.capability_flags &&
			   focused.text_state.variant != nil {
				dispatch_mouse_to_focused(ctx, focused_ref)
				dispatch_keyboard_to_focused(ctx, focused_ref)
			}
		}
	}

	apply_scroll(&ctx.interaction, ctx.elements, hit_result.scrollable)

	tween_animations(&ctx.interaction, ctx.elements, ctx.root_element_ref, ctx.dt)
}

build_comm :: proc(
	interaction: ^Interaction,
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
) -> Comm {
	elem := get_element_ptr(elements, ref)

	// The interaction ids use the null key to mean "nothing", so a null-key
	// element would match them when there is no interaction at all, so we only
	// set the element ref and leave the rest cleared.
	if elem.key == ui_key_null() {
		return Comm{element_ref = ref}
	}

	is_hovered := false
	for hovered_id in small_array.slice(&interaction.hovered_ids) {
		if hovered_id == elem.key {
			is_hovered = true
		}
	}

	is_pressed := elem.key == interaction.pressed_id
	is_focused := elem.key == interaction.focused_id
	is_clicked := elem.key == interaction.clicked_id

	return Comm {
		element_ref = ref,
		held = is_pressed,
		clicked = is_clicked,
		active = is_focused,
		hovering = is_hovered,
		hot = base.approx_equal(elem.hot, 1.0, EPSILON),
	}
}
