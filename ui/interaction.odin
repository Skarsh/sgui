package ui

import "core:container/small_array"
import "core:fmt"
import "core:log"
import "core:math"
import "core:mem"

import "../base"
import textpkg "../text"
import "../text/fixed_buffer"

DOUBLE_CLICK_TIME_NS :: 400_000_000
DOUBLE_CLICK_MAX_DIST :: 5

@(private = "file")
TRACKED_MOUSE_BUTTONS :: [3]base.Mouse_Button{.Left, .Right, .Middle}

Comm :: struct {
	element_ref:    UI_Element_Ref,
	active:         bool,
	hot:            bool,
	clicked:        bool,
	held:           bool,
	right_clicked:  bool,
	right_held:     bool,
	middle_clicked: bool,
	middle_held:    bool,
	double_clicked: bool,
	hovering:       bool,
	changed:        bool,
	drag_delta:     base.Vec2,
	text:           string,
}

Interaction :: struct {
	// input is owned by app
	input:              ^base.Input,
	hot_id:             UI_Key,
	clicked_ids:        [base.Mouse_Button]UI_Key,
	pressed_ids:        [base.Mouse_Button]UI_Key,
	double_clicked_id:  UI_Key,
	last_click_id:      UI_Key,
	last_click_time_ns: u64,
	last_click_pos:     base.Vector2i32,
	key_pressed_id:     UI_Key,
	focused_id:         UI_Key,
	focus_visible:      bool,
	hovered_ids:        small_array.Small_Array(ELEMENT_STACK_SIZE, UI_Key),
	drag_grab_offset:   f32,

	// Input capture state for the current frame
	wants_mouse:        bool,
	wants_keyboard:     bool,
	wants_text_input:   bool,
}

@(require_results)
wants_mouse :: proc(ctx: ^Context) -> bool {
	return ctx.interaction.wants_mouse
}

@(require_results)
wants_keyboard :: proc(ctx: ^Context) -> bool {
	return ctx.interaction.wants_keyboard
}

@(require_results)
wants_text_input :: proc(ctx: ^Context) -> bool {
	return ctx.interaction.wants_text_input
}

@(private = "file")
@(require_results)
find_live_element_ref :: proc(ctx: ^Context, key: UI_Key) -> (ref: UI_Element_Ref, ok: bool) {
	if found_ref, found := find_element_by_key(ctx.elements, key); found {
		candidate := get_element_ptr(&ctx.elements, found_ref)
		if candidate.last_frame_idx == ctx.frame_idx {
			ref = found_ref
			ok = true
		}
	}
	return
}

@(private)
update_keyboard_capture :: proc(ctx: ^Context) {
	interaction := &ctx.interaction

	is_editable := false
	is_selectable_text := false

	if focused_ref, ok := find_live_element_ref(ctx, interaction.focused_id); ok {
		focused := get_element_ptr(&ctx.elements, focused_ref)
		if .Selectable in focused.config.capability_flags {
			switch _ in focused.text_state.variant {
			case textpkg.Text_Edit_State:
				is_editable = true
				is_selectable_text = true
			case textpkg.Text_Read_Only_State:
				is_selectable_text = true
			}
		}
	} else {
		interaction.focused_id = {}
		interaction.focus_visible = false
		interaction.key_pressed_id = {}
	}

	interaction.wants_text_input = is_editable
	interaction.wants_keyboard = is_selectable_text || interaction.focus_visible
}

@(private)
prune_stale_interaction :: proc(ctx: ^Context) {
	interaction := &ctx.interaction

	for btn in TRACKED_MOUSE_BUTTONS {
		if _, ok := find_live_element_ref(ctx, interaction.pressed_ids[btn]); !ok {
			interaction.pressed_ids[btn] = {}
		}
	}
	if _, ok := find_live_element_ref(ctx, interaction.hot_id); !ok {
		interaction.hot_id = {}
	}
	if _, ok := find_live_element_ref(ctx, interaction.last_click_id); !ok {
		interaction.last_click_id = {}
	}

	update_keyboard_capture(ctx)
}

