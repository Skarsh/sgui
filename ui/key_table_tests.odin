package ui

import "core:testing"

@(private = "file")
Test_Entry :: struct {
	id:   string,
	slot: int,
}

@(private = "file")
MAX_TEST_TABLE_CAP :: 8

@(private = "file")
@(require_results)
build_test_table :: proc(backing: []Key_Table_Entry, initial: []Test_Entry) -> Key_Table {
	table: Key_Table
	init_key_table(&table, backing)
	for entry in initial {
		err := key_table_insert(&table, ui_key_from_string(entry.id), entry.slot)
		assert(err == .None)
	}
	return table
}

@(private = "file")
check_table :: proc(
	t: ^testing.T,
	table: Key_Table,
	expected: []Test_Entry,
	loc := #caller_location,
) {
	occupied := 0
	for entry in table.entries {
		if entry.slot != 0 {
			occupied += 1
		}
	}
	testing.expectf(
		t,
		occupied == len(expected),
		"expected %d occupied entries, got %d",
		len(expected),
		occupied,
		loc = loc,
	)

	for entry in expected {
		slot, found := key_table_find(table, ui_key_from_string(entry.id))
		testing.expectf(
			t,
			found && slot == entry.slot,
			"id %q: expected (%v, true), got (%v, %v)",
			entry.id,
			entry.slot,
			slot,
			found,
			loc = loc,
		)
	}
}

@(private = "file")
check_insert :: proc(
	t: ^testing.T,
	n: int,
	initial: []Test_Entry,
	entry: Test_Entry,
	expected_err: Key_Table_Error,
	expected: []Test_Entry,
	loc := #caller_location,
) {
	backing: [MAX_TEST_TABLE_CAP]Key_Table_Entry
	assert(n <= len(backing))
	table := build_test_table(backing[:n], initial)
	err := key_table_insert(&table, ui_key_from_string(entry.id), entry.slot)
	testing.expectf(
		t,
		err == expected_err,
		"n=%d, inserting %q -> %v: expected error %v, got %v",
		n,
		entry.id,
		entry.slot,
		expected_err,
		err,
		loc = loc,
	)
	check_table(t, table, expected, loc = loc)
}

// Empty id tests ui_key_null().
@(private = "file")
check_find :: proc(
	t: ^testing.T,
	n: int,
	initial: []Test_Entry,
	id: string,
	expected_slot: int,
	expected_found: bool,
	loc := #caller_location,
) {
	backing: [MAX_TEST_TABLE_CAP]Key_Table_Entry
	assert(n <= len(backing))
	table := build_test_table(backing[:n], initial)
	key := ui_key_null() if id == "" else ui_key_from_string(id)
	slot, found := key_table_find(table, key)
	testing.expectf(
		t,
		slot == expected_slot && found == expected_found,
		"n=%d, finding %q: expected (%v, %v), got (%v, %v)",
		n,
		id,
		expected_slot,
		expected_found,
		slot,
		found,
		loc = loc,
	)
}

// Empty id tests ui_key_null().
@(private = "file")
check_remove :: proc(
	t: ^testing.T,
	n: int,
	initial: []Test_Entry,
	id: string,
	expected_removed: bool,
	expected: []Test_Entry,
	loc := #caller_location,
) {
	backing: [MAX_TEST_TABLE_CAP]Key_Table_Entry
	assert(n <= len(backing))
	table := build_test_table(backing[:n], initial)
	key := ui_key_null() if id == "" else ui_key_from_string(id)
	removed := key_table_remove(&table, key)
	testing.expectf(
		t,
		removed == expected_removed,
		"n=%d, removing %q: expected %v, got %v",
		n,
		id,
		expected_removed,
		removed,
		loc = loc,
	)

	slot, found := key_table_find(table, key)
	testing.expectf(
		t,
		!found && slot == 0,
		"n=%d, %q should not be found after remove, got (%v, %v)",
		n,
		id,
		slot,
		found,
		loc = loc,
	)

	check_table(t, table, expected, loc = loc)
}

@(test)
test_key_table_insert :: proc(t: ^testing.T) {
	check_insert(t, 8, nil, {"a", 1}, .None, {{"a", 1}})
	check_insert(t, 8, {{"a", 1}}, {"b", 2}, .None, {{"a", 1}, {"b", 2}})
	check_insert(t, 8, {{"a", 1}}, {"a", 99}, .Duplicate_Key, {{"a", 1}})

	// Filling a small table to capacity, then duplicate and overflow
	three := []Test_Entry{{"a", 1}, {"b", 2}, {"c", 3}}
	full := []Test_Entry{{"a", 1}, {"b", 2}, {"c", 3}, {"d", 4}}
	check_insert(t, 4, three, {"d", 4}, .None, full)
	check_insert(t, 4, full, {"d", 99}, .Duplicate_Key, full)
	check_insert(t, 4, full, {"e", 5}, .Table_Full, full)

	// Minimum size N = 1
	check_insert(t, 1, nil, {"a", 1}, .None, {{"a", 1}})
	check_insert(t, 1, {{"a", 1}}, {"a", 2}, .Duplicate_Key, {{"a", 1}})
	check_insert(t, 1, {{"a", 1}}, {"b", 2}, .Table_Full, {{"a", 1}})
}

