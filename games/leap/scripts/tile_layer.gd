class_name TileLayer
extends Node2D
## Draws a level's solid ground in one node.
##
## Collision is merged into a handful of rectangles by [LevelBuilder]; the
## picture is this, drawn cell by cell from two textures. Which picture a cell
## gets depends on its neighbours (see [method LevelBuilder.tile_variant]): a
## cell with open air above wears the grass cap, a cell buried on every side is
## darker, and exposed sides and undersides get a shadow, so a wall of
## identical cells reads as ground with a top, a body and an edge.

const FILL := preload("res://assets/textures/tile_fill.png")
const CAP := preload("res://assets/textures/tile_cap.png")
const DEEP_SHADE := 0.8
const EDGE_SHADOW := Color(0.0, 0.0, 0.0, 0.22)
const RAIL_COLOR := Color(1.0, 1.0, 1.0, 0.28)
## Pixels between the dots of a rail.
const RAIL_SPACING := 16.0

## Edge length of a cell in pixels.
var tile_size := 32
## Colour multiplied onto the ground's body.
var ground_color := Color.WHITE
## Colour multiplied onto the cap.
var cap_color := Color.WHITE

var _variants: Dictionary[Vector2i, StringName] = {}
var _open_sides: Dictionary[Vector2i, int] = {}
var _rails: Array[PackedVector2Array] = []


## Records every solid cell of [param grid] and how it should be drawn.
func setup(grid: TextGrid, cell_size: int, ground: Color, cap: Color) -> void:
	tile_size = cell_size
	ground_color = ground
	cap_color = cap
	_variants.clear()
	_open_sides.clear()
	_rails.clear()
	for spec in LevelBuilder.platforms(grid):
		var from := LevelBuilder.cell_to_world(spec["cell"], cell_size)
		# The rail runs under the middle of the platform, not its first cell.
		from.x += (int(spec["width"]) - 1) * cell_size * 0.5
		_rails.append(PackedVector2Array([from, from + Vector2(spec["travel"] * cell_size)]))
	for cell in grid.find_all(LevelBuilder.SOLID):
		_variants[cell] = LevelBuilder.tile_variant(grid, cell)
		var sides := 0
		if grid.at(cell + Vector2i.LEFT) != LevelBuilder.SOLID:
			sides |= 1
		if grid.at(cell + Vector2i.RIGHT) != LevelBuilder.SOLID:
			sides |= 2
		if grid.at(cell + Vector2i.DOWN) != LevelBuilder.SOLID:
			sides |= 4
		_open_sides[cell] = sides
	queue_redraw()


## How many cells this layer draws.
func cell_count() -> int:
	return _variants.size()


## The two ends of every moving platform's rail, in world space: the dotted
## line that shows where a platform is going before the hero steps on it.
func rails() -> Array[PackedVector2Array]:
	return _rails


## The variant drawn at [param cell], or an empty name where there is no ground.
func variant_at(cell: Vector2i) -> StringName:
	return _variants.get(cell, &"")


func _draw() -> void:
	for rail in _rails:
		var length := rail[0].distance_to(rail[1])
		for i in int(length / RAIL_SPACING) + 1:
			var at := rail[0].move_toward(rail[1], i * RAIL_SPACING)
			draw_rect(Rect2(at - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), RAIL_COLOR)
	var size := Vector2(tile_size, tile_size)
	var edge := tile_size / 8.0
	for cell: Vector2i in _variants:
		var at := Vector2(cell * tile_size)
		var variant := _variants[cell]
		var body := ground_color
		if variant == LevelBuilder.TILE_DEEP:
			body = ground_color.darkened(1.0 - DEEP_SHADE)
		draw_texture_rect(FILL, Rect2(at, size), false, body)
		var sides := _open_sides[cell]
		if sides & 1:
			draw_rect(Rect2(at, Vector2(edge, tile_size)), EDGE_SHADOW)
		if sides & 2:
			draw_rect(
				Rect2(at + Vector2(tile_size - edge, 0.0), Vector2(edge, tile_size)), EDGE_SHADOW
			)
		if sides & 4:
			var under := Rect2(
				at + Vector2(0.0, tile_size - edge * 1.5), Vector2(tile_size, edge * 1.5)
			)
			draw_rect(under, EDGE_SHADOW)
		if variant == LevelBuilder.TILE_CAP:
			draw_texture_rect(CAP, Rect2(at, size), false, cap_color)