dispatch_mouse_to_focused :: proc(ctx: ^Context, focused_ref: UI_Element_Ref) {
	it := &ctx.interaction

	// Press sets the caret (collapsing the selection),
	// holding / dragging extends it.
	pressed := base.is_mouse_pressed(it.input^, .Left)
	held := base.is_mouse_down(it.input^, .Left)

	if pressed || held {
		focused := get_element_ptr(&ctx.elements, focused_ref)
		mouse_pos := base.Vec2{f32(it.input.mouse_pos.x), f32(it.input.mouse_pos.y)}
		text_layout := focused.text_layout_cache_entry.layout
		origin := text_origin(&ctx.elements, focused_ref, text_layout)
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
	focused := get_element_ptr(&ctx.elements, focused_ref)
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
	keys := interaction.input.key_pressed_bits | interaction.input.key_repeated_bits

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
			log.error("Failed to get clipboard text: ", clipboard_error)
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
				log.error("Failed to cut: ", copy_error)
			} else if copied {
				textpkg.text_cursor_delete(state, textpkg.Cursor_Delete{translation = .Left})
			}
		case textpkg.Text_Read_Only_State:
		// no-op
		}
	}
}

@(private = "file")
cycle_focus :: proc(ctx: ^Context, reverse: bool) {
	elements := &ctx.elements
	interaction := &ctx.interaction

	first, last, prev, next: UI_Key
	found_current := false

	iter := make_tree_iterator(elements, ctx.root_element_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		elem := get_element_ptr(elements, ref)
		if elem.key != ui_key_null() && .Focusable in elem.config.capability_flags {
			if first == ui_key_null() {
				first = elem.key
			}
			if found_current && next == ui_key_null() {
				next = elem.key
			}
			if elem.key == interaction.focused_id {
				found_current = true
				prev = last
			}
			last = elem.key
		}
	}

	if reverse {
		interaction.focused_id = prev if prev != ui_key_null() else last
	} else {
		interaction.focused_id = next if next != ui_key_null() else first
	}
	interaction.focus_visible = interaction.focused_id != ui_key_null()
}

// Return clicks on press and stays held while down. Space holds on down and clicks on release.
@(private)
apply_keyboard_activation :: proc(ctx: ^Context, elem: ^UI_Element) {
	if elem.last_comm.active && ctx.interaction.focus_visible {
		input := ctx.interaction.input^
		key_pressed_id := &ctx.interaction.key_pressed_id

		if key_pressed_id^ != elem.key {
			if base.is_key_pressed(input, .Return) {
				key_pressed_id^ = elem.key
				elem.last_comm.clicked = true
			} else if base.is_key_pressed(input, .Space) {
				key_pressed_id^ = elem.key
			}
		}

		if key_pressed_id^ == elem.key {
			space_released := base.is_key_released(input, .Space)
			return_released := base.is_key_released(input, .Return)
			key_down := base.is_key_down(input, .Space) || base.is_key_down(input, .Return)

			if !space_released && !return_released && key_down {
				elem.last_comm.held = true
			} else {
				if space_released {
					elem.last_comm.clicked = true
				}
				key_pressed_id^ = {}
			}
		}
	}
}

