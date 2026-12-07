package ui

import "base:runtime"
import "core:container/small_array"
import "core:hash/xxhash"

UI_Key :: struct {
	hash: u64,
}

@(require_results)
ui_key_null :: proc() -> UI_Key {
	return UI_Key{hash = 0}
}

@(private = "file")
@(require_results)
ui_key_from_hash :: proc(h: u64) -> UI_Key {
	// Reserve 0 exclusively for ui_key_null().
	return UI_Key{hash = 1 if h == 0 else h}
}

@(require_results)
ui_key_current_loc :: proc(seed: u64 = 0, loc := #caller_location) -> UI_Key {
	return ui_key_from_loc(loc, seed)
}

@(require_results)
ui_key_from_loc :: proc(loc: runtime.Source_Code_Location, seed: u64 = 0) -> UI_Key {
	h := hash_string(loc.file_path, seed)
	line_col := (u64(u32(loc.line)) << 32) | u64(u32(loc.column))
	h = hash_u64(line_col, h)
	return ui_key_from_hash(h)
}

@(require_results)
ui_key_from_string :: proc(id: string, seed: u64 = 0) -> UI_Key {
	return ui_key_from_hash(hash_string(id, seed))
}

@(require_results)
ui_key :: proc(ctx: ^Context, id: string, loc: runtime.Source_Code_Location) -> UI_Key {
	key_seed := current_id_seed(ctx)

	if len(id) > 0 {
		return ui_key_from_string(id, key_seed)
	}

	return ui_key_from_loc(loc, key_seed)
}

@(require_results)
hash_string :: proc(str: string, seed: u64 = 0) -> u64 {
	return xxhash.XXH3_64_with_seed(transmute([]u8)str, seed)
}

@(require_results)
hash_u64 :: proc(val: u64, seed: u64 = 0) -> u64 {
	// SplitMix64 finalizer: mixes val and seed with full 64-bit avalanche.
	x := val + seed + 0x9e3779b97f4a7c15
	x = (x ~ (x >> 30)) * 0xbf58476d1ce4e5b9
	x = (x ~ (x >> 27)) * 0x94d049bb133111eb
	return x ~ (x >> 31)
}

@(require_results)
current_id_seed :: proc(ctx: ^Context) -> u64 {
	ids := small_array.slice(&ctx.id_stack)
	if len(ids) == 0 {
		return 0
	}
	return ids[len(ids) - 1]
}

push_id_int :: proc(ctx: ^Context, i: int) {
	h := hash_u64(u64(i), current_id_seed(ctx))
	push_ok := small_array.push_back(&ctx.id_stack, h)
	assert(push_ok, "id nesting is deeper than ID_STACK_SIZE allows")
}

push_id_string :: proc(ctx: ^Context, id: string) {
	h := hash_string(id, current_id_seed(ctx))
	push_ok := small_array.push_back(&ctx.id_stack, h)
	assert(push_ok, "id nesting is deeper than ID_STACK_SIZE allows")
}

push_id :: proc {
	push_id_int,
	push_id_string,
}

pop_id :: proc(ctx: ^Context) {
	_, pop_ok := small_array.pop_back_safe(&ctx.id_stack)
	assert(pop_ok, "pop_id without a matching push_id")
}
