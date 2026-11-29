package ui

import "core:container/small_array"
import "core:fmt"
import "core:hash"
import "core:log"
import "core:math"
import "core:mem"
import "core:strings"
import "core:testing"

import base "../base"
import textpkg "../text"
import "../text/fixed_buffer"

MAX_ELEMENTS :: 1024

UI_Element_2 :: struct {
	name:                    string,
	key:                     UI_Key,
	position:                base.Vec2,
	size:                    base.Vec2,
	text_content_size:       base.Vec2,
	scroll_region:           Scroll_Region,
	clip_rect:               base.Rect,
	config:                  Element_Config,
	hot:                     f32,
	active:                  f32,
	last_comm:               Comm_2,
	last_frame_idx:          u64,
	text_state:              textpkg.Text_State,
	text_layout_cache_entry: textpkg.Text_Layout_Cache_Entry,

	// Child stuff
	parent_idx:              int,
	first_child_idx:         int,
	next_sibling_idx:        int,
	prev_sibling_idx:        int,
}

UI_Element_Ref :: struct {
	idx: int,
	gen: int,
}

UI_Elements :: struct {
	elements:   [MAX_ELEMENTS]UI_Element_2,
	used:       [MAX_ELEMENTS]bool,
	gen:        [MAX_ELEMENTS]int,
	next_free:  [MAX_ELEMENTS]int,
	first_free: int,
}

init_ui_elements :: proc(elements: ^UI_Elements) {
	// Init the free list, starting at idx 1, since the 0th index is the nil instance.
	elements.first_free = 1

	// Initialize the free list
	for i in 1 ..< MAX_ELEMENTS {
		if i + 1 < MAX_ELEMENTS {
			elements.next_free[i] = i + 1
		} else {
			// This is the free element when initializing the free list.
			// This one points to the nil element because there are no
			// more free elements.
			elements.next_free[i] = 0
		}
	}
}

add_element :: proc(
	elements: ^UI_Elements,
	key: UI_Key,
	element_config: Element_Config,
	name: string,
) -> UI_Element_Ref {

	slot := find_empty(elements)

	if b32(slot) {

		// slot is the non-nil slot, so we can use it
		elements.elements[slot] = {}
		elements.elements[slot].key = key
		elements.elements[slot].config = element_config
		elements.elements[slot].name = name
		elements.used[slot] = true
		elements.gen[slot] += 1

		// The first_free needs to point to the next free at it's index.
		elements.first_free = elements.next_free[slot]

		// This slot is now taken, so the next_free for this slot / idx
		// should be updated to point to nil.
		elements.next_free[slot] = 0
		return {slot, elements.gen[slot]}

	} else {
		return {}
	}
}

remove_element :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {

	slot := deref(elements^, ref)
	current := &elements.elements[slot]

	assert(current.first_child_idx == 0, "cannot remove element that still has children")

	// Unlink from parent's circular sibling ring if attached
	if current.parent_idx != 0 {
		assert(current.next_sibling_idx != 0 && current.prev_sibling_idx != 0)
		parent := &elements.elements[current.parent_idx]

		if current.next_sibling_idx == slot &&
		   current.next_sibling_idx == current.prev_sibling_idx {
			// Only child
			parent.first_child_idx = 0
		} else {
			if parent.first_child_idx == slot {
				parent.first_child_idx = current.next_sibling_idx
			}

			prev_sib := &elements.elements[current.prev_sibling_idx]
			prev_sib.next_sibling_idx = current.next_sibling_idx

			next_sib := &elements.elements[current.next_sibling_idx]
			next_sib.prev_sibling_idx = current.prev_sibling_idx
		}
	}

	elements.used[slot] = false
	elements.next_free[slot] = elements.first_free
	elements.first_free = slot
}

attach_child :: proc(
	elements: ^UI_Elements,
	parent_ref: UI_Element_Ref,
	child_ref: UI_Element_Ref,
) {
	parent_idx := deref(elements^, parent_ref)
	parent := &elements.elements[parent_idx]

	child_idx := deref(elements^, child_ref)
	child := &elements.elements[child_idx]

	assert(parent_idx != child_idx)
	assert(child.parent_idx == 0 && child.next_sibling_idx == 0 && child.prev_sibling_idx == 0)

	child.parent_idx = parent_idx

	if parent.first_child_idx == 0 {
		// First child
		parent.first_child_idx = child_idx
		child.next_sibling_idx = child_idx
		child.prev_sibling_idx = child_idx
	} else {
		// Append sibling
		first_child_idx := parent.first_child_idx
		first_child := &elements.elements[first_child_idx]

		last_child_idx := first_child.prev_sibling_idx
		last_child := &elements.elements[last_child_idx]

		child.next_sibling_idx = first_child_idx
		child.prev_sibling_idx = last_child_idx

		last_child.next_sibling_idx = child_idx
		first_child.prev_sibling_idx = child_idx
	}
}

find_empty :: proc(elements: ^UI_Elements) -> int {
	return elements.first_free
}

@(require_results)
is_valid_ref :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> bool {
	return(
		ref.idx > 0 &&
		ref.idx < MAX_ELEMENTS &&
		elements.used[ref.idx] &&
		elements.gen[ref.idx] == ref.gen \
	)
}

@(require_results)
deref :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> int {
	if is_valid_ref(elements, ref) {
		return ref.idx
	} else {
		assert(false, "Trying to deref a nil instance")
		return 0
	}
}

@(require_results)
make_element_ref :: proc(elements: UI_Elements, slot: int) -> UI_Element_Ref {
	return {idx = slot, gen = elements.gen[slot]}
}

NIL_REF :: UI_Element_Ref{}

Elements_Iterator :: struct {
	elements: ^UI_Elements,
	idx:      int,
}

@(require_results)
make_element_iterator :: proc(elements: ^UI_Elements) -> Elements_Iterator {
	return {elements = elements, idx = 1}
}

@(require_results)
next_element :: proc(iter: ^Elements_Iterator) -> (UI_Element_Ref, bool) {
	for iter.idx < MAX_ELEMENTS {
		current_idx := iter.idx
		iter.idx += 1

		if iter.elements.used[current_idx] {
			return make_element_ref(iter.elements^, current_idx), true
		}
	}
	return {}, false
}

Child_Iterator :: struct {
	elements:        ^UI_Elements,
	idx:             int,
	first_child_idx: int,
	visited:         int,
	has_next:        bool,
}

@(require_results)
make_child_element_iterator :: proc(
	elements: ^UI_Elements,
	parent_ref: UI_Element_Ref,
) -> Child_Iterator {
	first_child_ref := get_first_child(elements^, parent_ref)
	has_next: bool

	if first_child_ref != NIL_REF {
		has_next = true
	}

	return {elements, first_child_ref.idx, first_child_ref.idx, 0, has_next}
}

@(require_results)
next_child_element :: proc(iter: ^Child_Iterator) -> (UI_Element_Ref, bool) {
	if iter.has_next {

		assert(iter.visited < MAX_ELEMENTS)

		child_ref := make_element_ref(iter.elements^, iter.idx)
		assert(is_valid_ref(iter.elements^, child_ref))
		sib_idx := get_next_sibling(iter.elements^, child_ref).idx

		// Next sibling idx is the same as first child, so we would wrap around on next.
		if sib_idx == iter.first_child_idx {
			iter.has_next = false
		} else {
			iter.idx = sib_idx
		}

		iter.visited += 1

		return child_ref, true

	} else {
		return NIL_REF, false
	}
}

Traversal_Order :: enum {
	Pre_Order,
	Post_Order,
	Reverse_Post_Order,
}

Tree_Iterator :: struct {
	elements: ^UI_Elements,
	root_idx: int,
	curr_idx: int,
	order:    Traversal_Order,
	visited:  int,
}

@(require_results)
make_tree_iterator :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	order: Traversal_Order,
) -> Tree_Iterator {

	root_idx := deref(elements^, root_ref)

	curr_idx: int

	switch order {
	case .Pre_Order:
		curr_idx = root_idx
	case .Post_Order:
		curr_idx = descend_leftmost_idx(elements, root_idx)
	case .Reverse_Post_Order:
		curr_idx = descend_rightmost_idx(elements, root_idx)
	}

	return {elements = elements, root_idx = root_idx, curr_idx = curr_idx, order = order}
}

@(require_results)
next_tree_element :: proc(iter: ^Tree_Iterator) -> (UI_Element_Ref, bool) {

	if iter.curr_idx == 0 {
		return NIL_REF, false
	}

	assert(iter.visited < MAX_ELEMENTS, "tree traversal exceeded MAX_ELEMENTS")
	iter.visited += 1

	current_idx := iter.curr_idx
	current_ref := make_element_ref(iter.elements^, current_idx)
	assert(is_valid_ref(iter.elements^, current_ref))

	switch iter.order {
	case .Pre_Order:
		iter.curr_idx = next_preorder_idx(iter.elements, iter.root_idx, current_idx)
	case .Post_Order:
		iter.curr_idx = next_postorder_idx(iter.elements, iter.root_idx, current_idx)
	case .Reverse_Post_Order:
		iter.curr_idx = next_reverse_postorder_idx(iter.elements, iter.root_idx, current_idx)
	}

	return current_ref, true
}

