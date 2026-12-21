package ui

import "core:math"
import "core:mem"

Key_Table_Error :: enum {
	None = 0,
	Duplicate_Key,
	Table_Full,
}

Key_Table_Entry :: struct {
	key:  UI_Key,
	slot: int,
}

Key_Table :: struct {
	entries: []Key_Table_Entry,
}

@(private)
init_key_table :: proc(table: ^Key_Table, entries: []Key_Table_Entry) {
	assert(
		len(entries) > 0 && math.is_power_of_two(len(entries)),
		"Key_Table capacity must be a positive power of two",
	)
	mem.zero_slice(entries)
	table.entries = entries
}

@(private = "file")
@(require_results)
bucket_index :: proc(key: UI_Key, mask: int) -> int {
	return int(key.hash & u64(mask))
}

@(private = "file")
@(require_results)
probe_bucket :: proc(table: Key_Table, key: UI_Key) -> (bucket: int, ok: bool) {
	n := len(table.entries)
	mask := n - 1
	bucket = bucket_index(key, mask)
	steps := 0

	for steps < n && table.entries[bucket].slot != 0 && table.entries[bucket].key != key {
		bucket = (bucket + 1) & mask
		steps += 1
	}

	return bucket, steps < n
}

@(require_results)
key_table_insert :: proc(table: ^Key_Table, key: UI_Key, slot: int) -> (err: Key_Table_Error) {
	assert(key != ui_key_null())
	assert(slot > 0)

	bucket, ok := probe_bucket(table^, key)
	if !ok {
		err = .Table_Full
	} else if table.entries[bucket].slot != 0 {
		err = .Duplicate_Key
	} else {
		table.entries[bucket] = {
			key  = key,
			slot = slot,
		}
	}

	return err
}

@(require_results)
key_table_find :: proc(table: Key_Table, key: UI_Key) -> (slot: int, found: bool) {
	if key != ui_key_null() {
		bucket, ok := probe_bucket(table, key)

		if ok && table.entries[bucket].slot != 0 {
			slot = table.entries[bucket].slot
			found = true
		}
	}

	return
}

@(require_results)
key_table_remove :: proc(table: ^Key_Table, key: UI_Key) -> (removed: bool) {
	if key != ui_key_null() {
		hole, ok := probe_bucket(table^, key)
		if ok && table.entries[hole].slot != 0 {
			n := len(table.entries)
			mask := n - 1
			removed = true
			table.entries[hole] = {}

			curr := (hole + 1) & mask
			steps := 0

			for steps < 2 * n && table.entries[curr].slot != 0 {
				entry := table.entries[curr]
				home := bucket_index(entry.key, mask)
				dist_to_hole := (hole - home) & mask
				dist_to_curr := (curr - home) & mask

				if dist_to_hole < dist_to_curr {
					table.entries[hole] = entry
					table.entries[curr] = {}
					hole = curr
				}

				curr = (curr + 1) & mask
				steps += 1
			}
		}
	}

	return
}