@(test)
test_key_table_find :: proc(t: ^testing.T) {
	// Empty table and null key
	check_find(t, 8, nil, "a", 0, false)
	check_find(t, 8, nil, "", 0, false)
	check_find(t, 8, {{"a", 1}}, "", 0, false)

	// Hits and miss
	check_find(t, 8, {{"a", 1}, {"b", 2}}, "a", 1, true)
	check_find(t, 8, {{"a", 1}, {"b", 2}}, "b", 2, true)
	check_find(t, 8, {{"a", 1}, {"b", 2}}, "c", 0, false)

	// Full table: hits and miss with zero empty buckets
	full := []Test_Entry{{"a", 1}, {"b", 2}, {"c", 3}, {"d", 4}}
	check_find(t, 4, full, "a", 1, true)
	check_find(t, 4, full, "b", 2, true)
	check_find(t, 4, full, "c", 3, true)
	check_find(t, 4, full, "d", 4, true)
	check_find(t, 4, full, "e", 0, false)

	// Minimum size N = 1
	check_find(t, 1, {{"a", 7}}, "a", 7, true)
	check_find(t, 1, {{"a", 7}}, "b", 0, false)
}

@(test)
test_key_table_remove :: proc(t: ^testing.T) {
	// Empty table, missing key, and null key
	check_remove(t, 8, nil, "a", false, nil)
	check_remove(t, 8, nil, "", false, nil)
	check_remove(t, 8, {{"a", 1}}, "", false, {{"a", 1}})
	check_remove(t, 8, {{"a", 1}}, "b", false, {{"a", 1}})

	// Single entry and basic removal
	check_remove(t, 8, {{"a", 1}}, "a", true, nil)
	check_remove(t, 8, {{"a", 1}, {"b", 2}}, "a", true, {{"b", 2}})
	check_remove(t, 8, {{"a", 1}, {"b", 2}}, "b", true, {{"a", 1}})

	// Removing each entry from a full table exercises collisions, wrap-around, and shifting
	full := []Test_Entry{{"a", 1}, {"b", 2}, {"c", 3}, {"d", 4}}
	check_remove(t, 4, full, "a", true, {{"b", 2}, {"c", 3}, {"d", 4}})
	check_remove(t, 4, full, "b", true, {{"a", 1}, {"c", 3}, {"d", 4}})
	check_remove(t, 4, full, "c", true, {{"a", 1}, {"b", 2}, {"d", 4}})
	check_remove(t, 4, full, "d", true, {{"a", 1}, {"b", 2}, {"c", 3}})
	check_remove(t, 4, full, "e", false, full)

	// Small edge sizes N = 1 and N = 2
	check_remove(t, 1, {{"a", 1}}, "a", true, nil)
	check_remove(t, 1, {{"a", 1}}, "b", false, {{"a", 1}})
	check_remove(t, 2, {{"a", 1}, {"b", 2}}, "a", true, {{"b", 2}})
	check_remove(t, 2, {{"a", 1}, {"b", 2}}, "b", true, {{"a", 1}})
}

@(test)
test_key_table_reinsert :: proc(t: ^testing.T) {
	backing: [8]Key_Table_Entry
	table: Key_Table
	init_key_table(&table, backing[:])
	key := ui_key_from_string("reused")

	testing.expect_value(t, key_table_insert(&table, key, 1), Key_Table_Error.None)
	testing.expect_value(t, key_table_remove(&table, key), true)
	testing.expect_value(t, key_table_insert(&table, key, 9), Key_Table_Error.None)

	slot, found := key_table_find(table, key)
	testing.expect_value(t, found, true)
	testing.expect_value(t, slot, 9)
}

@(test)
test_key_table_churn :: proc(t: ^testing.T) {
	backing: [8]Key_Table_Entry
	table: Key_Table
	init_key_table(&table, backing[:])

	// Keep one anchor key alive while churning 8 rounds x 4 keys through a size-8 table.
	anchor := ui_key_from_string("anchor")
	testing.expect_value(t, key_table_insert(&table, anchor, 1), Key_Table_Error.None)

	for round in 0 ..< 8 {
		keys: [4]UI_Key
		for j in 0 ..< len(keys) {
			keys[j] = UI_Key {
				hash = hash_u64(u64(round * len(keys) + j)),
			}
			testing.expect_value(t, key_table_insert(&table, keys[j], j + 2), Key_Table_Error.None)
		}
		for k in keys {
			testing.expect_value(t, key_table_remove(&table, k), true)
		}
	}

	slot, found := key_table_find(table, anchor)
	testing.expect_value(t, found, true)
	testing.expect_value(t, slot, 1)

	// After 32 removals, all 7 remaining buckets must still be usable.
	for i in 0 ..< 7 {
		k := UI_Key {
			hash = hash_u64(u64(100 + i)),
		}
		testing.expect_value(t, key_table_insert(&table, k, i + 2), Key_Table_Error.None)
	}
}