@(private)
@(require_results)
next_preorder_idx :: proc(elements: ^UI_Elements, root_idx: int, current_idx: int) -> int {

	current := &elements.elements[current_idx]

	// 1. Descend into first child if present
	if current.first_child_idx != 0 {
		return current.first_child_idx
	}

	// 2. Climb until an ancestor has an unvisited next sibling, stopping at root_idx
	walk_idx := current_idx
	for _ in 0 ..< MAX_ELEMENTS {
		if walk_idx == root_idx {
			return 0
		}

		walk := &elements.elements[walk_idx]
		assert(walk.parent_idx != 0, "non-root node has no parent during tree traversal")
		assert(walk.next_sibling_idx != 0, "child node has broken sibling link")

		parent := &elements.elements[walk.parent_idx]
		if walk.next_sibling_idx != parent.first_child_idx {
			return walk.next_sibling_idx
		}

		walk_idx = walk.parent_idx

	}

	assert(false, "tree traversal climb exceeded MAX_ELEMENTS")
	return 0
}

@(private)
@(require_results)
descend_leftmost_idx :: proc(elements: ^UI_Elements, start_idx: int) -> int {

	walk_idx := start_idx
	for _ in 0 ..< MAX_ELEMENTS {
		first_child := elements.elements[walk_idx].first_child_idx
		if first_child == 0 {
			return walk_idx
		}
		walk_idx = first_child
	}

	assert(false, "tree traversal descent exceeded MAX_ELEMENTS")
	return 0
}

@(private)
@(require_results)
next_postorder_idx :: proc(elements: ^UI_Elements, root_idx: int, current_idx: int) -> int {

	if current_idx == root_idx {
		return 0
	}

	current := &elements.elements[current_idx]
	assert(current.parent_idx != 0, "non-root node has no parent during tree traversal")
	assert(current.next_sibling_idx != 0, "child node has broken sibling link")

	parent := &elements.elements[current.parent_idx]
	if current.next_sibling_idx != parent.first_child_idx {
		return descend_leftmost_idx(elements, current.next_sibling_idx)
	}

	return current.parent_idx
}

@(private)
@(require_results)
descend_rightmost_idx :: proc(elements: ^UI_Elements, start_idx: int) -> int {
	walk_idx := start_idx
	for _ in 0 ..< MAX_ELEMENTS {
		first_child := elements.elements[walk_idx].first_child_idx
		if first_child == 0 {
			return walk_idx
		}
		last_child := elements.elements[first_child].prev_sibling_idx
		assert(last_child != 0, "first child has broken prev_sibling link")
		walk_idx = last_child
	}

	assert(false, "tree traversal descent exceeded MAX_ELEMENTS")
	return 0
}


@(private)
@(require_results)
next_reverse_postorder_idx :: proc(
	elements: ^UI_Elements,
	root_idx: int,
	current_idx: int,
) -> int {

	if current_idx == root_idx {
		return 0
	}

	current := &elements.elements[current_idx]
	assert(current.parent_idx != 0, "non-root node has no parent during tree traversal")
	assert(current.prev_sibling_idx != 0, "child node has broken sibling link")

	parent := &elements.elements[current.parent_idx]
	if current_idx != parent.first_child_idx {
		return descend_rightmost_idx(elements, current.prev_sibling_idx)
	}

	return current.parent_idx
}


// ---------- Getters and Setters ---------- //


@(require_results)
get_name :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> string {
	return elements.elements[deref(elements, ref)].name
}

set_name :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, name: string) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].name = name
	}
}

@(require_results)
get_key :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> UI_Key {
	return elements.elements[deref(elements, ref)].key
}

set_key :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, key: UI_Key) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].key = key
	}
}

@(require_results)
get_position :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Vec2 {
	return elements.elements[deref(elements, ref)].position
}

set_position :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, position: base.Vec2) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].position = position
	}
}

@(require_results)
get_size :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Vec2 {
	return elements.elements[deref(elements, ref)].size
}

set_size :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, size: base.Vec2) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].size = size
	}
}

@(require_results)
get_text_content_size :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Vec2 {
	return elements.elements[deref(elements, ref)].text_content_size
}

set_text_content_size :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	text_content_size: base.Vec2,
) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].text_content_size = text_content_size
	}
}

@(require_results)
get_scroll_region :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Scroll_Region {
	return elements.elements[deref(elements, ref)].scroll_region
}

set_scroll_region :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	scroll_region: Scroll_Region,
) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].scroll_region = scroll_region
	}
}

@(require_results)
get_clip_rect :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Rect {
	return elements.elements[deref(elements, ref)].clip_rect
}

set_clip_rect :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, clip_rect: base.Rect) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].clip_rect = clip_rect
	}
}

@(require_results)
get_config :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Element_Config {
	return elements.elements[deref(elements, ref)].config
}

set_config :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, config: Element_Config) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].config = config
	}
}

@(require_results)
get_hot :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> f32 {
	return elements.elements[deref(elements, ref)].hot
}

set_hot :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, hot: f32) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].hot = hot
	}
}

@(require_results)
get_active :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> f32 {
	return elements.elements[deref(elements, ref)].active
}

set_active :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, active: f32) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].active = active
	}
}

@(require_results)
get_last_comm :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Comm_2 {
	return elements.elements[deref(elements, ref)].last_comm
}

set_last_comm :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, last_comm: Comm_2) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].last_comm = last_comm
	}
}

@(require_results)
get_last_frame_idx :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> u64 {
	return elements.elements[deref(elements, ref)].last_frame_idx
}

set_last_frame_idx :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, last_frame_idx: u64) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].last_frame_idx = last_frame_idx
	}
}

@(require_results)
get_text_state :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> textpkg.Text_State {
	return elements.elements[deref(elements, ref)].text_state
}

set_text_state :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	text_state: textpkg.Text_State,
) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].text_state = text_state
	}
}

@(require_results)
get_text_layout_cache_entry :: proc(
	elements: UI_Elements,
	ref: UI_Element_Ref,
) -> textpkg.Text_Layout_Cache_Entry {
	return elements.elements[deref(elements, ref)].text_layout_cache_entry
}

set_text_layout_cache_entry :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	text_layout_cache_entry: textpkg.Text_Layout_Cache_Entry,
) {
	if slot := deref(elements^, ref); b32(slot) {
		elements.elements[slot].text_layout_cache_entry = text_layout_cache_entry
	}
}

// ---------- Getters for child and parent fields ---------- //

@(require_results)
get_parent :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> UI_Element_Ref {
	slot := deref(elements, ref)
	if elements.elements[slot].parent_idx == 0 {
		return NIL_REF
	} else {
		return make_element_ref(elements, elements.elements[slot].parent_idx)
	}
}

@(require_results)
get_first_child :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> UI_Element_Ref {
	slot := deref(elements, ref)
	if elements.elements[slot].first_child_idx == 0 {
		return NIL_REF
	} else {
		return make_element_ref(elements, elements.elements[slot].first_child_idx)
	}
}

@(require_results)
get_next_sibling :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> UI_Element_Ref {
	slot := deref(elements, ref)
	if elements.elements[slot].next_sibling_idx == 0 {
		return NIL_REF
	} else {
		return make_element_ref(elements, elements.elements[slot].next_sibling_idx)
	}
}

@(require_results)
get_prev_sibling :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> UI_Element_Ref {
	slot := deref(elements, ref)
	if elements.elements[slot].prev_sibling_idx == 0 {
		return NIL_REF
	} else {
		return make_element_ref(elements, elements.elements[slot].prev_sibling_idx)
	}
}

// ---------- NEW LAYOUT IMPL FOR LAOTs ---------- //

Comm_2 :: struct {
	element_ref: UI_Element_Ref,
	active:      bool,
	hot:         bool,
	clicked:     bool,
	held:        bool,
	hovering:    bool,
	text:        string,
}

//@(require_results)
//open_element_2 :: proc(
//	ctx: ^Context,
//	key: UI_Key,
//	style: Style = {},
//	default_style: Style = {},
//	name: string = "",
//) -> UI_Element_Ref {
//
//	final_config := resolve_style(ctx, style, default_style)
//
//	element_ref := add_element(ctx.elements, key, final_config, name)
//
//	assert(element_ref != NIL_REF)
//
//	if ctx.current_parent_ref != NIL_REF {
//		attach_child(ctx.elements, ctx.current_parent_ref, element_ref)
//	}
//
//	if !push(&ctx.element_ref_stack, element_ref) {
//		panic("Unable to push element ref onto stack, panic")
//	}
//
//	ctx.current_parent_ref = element_ref
//
//	comm := build_comm_2(&ctx.interaction, ctx.elements^, element_ref)
//	set_last_comm(ctx.elements, element_ref, comm)
//
//	return element_ref
//}

