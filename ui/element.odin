package ui

import "core:math"
import "core:mem"
import "core:testing"

import base "../base"
import textpkg "../text"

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
	text_layout_cache_entry: Text_Layout_Cache_Entry,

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
	elements:     []UI_Element,
	used:         []bool,
	gen:          []int,
	next_free:    []int,
	grow_scratch: []UI_Element_Ref,
	first_free:   int,
	key_table:    Key_Table,
}

@(require_results)
elements_memory_size :: proc(max_elements: int) -> int {
	assert(max_elements > 0, "max_elements must be > 0")
	slice_bytes :: proc($T: typeid, count: int) -> int {
		return count * size_of(T) + align_of(T) - 1
	}

	slots := max_elements + 1
	table_cap := math.next_power_of_two(max_elements * 2)
	return(
		slice_bytes(UI_Element, slots) +
		slice_bytes(bool, slots) +
		slice_bytes(int, slots) * 2 +
		slice_bytes(UI_Element_Ref, max_elements) +
		slice_bytes(Key_Table_Entry, table_cap) \
	)
}

// Carves all backing slices out of caller-owned backing_mem, fitting as many
// elements as backing_mem can hold. No heap allocations and no deinit required.
@(private)
init_ui_elements :: proc(elements: ^UI_Elements, backing_mem: []u8) {
	lo := 0
	hi := len(backing_mem) / size_of(UI_Element)
	for lo < hi {
		mid := lo + (hi - lo + 1) / 2
		if elements_memory_size(mid) <= len(backing_mem) {
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	max_elements := lo
	assert(max_elements > 0, "backing_mem is too small to hold even 1 UI element")

	carve :: proc(arena: ^mem.Arena, $T: typeid, count: int) -> []T {
		s, err := make([]T, count, mem.arena_allocator(arena))
		assert(err == .None)
		return s
	}

	arena: mem.Arena
	mem.arena_init(&arena, backing_mem)

	slots := max_elements + 1
	table_cap := math.next_power_of_two(max_elements * 2)

	elements^ = {
		elements     = carve(&arena, UI_Element, slots),
		used         = carve(&arena, bool, slots),
		gen          = carve(&arena, int, slots),
		next_free    = carve(&arena, int, slots),
		grow_scratch = carve(&arena, UI_Element_Ref, max_elements),
		first_free   = 1,
	}
	init_key_table(&elements.key_table, carve(&arena, Key_Table_Entry, table_cap))

	// Init the free list, starting at idx 1, since the 0th index is the nil instance.
	// The last slot's next_free stays 0 (nil sentinel).
	for i in 1 ..< slots - 1 {
		elements.next_free[i] = i + 1
	}
}

add_element :: proc(
	elements: ^UI_Elements,
	key: UI_Key,
	element_config: Element_Config,
	name: string,
) -> UI_Element_Ref {
	slot := elements.first_free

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

		if key != ui_key_null() {
			insert_err := key_table_insert(&elements.key_table, key, slot)
			assert(insert_err == .None, "failed to insert key into key_table")
		}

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

	if current.key != ui_key_null() {
		removed := key_table_remove(&elements.key_table, current.key)
		assert(removed, "element key missing from key_table on remove")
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

// Clears per-frame hierarchy links and frame-allocated names before frame_allocator resets.
clear_hierarchy :: proc(elements: ^UI_Elements) {
	for i in 1 ..< len(elements.elements) {
		if elements.used[i] {
			elem := &elements.elements[i]
			elem.parent_idx = 0
			elem.first_child_idx = 0
			elem.next_sibling_idx = 0
			elem.prev_sibling_idx = 0
			elem.name = ""
		}
	}
}

@(require_results)
is_valid_ref :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> bool {
	return(
		ref.idx > 0 &&
		ref.idx < len(elements.elements) &&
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
find_element_by_key :: proc(
	elements: UI_Elements,
	key: UI_Key,
) -> (
	ref: UI_Element_Ref,
	found: bool,
) {
	if slot, ok := key_table_find(elements.key_table, key); ok {
		assert(elements.used[slot] && elements.elements[slot].key == key)
		ref = make_element_ref(elements, slot)
		found = true
	}

	return ref, found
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
	for iter.idx < len(iter.elements.elements) {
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
}

@(require_results)
make_child_element_iterator :: proc(
	elements: ^UI_Elements,
	parent_ref: UI_Element_Ref,
) -> Child_Iterator {
	first_child := elements.elements[deref(elements^, parent_ref)].first_child_idx

	return {elements = elements, idx = first_child, first_child_idx = first_child, visited = 0}
}

@(require_results)
next_child_element :: proc(iter: ^Child_Iterator) -> (UI_Element_Ref, bool) {

	if iter.idx == 0 {
		return NIL_REF, false
	}

	assert(iter.visited < len(iter.elements.elements))
	iter.visited += 1

	child_ref := make_element_ref(iter.elements^, iter.idx)
	assert(is_valid_ref(iter.elements^, child_ref))

	next := iter.elements.elements[iter.idx].next_sibling_idx
	if next == iter.first_child_idx {
		iter.idx = 0
	} else {
		iter.idx = next
	}

	return child_ref, true
}

Traversal_Order :: enum {
	Pre_Order,
	Post_Order,
	Reverse_Post_Order,
	Reverse_Pre_Order,
}

Tree_Iterator :: struct {
	elements:      ^UI_Elements,
	root_idx:      int,
	curr_idx:      int,
	order:         Traversal_Order,
	iter_count:    int,
	max_iters:     int,
	skip_children: bool,
}

@(require_results)
make_tree_iterator :: proc(
	elements: ^UI_Elements,
	root_ref: UI_Element_Ref,
	order: Traversal_Order,
) -> Tree_Iterator {
	it := Tree_Iterator {
		elements = elements,
		order    = order,
	}
	if elements != nil {
		if is_valid_ref(elements^, root_ref) {
			it.root_idx = root_ref.idx
		}
		it.max_iters = len(elements.elements)
	}
	return it
}

@(require_results)
next_tree_element :: proc(it: ^Tree_Iterator) -> (ref: UI_Element_Ref, ok: bool) {
	yield_idx := 0

	is_first_step := it.iter_count == 0
	has_more := is_first_step || it.curr_idx != 0
	can_step := it.elements != nil && it.root_idx != 0 && it.iter_count < it.max_iters && has_more

	if can_step {
		elems := it.elements.elements
		max_hops := len(elems)

		switch it.order {
		case .Pre_Order, .Reverse_Post_Order:
			right_to_left := it.order == .Reverse_Post_Order

			if is_first_step {
				it.curr_idx = it.root_idx
			} else {
				climb_idx := it.curr_idx
				first_child := elems[climb_idx].first_child_idx

				if it.skip_children || first_child == 0 {
					next_idx := 0
					hops := 0

					for climb_idx != it.root_idx && next_idx == 0 && hops < max_hops {
						node := &elems[climb_idx]
						assert(node.parent_idx != 0, "non-root element has no parent")

						parent := &elems[node.parent_idx]
						at_last_sib :=
							right_to_left ? (climb_idx == parent.first_child_idx) : (node.next_sibling_idx == parent.first_child_idx)

						if at_last_sib {
							climb_idx = node.parent_idx
						} else {
							next_idx =
								right_to_left ? node.prev_sibling_idx : node.next_sibling_idx
						}
						hops += 1
					}

					assert(hops < max_hops, "cycle detected while climbing tree")
					it.curr_idx = next_idx
				} else {
					last_child := elems[first_child].prev_sibling_idx
					it.curr_idx = right_to_left ? last_child : first_child
				}
			}

			it.skip_children = false
			yield_idx = it.curr_idx

		case .Post_Order, .Reverse_Pre_Order:
			right_to_left := it.order == .Reverse_Pre_Order

			descend_to_leaf :: proc(
				elems: []UI_Element,
				start_idx: int,
				right_to_left: bool,
			) -> int {
				idx := start_idx
				hops := 0
				for elems[idx].first_child_idx != 0 && hops < len(elems) {
					first_child := elems[idx].first_child_idx
					last_child := elems[first_child].prev_sibling_idx
					idx = right_to_left ? last_child : first_child
					hops += 1
				}
				assert(hops < len(elems), "cycle detected while descending tree")
				return (hops == len(elems)) ? 0 : idx
			}

			if is_first_step {
				it.curr_idx = descend_to_leaf(elems, it.root_idx, right_to_left)
			}

			yield_idx = it.curr_idx

			if yield_idx > 0 {
				node := &elems[yield_idx]
				if yield_idx == it.root_idx {
					it.curr_idx = 0
				} else {
					assert(node.parent_idx != 0, "non-root element has no parent")
					parent := &elems[node.parent_idx]
					at_last_sib :=
						right_to_left ? (yield_idx == parent.first_child_idx) : (node.next_sibling_idx == parent.first_child_idx)

					if at_last_sib {
						it.curr_idx = node.parent_idx
					} else {
						next_sib := right_to_left ? node.prev_sibling_idx : node.next_sibling_idx
						it.curr_idx = descend_to_leaf(elems, next_sib, right_to_left)
					}
				}
			}
		}
	}

	if yield_idx > 0 {
		it.iter_count += 1
		ref = make_element_ref(it.elements^, yield_idx)
		ok = true
	}

	return ref, ok
}

// ---------- Getters ---------- //

@(require_results)
get_name :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> string {
	return elements.elements[deref(elements, ref)].name
}

@(require_results)
get_key :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> UI_Key {
	return elements.elements[deref(elements, ref)].key
}

@(require_results)
get_position :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Vec2 {
	return elements.elements[deref(elements, ref)].position
}

@(require_results)
get_size :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> base.Vec2 {
	return elements.elements[deref(elements, ref)].size
}

@(require_results)
get_scroll_region :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Scroll_Region {
	return elements.elements[deref(elements, ref)].scroll_region
}

@(require_results)
get_config :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Element_Config {
	return elements.elements[deref(elements, ref)].config
}

@(require_results)
get_last_comm :: proc(elements: UI_Elements, ref: UI_Element_Ref) -> Comm {
	return elements.elements[deref(elements, ref)].last_comm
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

// ------------- Testing ------------- //

@(private)
Tree_Edge :: struct {
	parent: string,
	child:  string,
}

@(private)
find_ref_by_name :: proc(elements: UI_Elements, name: string) -> UI_Element_Ref {
	for i in 1 ..< len(elements.elements) {
		if elements.used[i] && elements.elements[i].name == name {
			return make_element_ref(elements, i)
		}
	}

	assert(false, "test element not found")
	return NIL_REF
}

@(private)
build_test_tree :: proc(
	elements: ^UI_Elements,
	names: []string,
	edges: []Tree_Edge,
) -> (
	backing: []u8,
) {
	cap := max(len(names), 16)
	backing = make([]u8, elements_memory_size(cap), context.allocator)
	init_ui_elements(elements, backing)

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
	return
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
	elements: UI_Elements
	backing := build_test_tree(&elements, names, edges)
	defer delete(backing)

	target_ref := find_ref_by_name(elements, target)
	iter := make_child_element_iterator(&elements, target_ref)

	for expected_name in expected {
		child, ok := next_child_element(&iter)
		if !testing.expect(t, ok, "child iterator ended early", loc = loc) {
			return
		}

		testing.expect_value(t, get_name(elements, child), expected_name, loc = loc)
		testing.expect_value(t, get_parent(elements, child), target_ref, loc = loc)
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
	skip_names: []string = nil,
	loc := #caller_location,
) {
	elements: UI_Elements
	backing := build_test_tree(&elements, names, edges)
	defer delete(backing)

	start_ref := find_ref_by_name(elements, start)
	iter := make_tree_iterator(&elements, start_ref, order)

	for expected_name in expected {
		elem, ok := next_tree_element(&iter)
		if !testing.expect(t, ok, "tree iterator ended early", loc = loc) {
			return
		}

		elem_name := get_name(elements, elem)
		testing.expect_value(t, elem_name, expected_name, loc = loc)

		for skip_name in skip_names {
			if skip_name == elem_name {
				iter.skip_children = true
			}
		}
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
	elements: UI_Elements
	backing := build_test_tree(&elements, names, edges)
	defer delete(backing)

	for name in to_remove {
		ref := find_ref_by_name(elements, name)
		remove_element(&elements, ref)
		testing.expect(t, !is_valid_ref(elements, ref), "removed ref should be invalid", loc = loc)
	}

	target_ref := find_ref_by_name(elements, target)
	iter := make_child_element_iterator(&elements, target_ref)

	for expected_name in expected_children {
		child, ok := next_child_element(&iter)
		if !testing.expect(t, ok, "child iterator ended early after remove", loc = loc) {
			return
		}
		testing.expect_value(t, get_name(elements, child), expected_name, loc = loc)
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
		{"root", "a", "b", "c"},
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
		{"root", "c", "b", "a"},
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
		{"root", "c", "c1", "b", "a", "a2", "a2_1", "a1"},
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

	check_tree_traversal(t, .Reverse_Post_Order, names, edges, "a", {"a", "a2", "a2_1", "a1"})
	check_tree_traversal(t, .Reverse_Post_Order, names, edges, "b", {"b"})
}

@(test)
test_tree_iterator_reverse_preorder_single_node :: proc(t: ^testing.T) {
	check_tree_traversal(t, .Reverse_Pre_Order, {"root"}, nil, "root", {"root"})
}

@(test)
test_tree_iterator_reverse_preorder_chain :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Reverse_Pre_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"a", "b"}, {"b", "c"}},
		"root",
		{"c", "b", "a", "root"},
	)
}

@(test)
test_tree_iterator_reverse_preorder_flat_siblings :: proc(t: ^testing.T) {
	check_tree_traversal(
		t,
		.Reverse_Pre_Order,
		{"root", "a", "b", "c"},
		{{"root", "a"}, {"root", "b"}, {"root", "c"}},
		"root",
		{"c", "b", "a", "root"},
	)
}

@(test)
test_tree_iterator_reverse_preorder_mixed_tree :: proc(t: ^testing.T) {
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
		.Reverse_Pre_Order,
		names,
		edges,
		"root",
		{"c1", "c", "b", "a2_1", "a2", "a1", "a", "root"},
	)
}

@(test)
test_tree_iterator_reverse_preorder_subtree :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "a2_1", "b", "c"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"a2", "a2_1"},
	}

	check_tree_traversal(t, .Reverse_Pre_Order, names, edges, "a", {"a2_1", "a2", "a1", "a"})
	check_tree_traversal(t, .Reverse_Pre_Order, names, edges, "b", {"b"})
}

@(test)
test_tree_iterator_skip_children_preorder :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "b", "b1", "c", "c1"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"b", "b1"},
		{"c", "c1"},
	}

	// Skip a single subtree
	check_tree_traversal(
		t,
		.Pre_Order,
		names,
		edges,
		"root",
		{"root", "a", "b", "b1", "c", "c1"},
		skip_names = {"a"},
	)

	// Skip multiple subtrees
	check_tree_traversal(
		t,
		.Pre_Order,
		names,
		edges,
		"root",
		{"root", "a", "b", "b1", "c"},
		skip_names = {"a", "c"},
	)

	// Setting skip_children on a leaf (a2) must reset before visiting b's child (b1)
	check_tree_traversal(
		t,
		.Pre_Order,
		names,
		edges,
		"root",
		{"root", "a", "a1", "a2", "b", "b1", "c", "c1"},
		skip_names = {"a2"},
	)

	// Skip the root itself
	check_tree_traversal(t, .Pre_Order, names, edges, "root", {"root"}, skip_names = {"root"})
}

