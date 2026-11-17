class_name LevelBuilder
extends RefCounted
## Turns an ASCII [TextGrid] into the nodes that make up a Leap level.
##
## Keeping level geometry in a text file means levels are diffable, editable in
## any editor, and assertable in tests without opening a scene. Solid cells are
## merged first into horizontal runs and then into rectangles, so a wide floor
## or a tall wall costs one collision shape instead of one per tile, and the
## hero never catches on a seam between two tiles of the same wall.
##
## Map symbols:
## [codeblock]
## #  solid ground          =  one-way plank (jump up through it)
## C  crumbling block       D  locked door (a column of D is one door)
## H  moving platform, with a run of ~ beside it for how far it slides
## V  moving platform, with a run of | under (or over) it for how far
## S  spring                ^  floor spikes        v  ceiling spikes
## o  coin                  G  big gem             k  key
## h  heart                 d  dash crystal        c  checkpoint
## w  grub (walks a ledge)  f  wisp (flies a loop)
## @  hero spawn            F  goal flag           .  empty
## [/codeblock]
##
## The pure functions here (runs, rectangles, platform specs, patrol spans,
## tile variants) are shared with [LevelValidator], so the level the validator
## proves finishable is the level that gets built.

const SOLID := "#"
const ONE_WAY := "="
const CRUMBLE := "C"
const DOOR := "D"
const PLATFORM_H := "H"
const PLATFORM_V := "V"
const RAIL_H := "~"
const RAIL_V := "|"
const SPRING := "S"
const SPIKE := "^"
const SPIKE_DOWN := "v"
const COIN := "o"
const GEM := "G"
const KEY := "k"
const HEART := "h"
const CRYSTAL := "d"
const CHECKPOINT := "c"
const GOAL := "F"
const WALKER := "w"
const FLYER := "f"
const SPAWN := "@"
const EMPTY := "."
## Edge length of a map cell in pixels.
const TILE := 32
## Every character a map may contain. A space is treated as empty.
const SYMBOLS := "#=CDHV~|S^voGkhdcFwf@. "
## Cells that stop the hero from every side.
const BLOCKING := "#CD"
## Cells whose top can be stood on.
const SUPPORT := "#=CD"
## A ground cell with open air above it: drawn with the grass cap.
const TILE_CAP := &"cap"
## A ground cell with ground above it.
const TILE_FILL := &"fill"
## A ground cell with ground on all four sides: drawn darker.
const TILE_DEEP := &"deep"
## Speed of a moving platform in pixels per second, which with the length of
## its rails gives the time for one leg.
const PLATFORM_SPEED := 70.0
## How many cells either way a grub will patrol at most.
const PATROL_REACH := 5
const PLANK_TEXTURE := preload("res://assets/textures/plank.png")
const PLANK_THICKNESS := 10.0


## Centre of a cell in world space.
static func cell_to_world(cell: Vector2i, tile_size: int) -> Vector2:
	return Vector2(cell.x * tile_size, cell.y * tile_size) + Vector2.ONE * (tile_size / 2.0)


## Merges runs of matching cells in each row into cell-space rectangles.
## A 10-wide floor becomes one Rect2i(x, y, 10, 1) instead of ten cells.
static func solid_runs(grid: TextGrid, symbols: String = SOLID) -> Array[Rect2i]:
	var runs: Array[Rect2i] = []
	for y in grid.height:
		var start := -1
		for x in grid.width + 1:
			var solid := x < grid.width and symbols.contains(grid.cell(x, y))
			if solid and start < 0:
				start = x
			elif not solid and start >= 0:
				runs.append(Rect2i(start, y, x - start, 1))
				start = -1
	return runs


## Stacks runs that sit exactly on top of one another into taller rectangles,
## so a wall three cells wide and ten tall is one shape, not ten. Runs must be
## in row order, as [method solid_runs] returns them.
static func merge_runs(runs: Array[Rect2i]) -> Array[Rect2i]:
	var merged: Array[Rect2i] = []
	# Column span -> index in `merged` of the rectangle still growing there.
	var open: Dictionary[Vector2i, int] = {}
	for run in runs:
		var span := Vector2i(run.position.x, run.size.x)
		if open.has(span) and merged[open[span]].end.y == run.position.y:
			var grown := merged[open[span]]
			grown.size.y += 1
			merged[open[span]] = grown
		else:
			open[span] = merged.size()
			merged.append(run)
	return merged


## The collision rectangles for every cell matching [param symbols].
static func solid_rects(grid: TextGrid, symbols: String = SOLID) -> Array[Rect2i]:
	return merge_runs(solid_runs(grid, symbols))


## Which picture a ground cell gets, from its neighbours: [constant TILE_CAP]
## with open air above, [constant TILE_DEEP] when buried on all four sides,
## [constant TILE_FILL] otherwise. Cells off the map count as open air.
static func tile_variant(grid: TextGrid, cell: Vector2i) -> StringName:
	if grid.at(cell + Vector2i.UP) != SOLID:
		return TILE_CAP
	for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]:
		if grid.at(cell + side) != SOLID:
			return TILE_FILL
	return TILE_DEEP