// TODO(Thomas): No dynamic allocation is allowed, find a way to deal with this here.
@(require_results)
open_element_2 :: proc(
	ctx: ^Context,
	key: UI_Key,
	style: Style = {},
	default_style: Style = {},
	name: string = "",
) -> UI_Element_Ref {
	final_config := resolve_style(ctx, style, default_style)

	for axis in base.Axis2 {
		sizing := final_config.layout.sizing[axis]
		fmt.assertf(
			is_valid_sizing(sizing),
			"invalid %v sizing for element %q: %v",
			axis,
			name,
			sizing,
		)
	}

	element_ref: UI_Element_Ref
	if key == ui_key_null() {
		cloned_name := ""
		if name != "" {
			alloc_err: mem.Allocator_Error
			cloned_name, alloc_err = strings.clone(name, ctx.frame_allocator)
			assert(alloc_err == .None)
		}
		element_ref = add_element(ctx.elements, key, final_config, cloned_name)
	} else if cached_ref, found := find_element_by_key(ctx.elements^, key); found {
		fmt.assertf(
			ctx.frame_idx > get_last_frame_idx(ctx.elements^, cached_ref),
			"adding two elements with the same id / key on the same frame is not allowed: " +
			"key %v, new element name %q, existing element name %q",
			key.hash,
			name,
			get_name(ctx.elements^, cached_ref),
		)
		element_ref = cached_ref
	} else {
		cloned_name := ""
		if name != "" {
			alloc_err: mem.Allocator_Error
			cloned_name, alloc_err = strings.clone(name, ctx.persistent_allocator)
			assert(alloc_err == .None)
		}
		element_ref = add_element(ctx.elements, key, final_config, cloned_name)
	}

	assert(element_ref != NIL_REF)

	// Reset animations if this element was absent on the previous frame
	// (check before updating last_frame_idx; using + 1 avoids u64 underflow at frame 0)
	was_absent := get_last_frame_idx(ctx.elements^, element_ref) + 1 < ctx.frame_idx
	if was_absent {
		set_hot(ctx.elements, element_ref, 0)
		set_active(ctx.elements, element_ref, 0)
	}

	set_last_frame_idx(ctx.elements, element_ref, ctx.frame_idx)
	set_config(ctx.elements, element_ref, final_config)

	size := get_size(ctx.elements^, element_ref)
	if final_config.layout.sizing.x.kind == .Fixed {
		size.x = final_config.layout.sizing.x.value
	}
	if final_config.layout.sizing.y.kind == .Fixed {
		size.y = final_config.layout.sizing.y.value
	}
	set_size(ctx.elements, element_ref, size)

	if ctx.current_parent_ref != NIL_REF {
		attach_child(ctx.elements, ctx.current_parent_ref, element_ref)
	}

	if !push(&ctx.element_ref_stack, element_ref) {
		panic("Unable to push element ref onto stack, panic")
	}

	ctx.current_parent_ref = element_ref

	comm := build_comm_2(&ctx.interaction, ctx.elements^, element_ref)
	set_last_comm(ctx.elements, element_ref, comm)

	return element_ref
}


close_element_2 :: proc(ctx: ^Context) {
	ref, ok := pop(&ctx.element_ref_stack)
	assert(ok)
	if ok {
		ctx.current_parent_ref = get_parent(ctx.elements^, ref)
	}
}

begin_container_2 :: proc(
	ctx: ^Context,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	key := ui_key(ctx, id, loc)
	element_ref := open_element_2(ctx, key, style, name = name)
	return get_last_comm(ctx.elements^, element_ref)
}

end_container_2 :: proc(ctx: ^Context) {
	close_element_2(ctx)
}

// TODO(Thomas): Think about using a get accessor to just get the element to retrieve
// fields like key, config and hot here, so do not have to call get accessor unnecessarily.
build_comm_2 :: proc(
	interaction: ^Interaction,
	elements: UI_Elements,
	ref: UI_Element_Ref,
) -> Comm_2 {

	key := get_key(elements, ref)
	if key == ui_key_null() {
		return Comm_2{element_ref = ref}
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

	return Comm_2 {
		element_ref = ref,
		held = is_pressed,
		clicked = is_clicked,
		active = is_focused,
		hovering = is_hot || is_pressed,
		hot = base.approx_equal(hot, 1.0, EPSILON),
	}
}

// TODO(Thomas): Think about using a get accessor to just get the element to retrieve
// fields like key, config and hot here, so do not have to call get accessor unnecessarily.
tween_animations_2 :: proc(interaction: ^Interaction, elements: ^UI_Elements, dt: f32) {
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

// TODO(Thomas): @Speed This could probably check if the element has fit sizing on
// any of the axes, because I'm pretty sure that's the only case where this really matters.
// The element's sizing mode (Fit, Fixed, Grow) determines how the text affects layout:
// - Fit: Element sizes to fit text content
// - Fixed: Element uses specified size, text renders within
// - Grow: Element can grow/shrink, text wraps as needed
measure_text_sizes_2 :: proc(ctx: ^Context, root_ref: UI_Element_Ref) {

	iter := make_tree_iterator(ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		config := get_config(ctx.elements^, ref)

		if .Text in config.capability_flags {

			intrinsic := textpkg.measure_text_intrinsic(
				config.content.text_data.text,
				&ctx.text_system,
				config.layout.font_id,
			)

			text_content_size := intrinsic + get_box_sum(content_inset(config.layout))
			set_text_content_size(ctx.elements, ref, text_content_size)

			size := get_size(ctx.elements^, ref)

			if config.layout.sizing.x.kind != .Fixed {
				size.x = clamp_to_sizing(text_content_size.x, config.layout.sizing.x)
			}

			if config.layout.sizing.y.kind != .Fixed {
				size.y = clamp_to_sizing(text_content_size.y, config.layout.sizing.y)
			}

			set_size(ctx.elements, ref, size)
		}
	}
}

@(require_results)
calc_child_gap_2 :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) -> f32 {
	flow_children: int
	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Flow {
			flow_children += 1
		}
	}

	child_gap := get_config(elements^, ref).layout.child_gap
	result := max(f32(flow_children - 1), 0) * child_gap
	assert(result >= 0, "child_gap must be >= 0")
	return result
}

@(require_results)
measure_flow_content_size_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
) -> (
	content_size: base.Vec2,
) {
	dir := get_config(elements^, ref).layout.layout_direction
	main_axis, cross_axis := get_main_and_cross_axis(dir)

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Flow {
			child_size := get_size(elements^, child_ref)
			child_margin := child_config.layout.margin
			margin_main := get_margin_sum_for_axis(child_margin, main_axis)
			margin_cross := get_margin_sum_for_axis(child_margin, cross_axis)

			content_size[main_axis] += child_size[main_axis] + margin_main
			content_size[cross_axis] = max(
				content_size[cross_axis],
				child_size[cross_axis] + margin_cross,
			)
		}
	}

	content_size[main_axis] += calc_child_gap_2(elements, ref)
	return
}

@(require_results)
calculate_element_size_for_axis_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	axis: base.Axis2,
) -> f32 {

	config := get_config(elements^, ref)
	inset_sum := get_box_sum_for_axis(content_inset(config.layout), axis)

	content_size := measure_flow_content_size_2(elements, ref)[axis]
	total_size := content_size + inset_sum

	// text_content_size already includes padding and border
	if .Text in config.capability_flags {
		text_content_size := get_text_content_size(elements^, ref)
		total_size = max(total_size, text_content_size[axis])
	}

	total_size = clamp_to_sizing(total_size, config.layout.sizing[axis])

	assert(total_size >= 0)
	return total_size
}

measure_intrinsic_size_for_axis_2 :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	iter := make_tree_iterator(elements, root_ref, .Post_Order)

	for ref in next_tree_element(&iter) {
		config := get_config(elements^, ref)
		sizing_kind := config.layout.sizing[axis].kind
		if sizing_kind == .Fit || sizing_kind == .Grow {
			size := get_size(elements^, ref)
			size[axis] = calculate_element_size_for_axis_2(elements, ref, axis)
			set_size(elements, ref, size)
		}
	}
}

@(require_results)
content_box_2 :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Content_Box {

	config := get_config(elements, ref)
	inset := content_inset(config.layout)
	size := get_size(elements, ref)
	pos := get_position(elements, ref)

	available := size - get_box_sum(inset)
	result_size := base.Vec2 {
		math.clamp(available.x, 0, size.x),
		math.clamp(available.y, 0, size.y),
	}

	assert(result_size.x >= 0)
	assert(result_size.y >= 0)

	return Content_Box{origin = pos + {inset.left, inset.top}, size = result_size}
}

@(require_results)
is_main_axis_2 :: proc(layout_direction: Layout_Direction, axis: base.Axis2) -> bool {

	return(
		(axis == .X && layout_direction == .Left_To_Right) ||
		(axis == .Y && layout_direction == .Top_To_Bottom) \
	)

}

resolve_percentage_sizes_for_children_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	content_available_size := content_box_2(elements^, ref).size

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		sizing_info := get_config(elements^, child_ref).layout.sizing[axis]
		if sizing_info.kind == .Percentage {
			size := get_size(elements^, child_ref)
			size[axis] = clamp_to_sizing(
				content_available_size[axis] * sizing_info.value,
				sizing_info,
			)
			set_size(elements, child_ref, size)
		}
	}
}

