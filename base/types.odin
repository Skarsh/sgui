package base

Color :: struct {
	r, g, b, a: u8,
}

Gradient :: struct {
	color_start: Color,
	color_end:   Color,
	direction:   Vec2, // Normalized direction vector, e.g. {1,0}=horizontal, {0,1}=vertical
}

Fill :: union {
	Color,
	Gradient,
}

// Convenience constructors for Fill
// Create a solid color fill from RGBA values
fill_color :: proc(r, g, b: u8, a: u8 = 255) -> Fill {
	return Color{r, g, b, a}
}

// Create a gradient fill
// direction is a normalized Vec2: {1,0}=left-to-right, {0,1}=top-to-bottom
fill_gradient :: proc(start, end: Color, direction: Vec2 = {0, 1}) -> Fill {
	return Gradient{start, end, direction}
}

// Fully transparent color. Used as a Fill it counts as set, unlike nil,
// so it overrides an inherited fill instead of falling through to it.
TRANSPARENT :: Color{0, 0, 0, 0}

@(require_results)
fill_is_visible :: proc(fill: Fill) -> (visible: bool) {
	switch v in fill {
	case Color:
		visible = v.a > 0
	case Gradient:
		visible = v.color_start.a > 0 || v.color_end.a > 0
	}
	return
}

Rect :: struct {
	x, y, w, h: i32,
}

Rect_F32 :: struct {
	x, y, w, h: f32,
}

Axis2 :: enum {
	X,
	Y,
}

Alignment_X :: enum {
	Left,
	Center,
	Right,
}

Alignment_Y :: enum {
	Top,
	Center,
	Bottom,
}

Vec2 :: [2]f32
Vector2i32 :: [2]i32
Vec3 :: [3]f32
Vec4 :: [4]f32

Range :: struct {
	start: int,
	end:   int,
}

@(require_results)
slice_from_range :: proc(slice: $T, range: Range) -> T {
	assert(range.start >= 0)
	assert(range.end <= len(slice))
	assert(range.start <= range.end)

	return slice[range.start:range.end]
}

Font_Config :: struct {
	path:      string,
	size:      f32,
	user_data: rawptr,
}

NANOSECONDS_PER_SECOND: u64 : 1_000_000_000