## Every moving platform in the map, as dictionaries with [code]cell[/code]
## (its leftmost cell), [code]width[/code] in cells and [code]travel[/code] in
## cells. A run of H slides along the ~ rail on its right, or on its left when
## there is none on the right; a run of V slides along the | rail below its
## first cell, or above it. A platform with no rail has zero travel.
static func platforms(grid: TextGrid) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for run in solid_runs(grid, PLATFORM_H):
		var right := _rail_length(grid, Vector2i(run.end.x, run.position.y), Vector2i.RIGHT, RAIL_H)
		var left := _rail_length(grid, run.position + Vector2i.LEFT, Vector2i.LEFT, RAIL_H)
		var travel := Vector2i(right, 0) if right > 0 else Vector2i(-left, 0)
		found.append({"cell": run.position, "width": run.size.x, "travel": travel})
	for run in solid_runs(grid, PLATFORM_V):
		var down := _rail_length(grid, run.position + Vector2i.DOWN, Vector2i.DOWN, RAIL_V)
		var up := _rail_length(grid, run.position + Vector2i.UP, Vector2i.UP, RAIL_V)
		var travel := Vector2i(0, down) if down > 0 else Vector2i(0, -up)
		found.append({"cell": run.position, "width": run.size.x, "travel": travel})
	return found


## Every door in the map as a one-cell-wide rectangle: a column of door cells
## is a single door.
static func doors(grid: TextGrid) -> Array[Rect2i]:
	var found: Array[Rect2i] = []
	for x in grid.width:
		var start := -1
		for y in grid.height + 1:
			var door := y < grid.height and grid.cell(x, y) == DOOR
			if door and start < 0:
				start = y
			elif not door and start >= 0:
				found.append(Rect2i(x, start, 1, y - start))
				start = -1
	return found


## The leftmost and rightmost columns a grub placed at [param cell] may walk
## to: it stops at a wall, at a ledge, at spikes or a spring, and never goes
## more than [constant PATROL_REACH] cells from where it was placed.
static func patrol_span(grid: TextGrid, cell: Vector2i) -> Vector2i:
	var span := Vector2i(cell.x, cell.x)
	for step in [-1, 1]:
		var x := cell.x
		for i in PATROL_REACH:
			var next := Vector2i(x + step, cell.y)
			if not _walkable(grid, next):
				break
			x = next.x
		if step < 0:
			span.x = x
		else:
			span.y = x
	return span


## Characters in [param grid] that are not map symbols, each listed once.
static func unknown_symbols(grid: TextGrid) -> PackedStringArray:
	var unknown: PackedStringArray = []
	for y in grid.height:
		for x in grid.width:
			var symbol := grid.cell(x, y)
			if not SYMBOLS.contains(symbol) and not unknown.has(symbol):
				unknown.append(symbol)
	return unknown


## Builds every node described by [param grid] under [param parent].
##
## [param palette] is a [LevelThemes] palette, used to tint the ground. Returns
## what was created: [code]spawn[/code] (a world position), [code]tiles[/code]
## (the [TileLayer]), [code]goal[/code], and arrays under [code]solids[/code],
## [code]one_ways[/code], [code]pickups[/code], [code]hazards[/code],
## [code]springs[/code], [code]crystals[/code], [code]checkpoints[/code],
## [code]enemies[/code], [code]crumbles[/code], [code]doors[/code] and
## [code]platforms[/code].
static func build(
	parent: Node2D, grid: TextGrid, tile_size: int, palette: Dictionary
) -> Dictionary:
	var result := {
		"spawn": Vector2.ZERO,
		"tiles": null,
		"goal": null,
		"solids": [] as Array[StaticBody2D],
		"one_ways": [] as Array[StaticBody2D],
		"pickups": [] as Array[Pickup],
		"hazards": [] as Array[Hazard],
		"springs": [] as Array[Spring],
		"crystals": [] as Array[DashCrystal],
		"checkpoints": [] as Array[Checkpoint],
		"enemies": [] as Array[Enemy],
		"crumbles": [] as Array[CrumbleBlock],
		"doors": [] as Array[Door],
		"platforms": [] as Array[MovingPlatform],
	}
	var tiles := TileLayer.new()
	tiles.name = "Tiles"
	var ground: Color = palette.get("ground", Color.WHITE)
	var cap: Color = palette.get("cap", Color.WHITE)
	tiles.setup(grid, tile_size, ground, cap)
	parent.add_child(tiles)
	result["tiles"] = tiles

	for rect in solid_rects(grid):
		var body := _make_solid(rect, tile_size)
		parent.add_child(body)
		result["solids"].append(body)
	for run in solid_runs(grid, ONE_WAY):
		var plank := _make_one_way(run, tile_size)
		parent.add_child(plank)
		result["one_ways"].append(plank)
	for spec in platforms(grid):
		var platform := _make_platform(spec, tile_size)
		parent.add_child(platform)
		result["platforms"].append(platform)
	for rect in doors(grid):
		var door := Door.new(rect.size.y)
		door.position = cell_to_world(rect.position, tile_size)
		parent.add_child(door)
		result["doors"].append(door)

	var spawn_cell := grid.find_first(SPAWN)
	if spawn_cell.x >= 0:
		result["spawn"] = cell_to_world(spawn_cell, tile_size)
	_place_cells(parent, grid, tile_size, result)
	return result