resolve_grow_sizes_for_children_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	config := get_config(elements^, ref)
	main_axis := is_main_axis_2(config.layout.layout_direction, axis)
	content := content_box_2(elements^, ref)
	child_gap := calc_child_gap_2(elements, ref)
	available := content.size[axis] - child_gap

	sharing: small_array.Small_Array(MAX_ELEMENTS, UI_Element_Ref)

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		margins := get_margin_sum_for_axis(child_config.layout.margin, axis)
		sizing := child_config.layout.sizing[axis]

		if main_axis && child_config.layout.position_mode == .Flow {
			available -= margins
			if sizing.kind == .Grow && sizing.grow_factor > 0 {
				ok := small_array.append_elem(&sharing, child_ref)
				assert(ok)
			} else {
				available -= get_size(elements^, child_ref)[axis]
			}
		} else if sizing.kind == .Grow {
			// Cross axis or anchored
			size := get_size(elements^, child_ref)
			size[axis] = clamp_to_sizing(content.size[axis] - margins, sizing)
			set_size(elements, child_ref, size)
		}
	}

	unresolved := small_array.slice(&sharing)
	progress := true

	for len(unresolved) > 0 && progress {
		sum_factors: f32 = 0
		for child_ref in unresolved {
			sum_factors += get_config(elements^, child_ref).layout.sizing[axis].grow_factor
		}

		size_per_factor := available / sum_factors
		total: f32 = 0

		for child_ref in unresolved {
			sizing := get_config(elements^, child_ref).layout.sizing[axis]
			size := get_size(elements^, child_ref)
			size[axis] = clamp_to_sizing(sizing.grow_factor * size_per_factor, sizing)
			set_size(elements, child_ref, size)
			total += size[axis]
		}

		too_big := total > available
		kept := 0
		for child_ref in unresolved {
			sizing := get_config(elements^, child_ref).layout.sizing[axis]
			child_size_axis := get_size(elements^, child_ref)[axis]
			limit := too_big ? sizing.min_value : sizing.max_value
			if child_size_axis == limit {
				available -= child_size_axis
			} else {
				unresolved[kept] = child_ref
				kept += 1
			}
		}

		progress = kept < len(unresolved)
		unresolved = unresolved[:kept]
	}
}

resolve_dependent_sizes_for_axis_2 :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	axis: base.Axis2,
) {
	iter := make_tree_iterator(elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		resolve_percentage_sizes_for_children_2(elements, ref, axis)
		resolve_grow_sizes_for_children_2(elements, ref, axis)
	}
}

@(require_results)
wrap_text_2 :: proc(ctx: ^Context, root_ref: UI_Element_Ref) -> mem.Allocator_Error {
	iter := make_tree_iterator(ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {

		config := get_config(ctx.elements^, ref)

		if .Text in config.capability_flags {
			inset := content_inset(config.layout)
			text := config.content.text_data.text
			text_wrap_mode := config.layout.text_wrap_mode
			size := get_size(ctx.elements^, ref)

			// Determine available width for text wrapping.
			// Use parent's available space if it's more constrained than element's size.
			wrap_width := content_box_2(ctx.elements^, ref).size.x

			sizing_x_kind := config.layout.sizing.x.kind
			parent_ref := get_parent(ctx.elements^, ref)

			if parent_ref != NIL_REF {
				parent_available := content_box_2(ctx.elements^, parent_ref).size

				// If parent has less space, use that and account for text's own padding/border,
				// unless text_wrap_mode is .None, then allow overflow.
				if parent_available.x < size.x && text_wrap_mode != .None {
					wrap_width = parent_available.x - get_box_sum_for_axis(inset, .X)
				}

				// Constrain element width to parent's available space for Fit sizing
				// unless text_wrap_mode is .None.
				if sizing_x_kind == .Fit && text_wrap_mode != .None {
					if parent_available.x < size.x {
						size.x = clamp_to_sizing(parent_available.x, config.layout.sizing.x)
					}
				}
			}

			// Text layout
			key := get_key(ctx.elements^, ref)
			layout_allocator := ctx.persistent_allocator
			if key == ui_key_null() {
				layout_allocator = ctx.frame_allocator
			}

			layout_params := textpkg.Text_Layout_Params {
				wrap_width,
				config.layout.font_id,
				config.layout.text_alignment_x,
				text_wrap_mode,
			}

			text_hash := hash.fnv64a(transmute([]u8)text)
			entry := get_text_layout_cache_entry(ctx.elements^, ref)
			text_layout: textpkg.Text_Layout

			if entry.text_hash == text_hash && entry.params == layout_params {
				// Cache is valid
				text_layout = entry.layout
			} else {
				// Cache is invalid
				text_layout = textpkg.layout_text(
					&ctx.text_system,
					text,
					layout_params,
					layout_allocator,
					ctx.frame_allocator,
				) or_return

				// Deinit old layout only after the new layout succeeds
				textpkg.deinit_text_layout(&entry.layout, layout_allocator)

				set_text_layout_cache_entry(
					ctx.elements,
					ref,
					{text_hash = text_hash, params = layout_params, layout = text_layout},
				)
			}

			// Update text_content_size.y based on wrapped height
			final_height := text_layout.size.y + get_box_sum_for_axis(inset, .Y)
			text_content_size := get_text_content_size(ctx.elements^, ref)
			text_content_size.y = final_height
			set_text_content_size(ctx.elements, ref, text_content_size)

			// Update element size for Fit and Grow sizing (not Fixed)
			sizing_y_kind := config.layout.sizing.y.kind
			if sizing_y_kind == .Fit || sizing_y_kind == .Grow {
				size.y = clamp_to_sizing(final_height, config.layout.sizing.y)
			}

			set_size(ctx.elements, ref, size)

		}
	}

	return nil
}

@(require_results)
element_rect_2 :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Rect {
	pos := get_position(elements, ref)
	size := get_size(elements, ref)
	return base.Rect{i32(pos.x), i32(pos.y), i32(size.x), i32(size.y)}
}

update_scroll_region_2 :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	config := get_config(elements^, ref)
	flags := config.capability_flags

	if .Scrollable_X in flags || .Scrollable_Y in flags {
		available_size := content_box_2(elements^, ref).size
		content_size := measure_flow_content_size_2(elements, ref)

		if .Text in flags {
			text_size := get_text_layout_cache_entry(elements^, ref).layout.size
			content_size.x = max(content_size.x, text_size.x)
			content_size.y = max(content_size.y, text_size.y)
		}

		max_offset := base.Vec2 {
			max(0.0, content_size.x - available_size.x),
			max(0.0, content_size.y - available_size.y),
		}

		if .Scrollable_X not_in flags do max_offset.x = 0
		if .Scrollable_Y not_in flags do max_offset.y = 0

		scroll_region := get_scroll_region(elements^, ref)
		scroll_region.content_size = content_size
		scroll_region.max_offset = max_offset
		for axis in base.Axis2 {
			scroll_region.offset[axis] = clamp(scroll_region.offset[axis], 0, max_offset[axis])
			scroll_region.target_offset[axis] = clamp(
				scroll_region.target_offset[axis],
				0,
				max_offset[axis],
			)
		}
		set_scroll_region(elements, ref, scroll_region)
	}
}

position_flow_children_2 :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	config := get_config(elements^, ref)
	scroll_offset := get_scroll_region(elements^, ref).offset

	dir := config.layout.layout_direction
	main_axis, cross_axis := get_main_and_cross_axis(dir)

	box := content_box_2(elements^, ref)
	available_size := box.size

	content_size := measure_flow_content_size_2(elements, ref)
	remaining_space_main := available_size[main_axis] - content_size[main_axis]

	start_pos := box.origin
	align_factors := get_alignment_factors(config.layout.alignment_x, config.layout.alignment_y)
	main_pos := start_pos[main_axis] + (remaining_space_main * align_factors[main_axis])
	main_pos -= scroll_offset[main_axis]

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Flow {
			child_size := get_size(elements^, child_ref)
			child_margin := child_config.layout.margin
			margin_main_start, margin_main_end := get_margin_for_axis(child_margin, main_axis)
			margin_cross_start, margin_cross_end := get_margin_for_axis(child_margin, cross_axis)

			child_pos: base.Vec2
			child_pos[main_axis] = main_pos + margin_main_start
			main_pos +=
				child_size[main_axis] +
				margin_main_start +
				margin_main_end +
				config.layout.child_gap

			remaining_space_cross :=
				available_size[cross_axis] -
				child_size[cross_axis] -
				margin_cross_start -
				margin_cross_end

			child_pos[cross_axis] =
				start_pos[cross_axis] +
				margin_cross_start +
				(remaining_space_cross * align_factors[cross_axis]) -
				scroll_offset[cross_axis]

			set_position(elements, child_ref, child_pos)
		}
	}
}

position_anchored_children_2 :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) {
	box := content_box_2(elements^, ref)

	iter := make_child_element_iterator(elements, ref)
	for child_ref in next_child_element(&iter) {
		child_config := get_config(elements^, child_ref)
		if child_config.layout.position_mode == .Anchored {
			child_size := get_size(elements^, child_ref)
			child_margin := child_config.layout.margin
			relative_position := child_config.layout.relative_position

			factors := get_alignment_factors(
				child_config.layout.alignment_x,
				child_config.layout.alignment_y,
			)
			margin_size := get_box_sum(Box(child_margin))

			remaining :=
				base.Vec2{child_margin.left, child_margin.top} +
				(box.size - child_size - margin_size) * factors

			set_position(elements, child_ref, box.origin + remaining + relative_position)
		}
	}
}

