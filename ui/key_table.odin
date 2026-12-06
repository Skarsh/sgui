package ui

Key_Table_Error :: enum {
	None = 0,
	Duplicate_Key,
	Table_Full,
}

Key_Table_Entry :: struct {
	key:  UI_Key,
	slot: int,
}

Key_Table :: struct($N: int) where N > 0,
	(N & (N - 1)) == 0 {
	entries: [N]Key_Table_Entry,
}

@(private = "file")
@(require_results)
bucket_index :: proc(key: UI_Key, $N: int) -> int {
	mixed := key.hash ~ (key.hash >> 32)
	return int(mixed & u64(N - 1))
}

@(private = "file")
@(require_results)
probe_bucket :: proc(table: Key_Table($N), key: UI_Key) -> (bucket: int, ok: bool) {
	bucket = bucket_index(key, N)
	steps := 0

	for steps < N && table.entries[bucket].slot != 0 && table.entries[bucket].key != key {
		bucket = (bucket + 1) & (N - 1)
		steps += 1
	}

	return bucket, steps < N
}

@(require_results)
key_table_insert :: proc(table: ^Key_Table($N), key: UI_Key, slot: int) -> (err: Key_Table_Error) {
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
key_table_find :: proc(table: Key_Table($N), key: UI_Key) -> (slot: int, found: bool) {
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
key_table_remove :: proc(table: ^Key_Table($N), key: UI_Key) -> (removed: bool) {
	if key != ui_key_null() {
		hole, ok := probe_bucket(table^, key)
		if ok && table.entries[hole].slot != 0 {
			removed = true
			table.entries[hole] = {}

			curr := (hole + 1) & (N - 1)
			steps := 0

			for steps < 2 * N && table.entries[curr].slot != 0 {
				entry := table.entries[curr]
				home := bucket_index(entry.key, N)
				dist_to_hole := (hole - home) & (N - 1)
				dist_to_curr := (curr - home) & (N - 1)

				if dist_to_hole < dist_to_curr {
					table.entries[hole] = entry
					table.entries[curr] = {}
					hole = curr
				}

				curr = (curr + 1) & (N - 1)
				steps += 1
			}
		}
	}

	return
}
