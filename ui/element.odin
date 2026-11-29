package ui

import "core:testing"

import base "../base"
import textpkg "../text"

MAX_ELEMENTS :: 1024

UI_Element :: struct {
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
	last_comm:               Comm,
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

NIL_REF :: UI_Element_Ref{}

UI_Elements :: struct {
	elements:   [MAX_ELEMENTS]UI_Element,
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
			// This is the last free element when initializing the free list.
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

		// The first_free needs to point to the next free at its index.
		elements.first_free = elements.next_free[slot]

		// This slot is now taken, so the next_free for this slot / idx
		// should be updated to point to nil.
		elements.next_free[slot] = 0
		return {slot, elements.gen[slot]}
	} else {
		return NIL_REF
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

// Never store the returned pointer across frames or expose it publicly
@(private)
@(require_results)
get_element_ptr :: proc(elements: ^UI_Elements, ref: UI_Element_Ref) -> ^UI_Element {
	return &elements.elements[deref(elements^, ref)]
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
	return NIL_REF, false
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
get_last_comm :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Comm {
	return elements.elements[deref(elements, ref)].last_comm
}

set_last_comm :: proc(elements: ^UI_Elements, ref: UI_Element_Ref, last_comm: Comm) {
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