update_clip_rect_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	window_size: base.Vector2i32,
) {
	parent_ref := get_parent(elements^, ref)

	if parent_ref == NIL_REF {
		set_clip_rect(elements, ref, base.Rect{0, 0, window_size.x, window_size.y})
	} else {
		parent_clip := get_clip_rect(elements^, parent_ref)
		clip_config := get_config(elements^, ref).clip
		should_clip := clip_config.clip_axes.x || clip_config.clip_axes.y

		if should_clip {
			new_constraint := element_rect_2(elements^, ref)

			if !clip_config.clip_axes.x {
				new_constraint.x = parent_clip.x
				new_constraint.w = parent_clip.w
			}

			if !clip_config.clip_axes.y {
				new_constraint.y = parent_clip.y
				new_constraint.h = parent_clip.h
			}

			set_clip_rect(elements, ref, base.intersect_rects(parent_clip, new_constraint))
		} else {
			set_clip_rect(elements, ref, parent_clip)
		}
	}
}

update_layout_geometry_2 :: proc(ctx: ^Context, root_ref: UI_Element_Ref) {
	iter := make_tree_iterator(ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		scroll_region := get_scroll_region(ctx.elements^, ref)
		base.animate_vec2(&scroll_region.offset, scroll_region.target_offset, ctx.dt, 20.0)
		set_scroll_region(ctx.elements, ref, scroll_region)

		update_scroll_region_2(ctx.elements, ref)
		position_flow_children_2(ctx.elements, ref)
		position_anchored_children_2(ctx.elements, ref)
		update_clip_rect_2(ctx.elements, ref, ctx.window_size)
	}
}

@(require_results)
text_origin_2 :: proc(
	elements: UI_Elements,
	ref: UI_Element_Ref,
	text_layout: textpkg.Text_Layout,
) -> base.Vec2 {
	box := content_box_2(elements, ref)
	scroll_offset := get_scroll_region(elements, ref).offset
	start_pos := box.origin - scroll_offset

	switch get_config(elements, ref).layout.text_alignment_y {
	case .Top:
	// No change
	case .Center:
		start_pos.y += (box.size.y - text_layout.size.y) / 2
	case .Bottom:
		start_pos.y += box.size.y - text_layout.size.y
	}
	return start_pos
}

draw_element_2 :: proc(ctx: ^Context, ref: UI_Element_Ref) {
	draw_state := &ctx.draw_state
	elements := ctx.elements

	draw_state.current_clip_rect = get_clip_rect(elements^, ref)

	config := get_config(elements^, ref)
	cap_flags := config.capability_flags
	final_bg_fill := config.background_fill
	last_comm := get_last_comm(elements^, ref)
	hot := get_hot(elements^, ref)
	active := get_active(elements^, ref)

	switch fill in final_bg_fill {
	case base.Color:
		color := fill
		if .Hot_Animation in cap_flags {
			color = base.lerp_color(color, default_color_style[.Hot], hot)
		}
		if .Active_Animation in cap_flags {
			color = base.lerp_color(color, default_color_style[.Active], active)
		}
		if .Click_Animation in cap_flags && last_comm.held {
			color = default_color_style[.Click]
		}
		final_bg_fill = color
	case base.Gradient:
		gradient := fill
		if .Hot_Animation in cap_flags {
			hot_color := default_color_style[.Hot]
			gradient.color_start = base.lerp_color(gradient.color_start, hot_color, hot)
			gradient.color_end = base.lerp_color(gradient.color_end, hot_color, hot)
		}
		if .Active_Animation in cap_flags {
			active_color := default_color_style[.Active]
			gradient.color_start = base.lerp_color(gradient.color_start, active_color, active)
			gradient.color_end = base.lerp_color(gradient.color_end, active_color, active)
		}
		if .Click_Animation in cap_flags && last_comm.held {
			final_bg_fill = default_color_style[.Click]
		} else {
			final_bg_fill = gradient
		}
	}

	rect := element_rect_2(elements^, ref)

	if .Background in cap_flags {
		draw_rect(draw_state, rect, final_bg_fill, config.layout.border_radius, z_index = 0)
	}

	if .Image in cap_flags {
		if texture_id, has_texture := config.content.texture_id.?; has_texture {
			pos := get_position(elements^, ref)
			size := get_size(elements^, ref)
			draw_image(draw_state, pos.x, pos.y, size.x, size.y, texture_id, z_index = 0)
		}
	}

	if .Text in cap_flags {
		text_layout := get_text_layout_cache_entry(elements^, ref).layout
		start_pos := text_origin_2(elements^, ref, text_layout)
		text_state := get_text_state(elements^, ref)
		selection := text_state.selection

		key := get_key(elements^, ref)
		is_focused := key != ui_key_null() && ctx.interaction.focused_id == key
		show_text_interaction :=
			is_focused && .Selectable in cap_flags && text_state.variant != nil

		for row in text_layout.rows {
			if show_text_interaction {
				sel_rect := textpkg.text_layout_row_selection_rect(text_layout, row, selection)
				draw_rect(
					draw_state,
					base.Rect {
						x = i32(start_pos.x + sel_rect.x),
						y = i32(start_pos.y + sel_rect.y),
						w = i32(sel_rect.w),
						h = i32(sel_rect.h),
					},
					base.fill_color(255, 255, 255, 128),
					z_index = 0,
				)
			}

			draw_text(
				draw_state,
				start_pos.x + row.pos.x,
				start_pos.y + row.pos.y,
				base.slice_from_range(text_layout.glyphs, row.glyph_range),
				config.text_fill,
				config.layout.font_id,
				z_index = 0,
			)
		}

		if show_text_interaction {
			CARET_WIDTH :: 2.0
			caret_pos, caret_height := textpkg.text_layout_caret_pos(text_layout, selection.active)

			if len(text_layout.rows) == 0 {
				caret_height_ok: bool
				caret_height, caret_height_ok = textpkg.font_line_height(
					&ctx.text_system,
					config.layout.font_id,
				)
				assert(caret_height_ok)
				caret_pos.y -= caret_height / 2
			}

			draw_rect(
				draw_state,
				base.Rect {
					x = i32(start_pos.x + caret_pos.x),
					y = i32(start_pos.y + caret_pos.y),
					w = i32(CARET_WIDTH),
					h = i32(caret_height),
				},
				config.text_fill,
				z_index = 0,
			)
		}
	}

	if .Shape in cap_flags {
		draw_shape(draw_state, rect, config.content.shape_data, z_index = 0)
	}

	border := config.layout.border
	border_sum := border.left + border.right + border.top + border.bottom
	if .Background in cap_flags && border_sum > EPSILON {
		draw_rect(
			draw_state,
			rect,
			base.TRANSPARENT,
			config.layout.border_radius,
			border,
			config.border_fill,
			z_index = 1,
		)
	}
}

draw_all_elements_2 :: proc(ctx: ^Context, root_ref: UI_Element_Ref) {
	iter := make_tree_iterator(ctx.elements, root_ref, .Pre_Order)
	for ref in next_tree_element(&iter) {
		draw_element_2(ctx, ref)
	}
}

Hit_Result_2 :: struct {
	clickable:     UI_Element_Ref,
	scrollable:    UI_Element_Ref,
	focusable:     UI_Element_Ref,
	hot_animation: UI_Element_Ref,
}