@(test)
test_tree_iterator_skip_children_reverse_postorder :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "b", "b1", "c", "c1"}
	edges := []Tree_Edge {
		{"root", "a"},
		{"root", "b"},
		{"root", "c"},
		{"a", "a1"},
		{"a", "a2"},
		{"b", "b1"},
		{"c", "c1"},
	}

	// Skip rightmost subtree (c)
	check_tree_traversal(
		t,
		.Reverse_Post_Order,
		names,
		edges,
		"root",
		{"root", "c", "b", "b1", "a", "a2", "a1"},
		skip_names = {"c"},
	)

	// Setting skip_children on a leaf (c1) must reset before visiting b's child (b1)
	check_tree_traversal(
		t,
		.Reverse_Post_Order,
		names,
		edges,
		"root",
		{"root", "c", "c1", "b", "b1", "a", "a2", "a1"},
		skip_names = {"c1"},
	)

	// Skip the root itself
	check_tree_traversal(
		t,
		.Reverse_Post_Order,
		names,
		edges,
		"root",
		{"root"},
		skip_names = {"root"},
	)
}

@(test)
test_tree_iterator_skip_children_subtree_and_bottom_up :: proc(t: ^testing.T) {
	names := []string{"root", "a", "a1", "a2", "b", "c"}
	edges := []Tree_Edge{{"root", "a"}, {"root", "b"}, {"root", "c"}, {"a", "a1"}, {"a", "a2"}}

	// Starting at "a", skipping its children must stop at "a" and not leak into b or c
	check_tree_traversal(
		t,
		.Pre_Order,
		names,
		edges,
		start = "a",
		expected = {"a"},
		skip_names = {"a"},
	)
	check_tree_traversal(
		t,
		.Reverse_Post_Order,
		names,
		edges,
		start = "a",
		expected = {"a"},
		skip_names = {"a"},
	)

	// Setting skip_children during bottom-up passes is safely ignored
	check_tree_traversal(
		t,
		.Post_Order,
		names,
		edges,
		"root",
		{"a1", "a2", "a", "b", "c", "root"},
		skip_names = {"a", "root"},
	)
	check_tree_traversal(
		t,
		.Reverse_Pre_Order,
		names,
		edges,
		"root",
		{"c", "b", "a2", "a1", "a", "root"},
		skip_names = {"a", "root"},
	)
}

