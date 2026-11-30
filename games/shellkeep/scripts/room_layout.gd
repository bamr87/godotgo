class_name RoomLayout
extends RefCounted
## Where things stand in a room. Every directory is drawn as the same stone
## box, so a door, a pedestal or an arriving hero is placed by index alone and
## the arithmetic can be tested without building anything.
##
## The room is centred on the origin with its floor at y = 0. North is -Z, the
## way a new arrival faces; the door back to the parent is in the south wall.

enum Wall { NORTH, EAST, WEST, SOUTH }

## Floor size in metres, and the height of the ceiling.
const WIDTH := 13.0
const DEPTH := 13.0
const HEIGHT := 4.6
## Doors a room can show: three on each of the north, east and west walls.
const MAX_DOORS := 9
## Pedestals a room can show.
const ITEM_SLOTS := 15
const DOOR_WIDTH := 2.2
const DOOR_HEIGHT := 3.2
## How far inside a door the hero is set down, so they do not arrive on its sill.
const ARRIVAL_DISTANCE := 2.2

## Compass bearings of the pedestals, in degrees clockwise from north: an inner
## ring, then an outer one. Due south is left clear for the way in.
const _INNER_BEARINGS: Array[float] = [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0]
const _OUTER_BEARINGS: Array[float] = [22.5, -22.5, 67.5, -67.5, 112.5, -112.5, 157.5, -157.5]
const _INNER_RADIUS := 2.6
const _OUTER_RADIUS := 4.7
const _CHILD_WALLS: Array[Wall] = [Wall.NORTH, Wall.EAST, Wall.WEST]


## The unit vector pointing from [param wall] into the room.
static func inward(wall: Wall) -> Vector3:
	match wall:
		Wall.NORTH:
			return Vector3.BACK
		Wall.EAST:
			return Vector3.LEFT
		Wall.WEST:
			return Vector3.RIGHT
	return Vector3.FORWARD


## Where door [param index] of [param count] child directories stands. Doors
## are dealt round the north, east and west walls in turn and spread evenly
## along each. Returns [code]{"wall", "position", "inward"}[/code], with the
## position on the wall's inner face at floor level.
static func door_slot(index: int, count: int) -> Dictionary:
	var wall_index := index % _CHILD_WALLS.size()
	var wall := _CHILD_WALLS[wall_index]
	@warning_ignore("integer_division")
	var along := index / _CHILD_WALLS.size()
	@warning_ignore("integer_division")
	var on_wall := (
		(mini(count, MAX_DOORS) - wall_index + _CHILD_WALLS.size() - 1) / _CHILD_WALLS.size()
	)
	var share := float(along + 1) / float(on_wall + 1)
	return _slot(wall, share)


## Where the door back to the parent directory stands: the middle of the south wall.
static func exit_slot() -> Dictionary:
	return _slot(Wall.SOUTH, 0.5)


## Where pedestal [param index] stands. Past [constant ITEM_SLOTS] the slots
## repeat, a step further out, so an overfull room is crowded rather than broken.
static func item_slot(index: int) -> Vector3:
	var slot := index % ITEM_SLOTS
	@warning_ignore("integer_division")
	var lap := index / ITEM_SLOTS
	var inner := slot < _INNER_BEARINGS.size()
	var bearing := (
		_INNER_BEARINGS[slot] if inner else _OUTER_BEARINGS[slot - _INNER_BEARINGS.size()]
	)
	var radius := (_INNER_RADIUS if inner else _OUTER_RADIUS) + 0.9 * lap
	var angle := deg_to_rad(bearing + 11.0 * lap)
	return Vector3(radius * sin(angle), 0.0, -radius * cos(angle))


## Where a monster first appears: along the far wall, away from the way in.
static func monster_slot(index: int) -> Vector3:
	var side := -1.0 if index % 2 == 0 else 1.0
	@warning_ignore("integer_division")
	var step := index / 2
	return Vector3(side * (1.4 + 1.6 * step), 0.0, -DEPTH * 0.5 + 1.4)


## Where the hero stands, and which way they face, on coming through the door
## at [param slot]: a few steps in, back to the door. Returns
## [code]{"position", "facing"}[/code].
static func arrival(slot: Dictionary) -> Dictionary:
	var into: Vector3 = slot["inward"]
	var position: Vector3 = slot["position"]
	return {"position": position + into * ARRIVAL_DISTANCE, "facing": into}


## Where the hero stands after arriving by no door at all (a full path, a fall).
static func centre_arrival() -> Dictionary:
	return {"position": Vector3(0.0, 0.0, 1.2), "facing": Vector3.FORWARD}


## [param point] pulled inside the walls by [param margin] metres.
static func clamp_inside(point: Vector3, margin: float) -> Vector3:
	var half_width := WIDTH * 0.5 - margin
	var half_depth := DEPTH * 0.5 - margin
	return Vector3(
		clampf(point.x, -half_width, half_width), point.y, clampf(point.z, -half_depth, half_depth)
	)


static func _slot(wall: Wall, share: float) -> Dictionary:
	var position := Vector3.ZERO
	match wall:
		Wall.NORTH:
			position = Vector3(lerpf(-WIDTH, WIDTH, share) * 0.5, 0.0, -DEPTH * 0.5)
		Wall.SOUTH:
			position = Vector3(lerpf(-WIDTH, WIDTH, share) * 0.5, 0.0, DEPTH * 0.5)
		Wall.EAST:
			position = Vector3(WIDTH * 0.5, 0.0, lerpf(-DEPTH, DEPTH, share) * 0.5)
		Wall.WEST:
			position = Vector3(-WIDTH * 0.5, 0.0, lerpf(-DEPTH, DEPTH, share) * 0.5)
	return {"wall": wall, "position": position, "inward": inward(wall)}