@(require_results)
hit_test_2 :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	pos: base.Vector2i32,
) -> Hit_Result_2 {

	result: Hit_Result_2

	iter := make_tree_iterator(elements, root_ref, .Reverse_Post_Order)
	for ref in next_tree_element(&iter) {
		in_clip_rect := base.point_in_rect(pos, get_clip_rect(elements^, ref))
		in_element_rect := base.point_in_rect(pos, element_rect_2(elements^, ref))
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

update_interaction_ids_2 :: proc(
	interaction: ^Interaction,
	elements: UI_Elements,
	hit_result: Hit_Result_2,
) {

	interaction.clicked_id = {}

	if hit_result.hot_animation != NIL_REF {
		interaction.hot_id = get_key(elements, hit_result.hot_animation)
	} else {
		interaction.hot_id = {}
	}

	if base.is_mouse_pressed(interaction.input^, .Left) {
		if hit_result.clickable != NIL_REF {
			interaction.pressed_id = get_key(elements, hit_result.clickable)
		} else {
			interaction.pressed_id = {}
		}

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

apply_scroll_2 :: proc(
	interaction: ^Interaction,
	elements: ^UI_Elements,
	scrollable_ref: UI_Element_Ref,
) {
	if scrollable_ref != NIL_REF {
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

dispatch_mouse_to_focused_2 :: proc(ctx: ^Context, focused_ref: UI_Element_Ref) {
	it := &ctx.interaction

	pressed := base.is_mouse_pressed(it.input^, .Left)
	held := base.is_mouse_down(it.input^, .Left)

	if pressed || held {
		mouse_pos := base.Vec2{f32(it.input.mouse_pos.x), f32(it.input.mouse_pos.y)}
		text_layout := get_text_layout_cache_entry(ctx.elements^, focused_ref).layout
		origin := text_origin_2(ctx.elements^, focused_ref, text_layout)
		start_pos := mouse_pos - origin

		byte_pos := textpkg.text_layout_byte_pos_from_point(text_layout, start_pos)

		state := get_text_state(ctx.elements^, focused_ref)
		textpkg.text_cursor_set_caret(&state, textpkg.Cursor_Set_Caret{byte_pos, !pressed})
		set_text_state(ctx.elements, focused_ref, state)
	}
}

dispatch_keyboard_to_focused_2 :: proc(ctx: ^Context, focused_ref: UI_Element_Ref) {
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
		text_to_paste, clipboard_error :=
			interaction.input.clipboard_text_procs.get_clipboard_text_proc(frame_allocator)
		if clipboard_error == nil {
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
		switch v in state.variant {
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
		}
	}
}

@(require_results)
find_element_by_key :: proc(elements: UI_Elements, key: UI_Key) -> (UI_Element_Ref, bool) {
	if key == ui_key_null() {
		return NIL_REF, false
	}

	for i in 1 ..< MAX_ELEMENTS {
		if elements.used[i] && elements.elements[i].key == key {
			return make_element_ref(elements, i), true
		}
	}

	return NIL_REF, false
}

process_interaction_2 :: proc(ctx: ^Context) {
	mouse_pos := ctx.interaction.input.mouse_pos
	hit_result := hit_test_2(ctx.elements, ctx.root_element_ref, mouse_pos)

	update_interaction_ids_2(&ctx.interaction, ctx.elements^, hit_result)

	if ctx.interaction.focused_id != ui_key_null() {
		if focused_ref, found := find_element_by_key(ctx.elements^, ctx.interaction.focused_id);
		   found &&
		   get_last_frame_idx(ctx.elements^, focused_ref) == ctx.frame_idx &&
		   .Selectable in get_config(ctx.elements^, focused_ref).capability_flags &&
		   get_text_state(ctx.elements^, focused_ref).variant != nil {
			dispatch_mouse_to_focused_2(ctx, focused_ref)
			dispatch_keyboard_to_focused_2(ctx, focused_ref)
		}
	}

	apply_scroll_2(&ctx.interaction, ctx.elements, hit_result.scrollable)

	tween_animations_2(&ctx.interaction, ctx.elements, ctx.dt)
}

clear_hierarchy :: proc(elements: ^UI_Elements) {
	for i in 1 ..< MAX_ELEMENTS {
		if elements.used[i] {
			elem := &elements.elements[i]
			elem.parent_idx = 0
			elem.first_child_idx = 0
			elem.next_sibling_idx = 0
			elem.prev_sibling_idx = 0
		}
	}
}

deinit_element_resources_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	persistent_allocator: mem.Allocator,
) {
	if get_key(elements^, ref) == ui_key_null() {
		return
	}

	name := get_name(elements^, ref)
	if name != "" {
		delete(name, persistent_allocator)
	}

	entry := get_text_layout_cache_entry(elements^, ref)
	textpkg.deinit_text_layout(&entry.layout, persistent_allocator)

	text_state := get_text_state(elements^, ref)
	textpkg.deinit_text_state(&text_state)
}

prune_dead_elements_2 :: proc(
	elements: ^UI_Elements,
	frame_idx: u64,
	persistent_allocator: mem.Allocator,
) {
	iter := make_element_iterator(elements)
	for ref in next_element(&iter) {
		key := get_key(elements^, ref)
		last_frame_idx := get_last_frame_idx(elements^, ref)

		is_dead: bool
		if key == ui_key_null() {
			is_dead = last_frame_idx < frame_idx
		} else {
			is_dead = last_frame_idx + 1 < frame_idx
		}

		if is_dead {
			deinit_element_resources_2(elements, ref, persistent_allocator)
			remove_element(elements, ref)
		}
	}
}

element_equip_text_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	text: string,
	text_fill: base.Fill = {},
) {
	config := get_config(elements^, ref)
	config.capability_flags |= {.Text}

	if config.text_fill == nil {
		if text_fill == nil {
			config.text_fill = base.fill_color(255, 255, 255)
		} else {
			config.text_fill = text_fill
		}
	}

	config.content.text_data = Text_Data {
		text = text,
	}
	set_config(elements, ref, config)
}

element_equip_shape_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	shape_data: Shape_Data,
) {
	config := get_config(elements^, ref)
	config.capability_flags |= {.Shape}
	config.content.shape_data = shape_data
	set_config(elements, ref, config)
}

element_equip_image_2 :: proc(
	elements: ^UI_Elements,
	ref: UI_Element_Ref,
	texture_id: Texture_Id,
) {
	config := get_config(elements^, ref)
	config.capability_flags |= {.Image}
	config.content.texture_id = texture_id
	set_config(elements, ref, config)
}

container_2 :: proc {
	container_basic_2,
	container_styled_2,
	container_data_2,
	container_data_styled_2,
}

container_basic_2 :: proc(
	ctx: ^Context,
	body: proc(ctx: ^Context) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	comm := begin_container_2(ctx, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx)
	}
	end_container_2(ctx)
	return comm
}

container_styled_2 :: proc(
	ctx: ^Context,
	style: Style,
	body: proc(ctx: ^Context) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	comm := begin_container_2(ctx, style, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx)
	}
	end_container_2(ctx)
	return comm
}

container_data_2 :: proc(
	ctx: ^Context,
	data: ^$T,
	body: proc(ctx: ^Context, data: ^T) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	comm := begin_container_2(ctx, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx, data)
	}
	end_container_2(ctx)
	return comm
}

container_data_styled_2 :: proc(
	ctx: ^Context,
	style: Style,
	data: ^$T,
	body: proc(ctx: ^Context, data: ^T) = nil,
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	comm := begin_container_2(ctx, style, name = name, id = id, loc = loc)
	if body != nil {
		body(ctx, data)
	}
	end_container_2(ctx)
	return comm
}

spacer_2 :: proc(ctx: ^Context, style: Style = {}, name: string = "") {
	key := ui_key_null()
	_ = open_element_2(ctx, key, style, default_theme().spacer, name = name)
	close_element_2(ctx)
}

text_2 :: proc(
	ctx: ^Context,
	text: string,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) {
	key := ui_key(ctx, id, loc)
	ref := open_element_2(ctx, key, style, default_theme().text, name = name)
	element_equip_text_2(ctx.elements, ref, text)

	config := get_config(ctx.elements^, ref)
	if .Selectable in config.capability_flags {
		config.capability_flags |= {.Clickable, .Focusable}
		set_config(ctx.elements, ref, config)

		text_state := get_text_state(ctx.elements^, ref)
		textpkg.text_read_only_set_text(&text_state, text)
		set_text_state(ctx.elements, ref, text_state)
	}

	close_element_2(ctx)
}

button_2 :: proc(
	ctx: ^Context,
	text: string,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	key := ui_key(ctx, id, loc)
	ref := open_element_2(ctx, key, style, default_theme().button, name = name)
	element_equip_text_2(ctx.elements, ref, text)
	close_element_2(ctx)

	return get_last_comm(ctx.elements^, ref)
}

checkbox_2 :: proc(
	ctx: ^Context,
	checked: ^bool,
	shape_data: Shape_Data,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	key := ui_key(ctx, id, loc)
	ref := open_element_2(ctx, key, style, default_theme().checkbox, name = name)
	comm := get_last_comm(ctx.elements^, ref)

	if comm.clicked {
		checked^ = !checked^
	}

	if checked^ {
		element_equip_shape_2(ctx.elements, ref, shape_data)
	}

	close_element_2(ctx)
	return comm
}

image_2 :: proc(
	ctx: ^Context,
	texture_id: Texture_Id,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	key := ui_key(ctx, id, loc)
	ref := open_element_2(ctx, key, style, default_theme().image, name = name)
	element_equip_image_2(ctx.elements, ref, texture_id)
	close_element_2(ctx)

	return get_last_comm(ctx.elements^, ref)
}