@(test)
test_elements_iterator_and_generation_reuse :: proc(t: ^testing.T) {
	backing := make([]u8, elements_memory_size(16), context.allocator)
	defer delete(backing)
	elements: UI_Elements
	init_ui_elements(&elements, backing)

	check_live_elements(t, &elements, nil)

	a := add_element(&elements, {}, {}, "a")
	b := add_element(&elements, {}, {}, "b")
	c := add_element(&elements, {}, {}, "c")
	check_live_elements(t, &elements, {"a", "b", "c"})

	remove_element(&elements, b)
	testing.expect(t, !is_valid_ref(elements, b))
	check_live_elements(t, &elements, {"a", "c"})

	// Reusing b's freed slot must bump generation so old ref b stays invalid
	d := add_element(&elements, {}, {}, "d")
	testing.expect(t, is_valid_ref(elements, d))
	testing.expect(t, !is_valid_ref(elements, b))
	check_live_elements(t, &elements, {"a", "d", "c"})

	remove_element(&elements, a)
	remove_element(&elements, c)
	remove_element(&elements, d)
	check_live_elements(t, &elements, nil)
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

@(private = "file")
expect_key_lookup :: proc(
	t: ^testing.T,
	elements: UI_Elements,
	key: UI_Key,
	expected_ref: UI_Element_Ref,
	loc := #caller_location,
) {
	ref, found := find_element_by_key(elements, key)
	testing.expect_value(t, found, expected_ref != NIL_REF, loc = loc)
	testing.expect_value(t, ref, expected_ref, loc = loc)
}

@(test)
test_find_element_by_key_lifecycle :: proc(t: ^testing.T) {
	backing := make([]u8, elements_memory_size(16), context.allocator)
	defer delete(backing)
	elements: UI_Elements
	init_ui_elements(&elements, backing)

	ka := ui_key_from_string("a")
	kb := ui_key_from_string("b")

	anon := add_element(&elements, ui_key_null(), {}, "anon")
	a := add_element(&elements, ka, {}, "a")
	b := add_element(&elements, kb, {}, "b")

	expect_key_lookup(t, elements, ui_key_null(), NIL_REF)
	expect_key_lookup(t, elements, ka, a)
	expect_key_lookup(t, elements, kb, b)

	remove_element(&elements, a)
	expect_key_lookup(t, elements, ka, NIL_REF)
	expect_key_lookup(t, elements, kb, b)

	// Re-adding ka reuses the freed slot with a bumped generation
	a2 := add_element(&elements, ka, {}, "a2")
	testing.expect(t, a2 != a)
	expect_key_lookup(t, elements, ka, a2)

	remove_element(&elements, anon)
	remove_element(&elements, a2)
	remove_element(&elements, b)
}

@(test)
test_elements_configurable_capacity_and_exhaustion :: proc(t: ^testing.T) {
	// Verify non-power-of-two and small capacities grant exact usable slots and handle exhaustion,
	// even when backing_mem starts at an unaligned byte offset.
	for cap in ([?]int{1, 3, 10}) {
		raw := make([]u8, elements_memory_size(cap) + 1, context.allocator)
		defer delete(raw)
		elements: UI_Elements
		init_ui_elements(&elements, raw[1:])

		first_ref: UI_Element_Ref
		for i in 0 ..< cap {
			k := UI_Key {
				hash = hash_u64(u64(i + 1)),
			}
			ref := add_element(&elements, k, {}, "")
			if i == 0 {
				first_ref = ref
			}
			testing.expect(t, ref != NIL_REF, "expected slot allocation within capacity")
			expect_key_lookup(t, elements, k, ref)
		}

		// Pool is full -> next allocation returns NIL_REF.
		testing.expect_value(t, add_element(&elements, {}, {}, ""), NIL_REF)

		// Removing one slot allows one more allocation.
		remove_element(&elements, first_ref)
		testing.expect(t, add_element(&elements, UI_Key{hash = hash_u64(999)}, {}, "") != NIL_REF)
		testing.expect_value(t, add_element(&elements, {}, {}, ""), NIL_REF)
	}

	// Verify an arbitrary fixed byte budget derives the maximum capacity that fits.
	budget := make([]u8, 64 * mem.Kilobyte, context.allocator)
	defer delete(budget)
	elements: UI_Elements
	init_ui_elements(&elements, budget)
	derived_cap := len(elements.elements) - 1
	testing.expect(t, derived_cap > 0)
	testing.expect(t, elements_memory_size(derived_cap) <= len(budget))
	testing.expect(t, elements_memory_size(derived_cap + 1) > len(budget))
}