static func _place_cells(
	parent: Node2D, grid: TextGrid, tile_size: int, result: Dictionary
) -> void:
	var gems := 0
	var checkpoints := 0
	for y in grid.height:
		for x in grid.width:
			var cell := Vector2i(x, y)
			var node: Node2D = null
			var bucket := ""
			match grid.cell(x, y):
				COIN:
					node = Pickup.new(Pickup.Kind.COIN)
					bucket = "pickups"
				GEM:
					node = Pickup.new(Pickup.Kind.GEM, gems)
					gems += 1
					bucket = "pickups"
				KEY:
					node = Pickup.new(Pickup.Kind.KEY)
					bucket = "pickups"
				HEART:
					node = Pickup.new(Pickup.Kind.HEART)
					bucket = "pickups"
				SPIKE:
					node = Hazard.new(false)
					bucket = "hazards"
				SPIKE_DOWN:
					node = Hazard.new(true)
					bucket = "hazards"
				SPRING:
					node = Spring.new()
					bucket = "springs"
				CRYSTAL:
					node = DashCrystal.new()
					bucket = "crystals"
				CHECKPOINT:
					node = Checkpoint.new(checkpoints)
					checkpoints += 1
					bucket = "checkpoints"
				CRUMBLE:
					node = CrumbleBlock.new()
					bucket = "crumbles"
				GOAL:
					node = GoalFlag.new()
					result["goal"] = node
				WALKER, FLYER:
					node = _make_enemy(grid, cell, tile_size)
					bucket = "enemies"
			if node == null:
				continue
			if not node is Enemy:
				node.position = cell_to_world(cell, tile_size)
			parent.add_child(node)
			if not bucket.is_empty():
				result[bucket].append(node)


static func _make_enemy(grid: TextGrid, cell: Vector2i, tile_size: int) -> Enemy:
	var at := cell_to_world(cell, tile_size)
	if grid.at(cell) == FLYER:
		var wisp := Enemy.new(Enemy.Kind.FLYER)
		wisp.place(at)
		return wisp
	var grub := Enemy.new(Enemy.Kind.WALKER)
	var span := patrol_span(grid, cell)
	# The grub's box is half a cell tall, so it sits low in its cell, on the floor.
	var floor_offset := Vector2(0.0, tile_size * 0.5 - Enemy.HIT_SIZE.y * 0.5)
	var left := cell_to_world(Vector2i(span.x, cell.y), tile_size).x
	var right := cell_to_world(Vector2i(span.y, cell.y), tile_size).x
	grub.place(at + floor_offset, left, right)
	return grub


static func _make_solid(rect: Rect2i, tile_size: int) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = "Solid_%d_%d" % [rect.position.x, rect.position.y]
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector2(rect.position * tile_size)
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(rect.size * tile_size)
	shape.shape = box
	shape.position = box.size / 2.0
	body.add_child(shape)
	return body


static func _make_one_way(run: Rect2i, tile_size: int) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = "Plank_%d_%d" % [run.position.x, run.position.y]
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector2(run.position * tile_size)
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(run.size.x * tile_size, PLANK_THICKNESS)
	shape.shape = box
	shape.position = box.size / 2.0
	shape.one_way_collision = true
	body.add_child(shape)
	for i in run.size.x:
		var sprite := Sprite2D.new()
		sprite.texture = PLANK_TEXTURE
		sprite.centered = false
		sprite.scale = Vector2.ONE * (float(tile_size) / PLANK_TEXTURE.get_width())
		sprite.position = Vector2(i * tile_size, 0.0)
		body.add_child(sprite)
	return body


static func _make_platform(spec: Dictionary, tile_size: int) -> MovingPlatform:
	var cell: Vector2i = spec["cell"]
	var travel: Vector2i = spec["travel"]
	var platform := MovingPlatform.new(spec["width"])
	platform.position = cell_to_world(cell, tile_size)
	platform.travel = Vector2(travel * tile_size)
	platform.duration = maxf(platform.travel.length() / PLATFORM_SPEED, 1.0)
	return platform


static func _rail_length(grid: TextGrid, from: Vector2i, step: Vector2i, rail: String) -> int:
	var length := 0
	var cell := from
	while grid.in_bounds(cell) and grid.at(cell) == rail:
		length += 1
		cell += step
	return length


## A cell a grub can stand in: nothing solid or dangerous in it, and something
## to stand on underneath.
static func _walkable(grid: TextGrid, cell: Vector2i) -> bool:
	if not grid.in_bounds(cell):
		return false
	var here := grid.at(cell)
	if BLOCKING.contains(here) or here == SPIKE or here == SPRING or here == ONE_WAY:
		return false
	return SUPPORT.contains(grid.at(cell + Vector2i.DOWN))