slider_2 :: proc(
	ctx: ^Context,
	value: ^f32,
	min_val, max_val: f32,
	axis: base.Axis2 = .X,
	style: Style = {},
	thumb_style: Style = {},
	track_name: string = "",
	thumb_name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	is_vert := axis == .Y

	resolved_thumb := merge_styles(default_theme().slider_thumb, thumb_style)

	if resolved_thumb.alignment_x == nil {
		resolved_thumb.alignment_x = is_vert ? .Center : .Left
	}
	if resolved_thumb.alignment_y == nil {
		resolved_thumb.alignment_y = is_vert ? .Top : .Center
	}

	thumb_size := base.Vec2{20, 20}
	if sizing, ok := resolved_thumb.sizing_x.?; ok {
		thumb_size.x = sizing.value
	}
	if sizing, ok := resolved_thumb.sizing_y.?; ok {
		thumb_size.y = sizing.value
	}

	track_style := default_theme().slider
	track_style.sizing_x = is_vert ? sizing_fixed(thumb_size.x) : sizing_grow()
	track_style.sizing_y = is_vert ? sizing_grow() : sizing_fixed(thumb_size.y)

	track_key := ui_key(ctx, id, loc)
	track_ref := open_element_2(ctx, track_key, style, track_style, name = track_name)
	slider_comm := get_last_comm(ctx.elements^, track_ref)

	thumb_key := ui_key_current_loc(track_key.hash)
	thumb_ref := open_element_2(ctx, thumb_key, resolved_thumb, name = thumb_name)
	thumb_comm := get_last_comm(ctx.elements^, thumb_ref)

	track_config := get_config(ctx.elements^, track_ref)
	inset := content_inset(track_config.layout)

	start_space := is_vert ? inset.top : inset.left
	end_space := is_vert ? inset.bottom : inset.right

	track_size := get_size(ctx.elements^, track_ref)
	track_pos := get_position(ctx.elements^, track_ref)
	travel_len := track_size[axis] - start_space - end_space - thumb_size[axis]

	range := max_val - min_val
	if (slider_comm.clicked || thumb_comm.held) && travel_len > 0 {
		mouse_val := f32(ctx.interaction.input.mouse_pos[axis])
		mouse_rel := mouse_val - track_pos[axis] - start_space

		ratio := (mouse_rel - thumb_size[axis] * 0.5) / travel_len
		value^ = min_val + (math.clamp(ratio, 0, 1) * range)
	}

	ratio := range != 0 ? math.clamp((value^ - min_val) / range, 0, 1) : 0.0
	offset := ratio * travel_len

	thumb_config := get_config(ctx.elements^, thumb_ref)
	thumb_config.layout.relative_position = is_vert ? {0, offset} : {offset, 0}
	set_config(ctx.elements, thumb_ref, thumb_config)

	slider_comm.held |= thumb_comm.held
	slider_comm.clicked |= thumb_comm.clicked
	slider_comm.active |= thumb_comm.active
	slider_comm.hovering |= thumb_comm.hovering

	close_element_2(ctx) // thumb
	close_element_2(ctx) // track

	return slider_comm
}

scrollbar_2 :: proc(
	ctx: ^Context,
	target: UI_Element_Ref,
	axis: base.Axis2 = .Y,
	style: Style = {},
	name: string = "",
	id: string = "",
	thickness: f32 = 20,
	loc := #caller_location,
) -> Comm_2 {
	comm := Comm_2{}

	if target == NIL_REF {
		return comm
	}

	scroll := get_scroll_region(ctx.elements^, target)
	if scroll.max_offset[axis] > 1.0 + EPSILON && scroll.content_size[axis] > EPSILON {
		viewport_len := get_size(ctx.elements^, target)[axis]
		content_len := scroll.content_size[axis]
		max_offset := scroll.max_offset[axis]

		offset := clamp(scroll.offset[axis], 0, max_offset)

		view_ratio := viewport_len / content_len
		thumb_length := max(20.0, viewport_len * view_ratio)

		thumb_size := base.Vec2{thickness, thickness}
		thumb_size[axis] = thumb_length

		thumb_radius := min(thumb_size.x, thumb_size.y) * 0.5

		track_style := merge_styles(default_theme().scrollbar, style)

		if mode, ok := track_style.position_mode.?; ok && mode == .Anchored {
			if axis == .Y {
				track_style.sizing_y = sizing_percent(1.0)
				if track_style.alignment_x == nil {
					track_style.alignment_x = .Right
				}
			} else {
				track_style.sizing_x = sizing_percent(1.0)
				if track_style.alignment_y == nil {
					track_style.alignment_y = .Bottom
				}
			}
		}

		thumb_style := Style {
			sizing_x        = sizing_fixed(thumb_size.x),
			sizing_y        = sizing_fixed(thumb_size.y),
			background_fill = base.fill_color(80, 80, 80),
			border_fill     = base.TRANSPARENT,
			border_radius   = border_radius_all(thumb_radius),
		}

		comm = slider_2(
			ctx,
			&offset,
			0,
			max_offset,
			axis,
			track_style,
			thumb_style,
			track_name = name,
			thumb_name = fmt.tprintf("%s_thumb", name),
			id = id,
			loc = loc,
		)

		scroll.offset[axis] = offset
		if comm.held || comm.clicked {
			scroll.target_offset[axis] = offset
		}
		set_scroll_region(ctx.elements, target, scroll)
	}

	return comm
}

text_input_2 :: proc(
	ctx: ^Context,
	buf: []u8,
	style: Style = {},
	name: string = "",
	id: string = "",
	loc := #caller_location,
) -> Comm_2 {
	key := ui_key(ctx, id, loc)
	ref := open_element_2(ctx, key, style, default_theme().text_input, name = name)

	state := get_text_state(ctx.elements^, ref)
	if state.variant == nil {
		state.variant = textpkg.Text_Edit_State {
			buffer = textpkg.Text_Buffer{buf = fixed_buffer.Fixed_Buffer{buf = buf}},
		}
		set_text_state(ctx.elements, ref, state)
	}

	edit, is_editable := &state.variant.(textpkg.Text_Edit_State)
	assert(is_editable, "element change text state kind")

	text_view, text_alloc_err := textpkg.text_buffer_text(edit.buffer, ctx.frame_allocator)
	if text_alloc_err != .None {
		log.error("Error when trying to get text buffer text: ", text_alloc_err)
	}
	assert(text_alloc_err == .None)

	element_equip_text_2(ctx.elements, ref, text_view)

	cursor_pos := state.selection.active
	text_before_cursor := text_view[:cursor_pos]

	font_id := get_config(ctx.elements^, ref).layout.font_id
	intrinsic_size := textpkg.measure_text_intrinsic(text_before_cursor, &ctx.text_system, font_id)
	caret_x_offset := intrinsic_size.x

	scroll_region := get_scroll_region(ctx.elements^, ref)
	start := scroll_region.offset.x
	end := start + content_box_2(ctx.elements^, ref).size.x

	if caret_x_offset > end {
		diff := caret_x_offset - end
		scroll_region.offset.x += diff
		scroll_region.target_offset.x += diff
		set_scroll_region(ctx.elements, ref, scroll_region)
	} else if caret_x_offset < start {
		diff := start - caret_x_offset
		scroll_region.offset.x -= diff
		scroll_region.target_offset.x -= diff
		set_scroll_region(ctx.elements, ref, scroll_region)
	}

	comm := get_last_comm(ctx.elements^, ref)
	comm.text = text_view
	set_last_comm(ctx.elements, ref, comm)

	close_element_2(ctx)
	return comm
}

// ------------- Testing ------------- //

@(private)
Tree_Edge :: struct {
	parent: string,
	child:  string,
}

@(private)
find_ref_by_name :: proc(elements: UI_Elements, name: string) -> UI_Element_Ref {
	for i in 1 ..< MAX_ELEMENTS {
		if elements.used[i] && elements.elements[i].name == name {
			return make_element_ref(elements, i)
		}
	}

	assert(false, "test element not found")
	return NIL_REF
}

@(private)
build_test_tree :: proc(elements: ^UI_Elements, names: []string, edges: []Tree_Edge) {
	init_ui_elements(elements)

	for name, i in names {
		for prev in names[:i] {
			assert(prev != name, "duplicate element name in test tree")
		}
		ref := add_element(elements, {}, {}, name)
		assert(ref != NIL_REF)
	}

	for edge in edges {
		parent_ref := find_ref_by_name(elements^, edge.parent)
		child_ref := find_ref_by_name(elements^, edge.child)
		attach_child(elements, parent_ref, child_ref)
	}
}

@(private)
check_children :: proc(
	t: ^testing.T,
	names: []string,
	edges: []Tree_Edge,
	target: string,
	expected: []string,
	loc := #caller_location,
) {
	elements := new(UI_Elements)
	defer free(elements)

	build_test_tree(elements, names, edges)

	target_ref := find_ref_by_name(elements^, target)
	iter := make_child_element_iterator(elements, target_ref)

	for expected_name in expected {
		child, ok := next_child_element(&iter)
		if !testing.expect(t, ok, "child iterator ended early", loc = loc) {
			return
		}

		testing.expect_value(t, get_name(elements^, child), expected_name, loc = loc)
		testing.expect_value(t, get_parent(elements^, child), target_ref, loc = loc)
	}

	// Verify exhaustion stays false across repeated calls
	for _ in 0 ..< 2 {
		child, ok := next_child_element(&iter)
		testing.expect_value(t, ok, false, loc = loc)
		testing.expect_value(t, child, NIL_REF, loc = loc)
	}
}

@(private)
check_tree_traversal :: proc(
	t: ^testing.T,
	order: Traversal_Order,
	names: []string,
	edges: []Tree_Edge,
	start: string,
	expected: []string,
	loc := #caller_location,
) {

	elements := new(UI_Elements)
	defer free(elements)

	build_test_tree(elements, names, edges)

	start_ref := find_ref_by_name(elements^, start)
	iter := make_tree_iterator(elements, start_ref, order)

	for expected_name in expected {
		elem, ok := next_tree_element(&iter)
		if !testing.expect(t, ok, "tree iterator ended early", loc = loc) {
			return
		}

		testing.expect_value(t, get_name(elements^, elem), expected_name, loc = loc)
	}

	for _ in 0 ..< 2 {
		elem, ok := next_tree_element(&iter)
		testing.expect_value(t, ok, false, loc = loc)
		testing.expect_value(t, elem, NIL_REF, loc = loc)
	}
}