process_interaction :: proc(ctx: ^Context) {
	INTERACTIVE_FLAGS :: Capability_Flags{.Clickable, .Focusable, .Hot_Animation}

	interaction := &ctx.interaction
	elements := &ctx.elements
	root_ref := ctx.root_element_ref
	mouse_pos := interaction.input.mouse_pos

	// Step 1: Find the topmost blocking element under mouse_pos (front-to-back).
	top_hit := NIL_REF
	hit_iter := make_tree_iterator(elements, root_ref, .Reverse_Pre_Order)
	hit_ref, hit_ok := next_tree_element(&hit_iter)
	for hit_ok && top_hit == NIL_REF {
		elem := get_element_ptr(elements, hit_ref)
		in_bounds :=
			base.point_in_rect(mouse_pos, elem.clip_rect) &&
			base.point_in_rect(mouse_pos, element_rect(elements, hit_ref))

		if in_bounds {
			flags := elem.config.capability_flags
			content := elem.config.content_flags

			has_key := elem.key != ui_key_null()
			has_visible_bg := base.fill_is_visible(elem.config.background_fill)

			blocks :=
				(has_key && (flags & INTERACTIVE_FLAGS) != {}) ||
				elem.config.scroll != {} ||
				.Image in content ||
				.Shape in content ||
				has_visible_bg

			if blocks {
				top_hit = hit_ref
			}
		}

		if top_hit == NIL_REF {
			hit_ref, hit_ok = next_tree_element(&hit_iter)
		}
	}

	// Step 2: Walk up top_hit's ancestor chain to collect hovered_ids and resolve capabilities.
	small_array.clear(&interaction.hovered_ids)
	clickable_key: UI_Key
	focusable_key: UI_Key
	hot_key: UI_Key
	scrollable_ref := NIL_REF

	curr := top_hit
	hops := 0
	max_hops := len(elements.elements)
	for curr != NIL_REF && hops < max_hops {
		elem := get_element_ptr(elements, curr)
		in_bounds :=
			base.point_in_rect(mouse_pos, elem.clip_rect) &&
			base.point_in_rect(mouse_pos, element_rect(elements, curr))

		if in_bounds {
			if elem.key != ui_key_null() {
				push_ok := small_array.push_back(&interaction.hovered_ids, elem.key)
				assert(push_ok, "hovered_ids exceeded ELEMENT_STACK_SIZE")

				flags := elem.config.capability_flags

				if clickable_key == ui_key_null() && .Clickable in flags {
					clickable_key = elem.key
				}

				if focusable_key == ui_key_null() && .Focusable in flags {
					focusable_key = elem.key
				}

				if hot_key == ui_key_null() && .Hot_Animation in flags {
					hot_key = elem.key
				}
			}

			if scrollable_ref == NIL_REF && elem.config.scroll != {} {
				scrollable_ref = curr
			}
		}

		curr = get_parent(elements^, curr)
		hops += 1
	}

	assert(hops < max_hops, "cycle detected while climbing parents in process_interaction")

	// Step 3: Update interaction ids (hot, pressed, focused, clicked, double-clicked).
	input := interaction.input
	was_pressed := interaction.pressed_ids != {}
	interaction.hot_id = hot_key
	interaction.clicked_ids = {}
	interaction.double_clicked_id = {}

	if base.is_mouse_pressed(input^, .Left) {
		interaction.focus_visible = false
		interaction.focused_id = focusable_key
	}

	for btn in TRACKED_MOUSE_BUTTONS {
		if base.is_mouse_pressed(input^, btn) {
			interaction.pressed_ids[btn] = clickable_key
		}
		if base.is_mouse_released(input^, btn) {
			if clickable_key != ui_key_null() && clickable_key == interaction.pressed_ids[btn] {
				interaction.clicked_ids[btn] = clickable_key
			}
			interaction.pressed_ids[btn] = {}
		}
	}

	if left_clicked := interaction.clicked_ids[.Left]; left_clicked != ui_key_null() {
		within_time :=
			ctx.total_ns >= interaction.last_click_time_ns &&
			ctx.total_ns - interaction.last_click_time_ns <= DOUBLE_CLICK_TIME_NS
		delta := mouse_pos - interaction.last_click_pos
		within_dist :=
			math.abs(delta.x) <= DOUBLE_CLICK_MAX_DIST &&
			math.abs(delta.y) <= DOUBLE_CLICK_MAX_DIST

		if left_clicked == interaction.last_click_id && within_time && within_dist {
			interaction.double_clicked_id = left_clicked
			interaction.last_click_id = {}
		} else {
			interaction.last_click_id = left_clicked
			interaction.last_click_time_ns = ctx.total_ns
			interaction.last_click_pos = mouse_pos
		}
	}

	tab_pressed := base.is_key_pressed_or_repeated(input^, .Tab)
	if tab_pressed {
		cycle_focus(ctx, base.is_shift_down(input.keymod_down_bits))
	}

	if !interaction.focus_visible || interaction.key_pressed_id != interaction.focused_id {
		interaction.key_pressed_id = {}
	}

	// Step 4: Dispatch mouse and keyboard input to focused selectable text.
	if focused_ref, ok := find_live_element_ref(ctx, interaction.focused_id); ok {
		focused := get_element_ptr(elements, focused_ref)
		if .Selectable in focused.config.capability_flags && focused.text_state.variant != nil {
			textpkg.text_state_clamp_selection(&focused.text_state)
			dispatch_mouse_to_focused(ctx, focused_ref)
			if !tab_pressed {
				dispatch_keyboard_to_focused(ctx, focused_ref)
			}
		}
	}

	// Step 5: Apply mouse wheel scroll to the resolved scrollable ancestor.
	if scrollable_ref != NIL_REF {
		scrollable := get_element_ptr(elements, scrollable_ref)
		// Mouse wheel scrolling only makes sense in Y-axis
		if .Y in scrollable.config.scroll {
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

	// Step 6: Tween hover and active animations across the live tree.
	FADE_SEC :: 0.2
	rate := ctx.dt / FADE_SEC
	left_pressed_id := interaction.pressed_ids[.Left]

	anim_iter := make_tree_iterator(elements, root_ref, .Pre_Order)
	for anim_ref in next_tree_element(&anim_iter) {
		elem := get_element_ptr(elements, anim_ref)
		if elem.key != ui_key_null() {
			flags := elem.config.capability_flags

			if .Hot_Animation in flags {
				if elem.key == interaction.hot_id || elem.key == left_pressed_id {
					elem.hot = math.clamp(elem.hot + rate, 0, 1)
				} else {
					elem.hot = math.clamp(elem.hot - rate, 0, 1)
				}
			}

			if .Active_Animation in flags {
				if elem.key == left_pressed_id {
					elem.active = math.clamp(elem.active + rate, 0, 1)
				} else {
					elem.active = math.clamp(elem.active - rate, 0, 1)
				}
			}
		}
	}

	// Step 7: Update input capture flags.
	// Keep wants_mouse true on the release frame of an active press (was_pressed)
	// so the release event is still reported as consumed by the UI.
	interaction.wants_mouse = top_hit != NIL_REF || interaction.pressed_ids != {} || was_pressed
	update_keyboard_capture(ctx)
}

build_comm :: proc(
	interaction: ^Interaction,
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
) -> Comm {
	elem := get_element_ptr(elements, ref)
	comm := Comm {
		element_ref = ref,
	}

	// Interaction ids use the null key to mean "nothing", so null-key elements
	// never match any interaction state.
	if elem.key != ui_key_null() {
		is_hovered := false
		for hovered_id in small_array.slice(&interaction.hovered_ids) {
			if hovered_id == elem.key {
				is_hovered = true
			}
		}

		left_held := elem.key == interaction.pressed_ids[.Left]
		right_held := elem.key == interaction.pressed_ids[.Right]
		middle_held := elem.key == interaction.pressed_ids[.Middle]

		// Report drag_delta only while a button continues holding this element
		// (not on the initial press frame, which avoids jumping from prior cursor motion).
		input := interaction.input^
		is_dragging :=
			(left_held && !base.is_mouse_pressed(input, .Left)) ||
			(right_held && !base.is_mouse_pressed(input, .Right)) ||
			(middle_held && !base.is_mouse_pressed(input, .Middle))

		comm = Comm {
			element_ref    = ref,
			held           = left_held,
			clicked        = elem.key == interaction.clicked_ids[.Left],
			right_held     = right_held,
			right_clicked  = elem.key == interaction.clicked_ids[.Right],
			middle_held    = middle_held,
			middle_clicked = elem.key == interaction.clicked_ids[.Middle],
			double_clicked = elem.key == interaction.double_clicked_id,
			active         = elem.key == interaction.focused_id,
			hovering       = is_hovered,
			hot            = base.approx_equal(elem.hot, 1.0, EPSILON),
			drag_delta     = {f32(input.mouse_delta.x), f32(input.mouse_delta.y)} if is_dragging else {},
		}
	}

	return comm
}