@(private)
check_live_elements :: proc(
	t: ^testing.T,
	elements: ^UI_Elements,
	expected: []string,
	loc := #caller_location,
) {
	iter := make_element_iterator(elements)

	for expected_name in expected {
		elem, ok := next_element(&iter)
		if !testing.expect(t, ok, "elements iterator ended early", loc = loc) {
			return
		}

		testing.expect_value(t, get_name(elements^, elem), expected_name, loc = loc)
	}

	for _ in 0 ..< 2 {
		elem, ok := next_element(&iter)
		testing.expect_value(t, ok, false, loc = loc)
		testing.expect_value(t, elem, NIL_REF, loc = loc)
	}
}


@(private)
check_remove_children :: proc(
	t: ^testing.T,
	names: []string,
	edges: []Tree_Edge,
	to_remove: []string,
	target: string,
	expected_children: []string,
	loc := #caller_location,
) {
	elements := new(UI_Elements)
	defer free(elements)

	build_test_tree(elements, names, edges)

	for name in to_remove {
		ref := find_ref_by_name(elements^, name)
		remove_element(elements, ref)
		testing.expect(
			t,
			!is_valid_ref(elements^, ref),
			"removed ref should be invalid",
			loc = loc,
		)
	}

	target_ref := find_ref_by_name(elements^, target)
	iter := make_child_element_iterator(elements, target_ref)

	for expected_name in expected_children {
		child, ok := next_child_element(&iter)
		if !testing.expect(t, ok, "child iterator ended early after remove", loc = loc) {
			return
		}
		testing.expect_value(t, get_name(elements^, child), expected_name, loc = loc)
	}

	child, ok := next_child_element(&iter)
	testing.expect_value(t, ok, false, loc = loc)
	testing.expect_value(t, child, NIL_REF, loc = loc)
}


@(test)
test_child_iterator_no_children :: proc(t: ^testing.T) {
	check_children(t, {"root"}, nil, "root", nil)
}

@(test)
test_child_iterator_single_child :: proc(t: ^testing.T) {
	check_children(t, {"root", "a"}, {{"root", "a"}}, "root", {"a"})
}

@(test)
test_child_iterator_multiple_children :: proc(t: ^testing.T) {
	check_children(
		t,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"root", "b"}, {"root", "c"}},
		"root",
		{"a", "b", "c"},
	)
}

@(test)
test_child_iterator_reversed_attach_order :: proc(t: ^testing.T) {
	check_children(
		t,
		{"root", "a", "b", "c"},
		{{"root", "c"}, {"root", "b"}, {"root", "a"}},
		"root",
		{"c", "b", "a"},
	)
}

@(test)
test_child_iterator_nested_hierarchy :: proc(t: ^testing.T) {
	names := []string{"root", "a", "b", "a1", "a2"}
	edges := []Tree_Edge{{"root", "a"}, {"root", "b"}, {"a", "a1"}, {"a", "a2"}}

	check_children(t, names, edges, "root", {"a", "b"})
	check_children(t, names, edges, "a", {"a1", "a2"})
	check_children(t, names, edges, "b", nil)
}

@(test)
test_tree_iterator_preorder_single_node :: proc(t: ^testing.T) {
	check_tree_traversal(t, .Pre_Order, {"root"}, nil, "root", {"root"})
}

@(test)
test_tree_iterator_preorder_chain :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Pre_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"a", "b"}, {"b", "c"}},
		"root",
		{"root", "a", "b", "c"},
	)
}

@(test)
test_tree_iterator_preorder_flat_siblings :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Pre_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"root", "b"}, {"root", "c"}},
		"root",
		{"root", "a", "b", "c"},
	)
}

@(test)
test_tree_iterator_preorder_mixed_tree :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "a2_1", "b", "c", "c1"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"a2", "a2_1"},
		{"c", "c1"},
	}

	check_tree_traversal(
		t,
		.Pre_Order,
		names,
		edges,
		"root",
		{"root", "a", "a1", "a2", "a2_1", "b", "c", "c1"},
	)
}

@(test)
test_tree_iterator_preorder_subtree :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "a2_1", "b", "c"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"a2", "a2_1"},
	}

	// Subtree with children must not leak into b or c
	check_tree_traversal(t, .Pre_Order, names, edges, "a", {"a", "a1", "a2", "a2_1"})
	// Leaf subtree with siblings must only yield itself
	check_tree_traversal(t, .Pre_Order, names, edges, "b", {"b"})
}

@(test)
test_tree_iterator_postorder_single_node :: proc(t: ^testing.T) {
	check_tree_traversal(t, .Post_Order, {"root"}, nil, "root", {"root"})
}

@(test)
test_tree_iterator_postorder_chain :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Post_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"a", "b"}, {"b", "c"}},
		"root",
		{"c", "b", "a", "root"},
	)
}

@(test)
test_tree_iterator_postorder_flat_siblings :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Post_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"root", "b"}, {"root", "c"}},
		"root",
		{"a", "b", "c", "root"},
	)
}

@(test)
test_tree_iterator_postorder_mixed_tree :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "a2_1", "b", "c", "c1"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"a2", "a2_1"},
		{"c", "c1"},
	}

	check_tree_traversal(
		t,
		.Post_Order,
		names,
		edges,
		"root",
		{"a1", "a2_1", "a2", "a", "b", "c1", "c", "root"},
	)
}

@(test)
test_tree_iterator_postorder_subtree :: proc(t: ^testing.T) {

	names := []string{"root", "a", "a1", "a2", "a2_1", "b", "c"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"a2", "a2_1"},
	}

	check_tree_traversal(t, .Post_Order, names, edges, "a", {"a1", "a2_1", "a2", "a"})
	check_tree_traversal(t, .Post_Order, names, edges, "b", {"b"})
}

@(test)
test_tree_iterator_reverse_postorder_single_node :: proc(t: ^testing.T) {
	check_tree_traversal(t, .Reverse_Post_Order, {"root"}, nil, "root", {"root"})
}

@(test)
test_tree_iterator_reverse_postorder_chain :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Reverse_Post_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"a", "b"}, {"b", "c"}},
		"root",
		{"c", "b", "a", "root"},
	)
}

@(test)
test_tree_iterator_reverse_postorder_flat_siblings :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Reverse_Post_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"root", "b"}, {"root", "c"}},
		"root",
		{"c", "b", "a", "root"},
	)
}

@(test)
test_tree_iterator_reverse_postorder_mixed_tree :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "a2_1", "b", "c", "c1"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"a2", "a2_1"},
		{"c", "c1"},
	}

	check_tree_traversal(
		t,
		.Reverse_Post_Order,
		names,
		edges,
		"root",
		{"c1", "c", "b", "a2_1", "a2", "a1", "a", "root"},
	)
}

@(test)
test_tree_iterator_reverse_postorder_subtree :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "a2_1", "b", "c"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"a2", "a2_1"},
	}

	check_tree_traversal(t, .Reverse_Post_Order, names, edges, "a", {"a2_1", "a2", "a1", "a"})
	check_tree_traversal(t, .Reverse_Post_Order, names, edges, "b", {"b"})
}

@(test)
test_elements_iterator_and_generation_reuse :: proc(t: ^testing.T) {
	elements := new(UI_Elements)
	defer free(elements)
	init_ui_elements(elements)

	check_live_elements(t, elements, nil)

	a := add_element(elements, {}, {}, "a")
	b := add_element(elements, {}, {}, "b")
	c := add_element(elements, {}, {}, "c")
	check_live_elements(t, elements, {"a", "b", "c"})

	remove_element(elements, b)
	testing.expect(t, !is_valid_ref(elements^, b))
	check_live_elements(t, elements, {"a", "c"})

	// Reusing b's freed slot must bump generation so old ref b stays invalid
	d := add_element(elements, {}, {}, "d")
	testing.expect(t, is_valid_ref(elements^, d))
	testing.expect(t, !is_valid_ref(elements^, b))
	check_live_elements(t, elements, {"a", "d", "c"})

	remove_element(elements, a)
	remove_element(elements, c)
	remove_element(elements, d)
	check_live_elements(t, elements, nil)
}

@(test)
test_remove_child_positions :: proc(t: ^testing.T) {
	names := []string{"root", "a", "b", "c"}
	edges := []Tree_Edge{{"root", "a"}, {"root", "b"}, {"root", "c"}}

	// Remove first child
	check_remove_children(t, names, edges, {"a"}, "root", {"b", "c"})

	// Remove middle child
	check_remove_children(t, names, edges, {"b"}, "root", {"a", "c"})

	// Remove last child
	check_remove_children(t, names, edges, {"c"}, "root", {"a", "b"})

	// Remove all children
	check_remove_children(t, names, edges, {"a", "b", "c"}, "root", nil)
}
