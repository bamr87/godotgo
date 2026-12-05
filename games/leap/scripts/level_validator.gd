class_name LevelValidator
extends RefCounted
## Proves, without running the game, that a level can be finished.
##
## It plays the level as a search. The hero's own tunables (run speed, jump
## speed, gravity, the wall jump, the dash, a spring's launch) are read from
## [method Hero.tuning], and every standing place the hero can reach is found
## by simulating jumps from every standing place already reached. A level
## passes when that search touches the goal, every key it needs, every
## checkpoint and all three big gems. Retune the jump too low, or edit a gap a
## tile too wide, and the same search stops short and says which thing it could
## no longer get to.
##
## The model is deliberately the careful player, never the lucky one:
## [br]- Time moves in slices, each long enough to cross one cell at
## [constant SPEED_MARGIN] of the hero's real speed. In a slice the hero keeps
## to its column or moves one cell over. The vertical motion inside the slice
## is integrated frame by frame with the real gravity, so heights are exact
## and distances are a little short.
## [br]- Moving sideways while rising or falling needs both columns clear for
## the whole slice. A real hero can clip a corner; this one never tries.
## [br]- A jump is either held or let go at once, the dash is used either
## straight away or at the top of the arc and costs a slice of falling before
## the next, and a wall jump always carries the hero away from the wall it
## kicked. Enemies are never used as stepping stones.
## [br]- Moving platforms count as planks wherever they travel. Crumbling
## blocks count as ground. A door is a wall until a key has been reached. The
## ends of the map are walls that stop the hero and cannot be kicked off.
##
## Anything it says is reachable therefore is; a route it cannot find may still
## exist for a better player, which is the right way round for a guarantee.

const FLAG_SOLID := 1
const FLAG_ONE_WAY := 2
const FLAG_SPIKE_UP := 4
const FLAG_SPRING := 8
const FLAG_CRYSTAL := 16
const FLAG_SPIKE_DOWN := 32
const FLAG_SPIKES := FLAG_SPIKE_UP | FLAG_SPIKE_DOWN
const FRAME := 1.0 / 60.0
## Fraction of the hero's run speed the model moves at, which pays for the time
## a real hero spends getting up to speed.
const SPEED_MARGIN := 0.85
## Fraction of a spring's launch speed the model is given.
const SPRING_MARGIN := 0.95
## How much of a spike cell, measured from its base, hurts. The teeth do not
## fill the cell, and a hero skimming over them is not hit; this is the real
## hit box plus a little.
const SPIKE_REACH := 18.0
## Symbols whose every cell must be reached for a level to pass.
const REQUIRED := "FGkc"
## Symbols that are counted and reported but not required.
const OPTIONAL := "ohd"
const STRIDE := 7
## What [method _slice] reports: the move cannot be made, the hero is still in
## the air, or it has landed.
const SLICE_BLOCKED := 0
const SLICE_AIRBORNE := 1
const SLICE_LANDED := 2

var _grid: TextGrid
var _width := 0
var _height := 0
var _tile := 32.0
var _box := 28.0
var _gravity := 980.0
var _fall_gravity := 1568.0
var _max_fall := 760.0
var _jump_speed := 470.0
var _jump_cut := 0.45
var _wall_jump_speed := 440.0
var _spring_speed := 646.0
var _slice_frames := 10
var _dash_cells := 3
var _flags := PackedByteArray()
var _touched := PackedByteArray()
var _ground_seen := PackedByteArray()
var _air_seen: Dictionary[int, bool] = {}
var _ground_queue := PackedInt32Array()
var _air_queue := PackedFloat64Array()
var _rides: Dictionary[int, PackedInt32Array] = {}
# Scratch results of the last simulated slice.
var _out_col := 0
var _out_y := 0.0
var _out_vy := 0.0
var _out_bounced := false
var _out_refilled := false


func _init(grid: TextGrid, tuning: Dictionary) -> void:
	_grid = grid
	_width = grid.width
	_height = grid.height
	_tile = float(tuning.get("tile", 32.0))
	_box = float(tuning.get("height", 28.0))
	_gravity = float(tuning.get("gravity", 980.0))
	_fall_gravity = _gravity * float(tuning.get("fall_gravity_scale", 1.6))
	_max_fall = float(tuning.get("max_fall_speed", 760.0))
	_jump_speed = float(tuning.get("jump_speed", 470.0))
	_jump_cut = float(tuning.get("jump_cut", 0.45))
	_wall_jump_speed = float(tuning.get("wall_jump_speed", 440.0))
	_spring_speed = float(tuning.get("spring_speed", 680.0)) * SPRING_MARGIN
	_slice_frames = slice_frames(tuning)
	var dash_reach := float(tuning.get("dash_speed", 620.0)) * float(tuning.get("dash_time", 0.16))
	_dash_cells = int(floor(dash_reach / _tile))


## The tunables of the game as it is right now: a real [Hero]'s exports, a real
## [Spring]'s launch speed and the level's tile size.
static func live_tuning() -> Dictionary:
	var hero := Hero.new()
	var tuning := hero.tuning()
	hero.free()
	var spring := Spring.new()
	tuning["spring_speed"] = spring.launch_speed
	spring.free()
	tuning["tile"] = float(LevelBuilder.TILE)
	return tuning


## Physics frames the model takes to cross one cell.
static func slice_frames(tuning: Dictionary) -> int:
	var tile := float(tuning.get("tile", 32.0))
	var speed := float(tuning.get("speed", 230.0)) * SPEED_MARGIN
	return maxi(int(ceil(tile / maxf(speed * FRAME, 0.001))), 1)


## How high a held jump lifts the hero's feet, in pixels, from the same
## frame-by-frame integration the search uses.
static func jump_rise(tuning: Dictionary) -> float:
	var gravity := float(tuning.get("gravity", 980.0))
	var vy := -float(tuning.get("jump_speed", 470.0))
	var height := 0.0
	var best := 0.0
	while vy < 0.0:
		vy += gravity * FRAME
		height -= vy * FRAME
		best = maxf(best, height)
	return best


## How many whole cells the model crosses during a held jump that lands at the
## height it left from.
static func jump_reach_cells(tuning: Dictionary) -> int:
	var gravity := float(tuning.get("gravity", 980.0))
	var fall_gravity := gravity * float(tuning.get("fall_gravity_scale", 1.6))
	var max_fall := float(tuning.get("max_fall_speed", 760.0))
	var vy := -float(tuning.get("jump_speed", 470.0))
	var height := 0.0
	var frames := 0
	while frames < 600:
		vy = minf(vy + (fall_gravity if vy > 0.0 else gravity) * FRAME, max_fall)
		height -= vy * FRAME
		frames += 1
		if height <= 0.0:
			break
	@warning_ignore("integer_division")
	return frames / slice_frames(tuning)


## Checks [param data] against [param tuning] (see [method live_tuning]).
##
## Returns [code]ok[/code]; [code]errors[/code], one line per thing wrong;
## [code]warnings[/code]; [code]reached[/code] and [code]totals[/code], both
## keyed by map symbol; and [code]standing[/code], how many cells the hero can
## stand in.
static func validate(data: LevelData, tuning: Dictionary) -> Dictionary:
	var errors := structure_errors(data)
	var report := {
		"ok": false,
		"errors": errors,
		"warnings": PackedStringArray(),
		"reached": {},
		"totals": {},
		"standing": 0,
	}
	if not errors.is_empty():
		return report
	var search := LevelValidator.new(data.grid, tuning)
	search._explore()
	var warnings := PackedStringArray()
	for symbol in REQUIRED + OPTIONAL:
		var cells := data.grid.find_all(symbol)
		var reached := 0
		for cell in cells:
			if search._was_touched(cell):
				reached += 1
			elif REQUIRED.contains(symbol):
				errors.append("%s at %s cannot be reached" % [_describe(symbol), cell])
		report["totals"][symbol] = cells.size()
		report["reached"][symbol] = reached
		if not REQUIRED.contains(symbol) and reached < cells.size():
			warnings.append(
				"%d of %d %s out of reach" % [cells.size() - reached, cells.size(), symbol]
			)
	report["standing"] = search._ground_seen.count(1)
	report["warnings"] = warnings
	report["ok"] = errors.is_empty()
	return report


## What is wrong with a level before any route is looked for: an empty or
## undersized map, a symbol that is not one, no spawn or two, no goal or two,
## the wrong number of big gems, fewer keys than doors, a spawn with nothing
## under it, a spring or a grub with no floor, a grub the hero cannot get over,
## a moving platform with no rail, or a theme that does not exist.
static func structure_errors(data: LevelData) -> PackedStringArray:
	var errors := PackedStringArray()
	var grid := data.grid
	if grid.width == 0 or grid.height == 0:
		errors.append("the map is empty")
		return errors
	if grid.width < 30 or grid.height < 17:
		errors.append(
			"the map is %dx%d; the screen needs at least 30x17" % [grid.width, grid.height]
		)
	for symbol in LevelBuilder.unknown_symbols(grid):
		errors.append("unknown symbol '%s'" % symbol)
	if not LevelThemes.has(data.theme):
		errors.append("unknown theme '%s'" % data.theme)
	if data.gold <= 0.0 or data.silver < data.gold:
		errors.append("medal times must be positive, with silver no faster than gold")
	_expect_count(errors, grid, LevelBuilder.SPAWN, 1, "spawn")
	_expect_count(errors, grid, LevelBuilder.GOAL, 1, "goal flag")
	_expect_count(errors, grid, LevelBuilder.GEM, 3, "big gems")
	var doors := LevelBuilder.doors(grid).size()
	if grid.count(LevelBuilder.KEY) < doors:
		errors.append("%d door(s) but only %d key(s)" % [doors, grid.count(LevelBuilder.KEY)])
	for cell in grid.find_any(LevelBuilder.SPRING + LevelBuilder.WALKER + LevelBuilder.CHECKPOINT):
		if not LevelBuilder.SUPPORT.contains(grid.at(cell + Vector2i.DOWN)):
			errors.append("%s at %s has nothing to stand on" % [_describe(grid.at(cell)), cell])
	for cell in grid.find_all(LevelBuilder.WALKER):
		if _patrol_is_roofed(grid, cell):
			errors.append("grub at %s patrols under a ceiling it cannot be jumped over" % cell)
	for spec in LevelBuilder.platforms(grid):
		if spec["travel"] == Vector2i.ZERO:
			errors.append("moving platform at %s has no rail" % spec["cell"])
	return errors


## True when anything solid sits within two cells above a grub's patrol, which
## would leave the hero no room to jump over it or land on it.
static func _patrol_is_roofed(grid: TextGrid, cell: Vector2i) -> bool:
	var span := LevelBuilder.patrol_span(grid, cell)
	for x in range(span.x, span.y + 1):
		for lift in [1, 2]:
			if LevelBuilder.BLOCKING.contains(grid.at(Vector2i(x, cell.y - lift))):
				return true
	return false


static func _expect_count(
	errors: PackedStringArray, grid: TextGrid, symbol: String, wanted: int, what: String
) -> void:
	var found := grid.count(symbol)
	if found != wanted:
		errors.append("expected %d %s, found %d" % [wanted, what, found])


static func _describe(symbol: String) -> String:
	match symbol:
		LevelBuilder.GOAL:
			return "goal flag"
		LevelBuilder.GEM:
			return "big gem"
		LevelBuilder.KEY:
			return "key"
		LevelBuilder.CHECKPOINT:
			return "checkpoint"
		LevelBuilder.SPRING:
			return "spring"
		LevelBuilder.WALKER:
			return "grub"
	return "'%s'" % symbol


func _was_touched(cell: Vector2i) -> bool:
	return _touched[cell.y * _width + cell.x] == 1


## Runs the search, opening a door each time a spare key has been reached and
## searching again, until nothing more opens.
func _explore() -> void:
	var open_doors: Array[Rect2i] = []
	var doors := LevelBuilder.doors(_grid)
	while true:
		_build_flags(open_doors)
		_search()
		var keys := 0
		for cell in _grid.find_all(LevelBuilder.KEY):
			if _was_touched(cell):
				keys += 1
		var opened := false
		for door in doors:
			if open_doors.size() >= keys:
				break
			if not open_doors.has(door) and _door_in_reach(door):
				open_doors.append(door)
				opened = true
		if not opened:
			return


func _door_in_reach(door: Rect2i) -> bool:
	for y in range(door.position.y, door.end.y):
		for side in [-1, 1]:
			var x: int = door.position.x + side
			if x >= 0 and x < _width and _touched[y * _width + x] == 1:
				return true
	return false


func _build_flags(open_doors: Array[Rect2i]) -> void:
	_flags.resize(_width * _height)
	_flags.fill(0)
	for y in _height:
		for x in _width:
			var flag := 0
			match _grid.cell(x, y):
				LevelBuilder.SOLID, LevelBuilder.CRUMBLE, LevelBuilder.DOOR:
					flag = FLAG_SOLID
				LevelBuilder.ONE_WAY:
					flag = FLAG_ONE_WAY
				LevelBuilder.SPIKE:
					flag = FLAG_SPIKE_UP
				LevelBuilder.SPIKE_DOWN:
					flag = FLAG_SPIKE_DOWN
				LevelBuilder.SPRING:
					flag = FLAG_SPRING
				LevelBuilder.CRYSTAL:
					flag = FLAG_CRYSTAL
			_flags[y * _width + x] = flag
	for door in open_doors:
		for y in range(door.position.y, door.end.y):
			_flags[y * _width + door.position.x] = 0
	_rides.clear()
	for spec in LevelBuilder.platforms(_grid):
		_add_platform(spec)


## Marks every cell a moving platform passes through as a plank, and records
## which standing places it carries the hero between.
func _add_platform(spec: Dictionary) -> void:
	var cell: Vector2i = spec["cell"]
	var travel: Vector2i = spec["travel"]
	var step := travel.sign()
	var stands := PackedInt32Array()
	for i in absi(travel.x) + absi(travel.y) + 1:
		for w: int in spec["width"]:
			var at := cell + step * i + Vector2i(w, 0)
			if at.x < 0 or at.x >= _width or at.y < 1 or at.y >= _height:
				continue
			_flags[at.y * _width + at.x] |= FLAG_ONE_WAY
			stands.append((at.y - 1) * _width + at.x)
	for stand in stands:
		_rides[stand] = stands


func _search() -> void:
	_touched.resize(_width * _height)
	_touched.fill(0)
	_ground_seen.resize(_width * _height)
	_ground_seen.fill(0)
	_air_seen.clear()
	_ground_queue.clear()
	_air_queue.clear()
	var spawn := _grid.find_first(LevelBuilder.SPAWN)
	if spawn.x < 0:
		return
	# The hero appears in mid-air in its cell and drops onto whatever is below.
	_push_air(spawn.x, (spawn.y + 1) * _tile - 2.0, 0.0, 1, false, true, false)
	var ground_head := 0
	var air_head := 0
	while ground_head < _ground_queue.size() or air_head < _air_queue.size():
		while ground_head < _ground_queue.size():
			_expand_ground(_ground_queue[ground_head])
			ground_head += 1
		if air_head < _air_queue.size():
			_expand_air(air_head)
			air_head += STRIDE


func _flag(col: int, row: int) -> int:
	if col < 0 or col >= _width:
		return FLAG_SOLID
	if row < 0 or row >= _height:
		return 0
	return _flags[row * _width + col]


func _visit_ground(col: int, row: int) -> void:
	if row < 0 or row >= _height:
		return
	var index := row * _width + col
	if _ground_seen[index] == 1:
		return
	_ground_seen[index] = 1
	_touched[index] = 1
	_ground_queue.append(index)


func _expand_ground(index: int) -> void:
	var col := index % _width
	@warning_ignore("integer_division")
	var row := index / _width
	var feet := (row + 1) * _tile
	for step: int in [-1, 1]:
		# A jump either way, whatever is beside the hero: straight up beside a
		# wall is how a ledge above it is reached.
		_push_air(col, feet, -_jump_speed, step, true, true, true)
		var next := col + step
		var here := _flag(next, row)
		if here & (FLAG_SOLID | FLAG_SPIKES) != 0:
			continue
		if here & FLAG_SPRING != 0:
			_touched[row * _width + next] = 1
			for away: int in [-1, 1]:
				_push_air(next, feet, -_spring_speed, away, false, true, true)
		elif _flag(next, row + 1) & (FLAG_SOLID | FLAG_ONE_WAY) != 0:
			_visit_ground(next, row)
		else:
			# A ledge: step off it and fall, with the dash still in hand.
			_push_air(next, feet, 0.0, step, false, true, true)
	if _rides.has(index):
		for stand in _rides[index]:
			@warning_ignore("integer_division")
			var stand_row := stand / _width
			if _flag(stand % _width, stand_row) & (FLAG_SOLID | FLAG_SPIKES) == 0:
				_visit_ground(stand % _width, stand_row)


func _push_air(col: int, y: float, vy: float, dir: int, cut: bool, dash: bool, fresh: bool) -> void:
	var key := col
	key = key * 4096 + clampi(int(round(y * 0.5)) + 512, 0, 4095)
	key = key * 512 + clampi(int(round(vy * 0.125)) + 256, 0, 511)
	key = key * 2 + (1 if dir > 0 else 0)
	key = key * 2 + (1 if cut else 0)
	key = key * 2 + (1 if dash else 0)
	key = key * 2 + (1 if fresh else 0)
	if _air_seen.has(key):
		return
	_air_seen[key] = true
	_air_queue.append(col)
	_air_queue.append(y)
	_air_queue.append(vy)
	_air_queue.append(dir)
	_air_queue.append(1.0 if cut else 0.0)
	_air_queue.append(1.0 if dash else 0.0)
	_air_queue.append(1.0 if fresh else 0.0)


func _expand_air(at: int) -> void:
	var col := int(_air_queue[at])
	var y := _air_queue[at + 1]
	var vy := _air_queue[at + 2]
	var dir := int(_air_queue[at + 3])
	var cut := _air_queue[at + 4] > 0.5
	var dash := _air_queue[at + 5] > 0.5
	var fresh := _air_queue[at + 6] > 0.5

	# Let go of the jump at once: the short hop.
	if cut and fresh and vy < 0.0:
		_push_air(col, y, vy * _jump_cut, dir, false, dash, true)
	# The dash, either straight away or at the top of the arc.
	var apex := vy >= 0.0 and vy < _fall_gravity * FRAME * _slice_frames
	if dash and (fresh or apex):
		_dash(col, y, dir)
	# Kick off a wall the hero is flying into: never the invisible one at the
	# end of the map, and always carried a cell away from the wall by the kick,
	# which is what stops one wall alone being climbed. The search has no limit
	# on how many kicks it chains: every state is visited once, and that is the
	# limit.
	var top_row := int(floor((y - _box) / _tile))
	var bottom_row := int(floor((y - 0.001) / _tile))
	var beside := col + dir
	if beside >= 0 and beside < _width:
		var wall := _flag(beside, top_row) | _flag(beside, bottom_row)
		if wall & FLAG_SOLID != 0 and _slice(col, y, -_wall_jump_speed, -dir) == SLICE_AIRBORNE:
			var kicked_dash := dash or _out_refilled or _out_bounced
			_push_air(_out_col, _out_y, _out_vy, -dir, false, kicked_dash, true)

	for dx: int in [0, dir]:
		var outcome := _slice(col, y, vy, dx)
		if outcome == SLICE_BLOCKED:
			continue
		if outcome == SLICE_LANDED:
			_visit_ground(_out_col, int(round(_out_y / _tile)) - 1)
		elif _out_bounced:
			# A spring: a new arc, with the dash back.
			_push_air(_out_col, _out_y, _out_vy, dir, false, true, true)
		else:
			# The jump can only be let go on its first slice, so that chance has
			# passed; a crystal on the way makes the dash usable at once.
			var has_dash := dash or _out_refilled
			_push_air(_out_col, _out_y, _out_vy, dir, false, has_dash, _out_refilled)


## Simulates a dash from [param col] at height [param y]: straight along the
## row until it has gone its distance or met a wall, then one slice of falling
## while the dash cools down, which is why a chain of crystals has to be spaced
## for the drop between them.
func _dash(col: int, y: float, dir: int) -> void:
	var top_row := int(floor((y - _box) / _tile))
	var bottom_row := int(floor((y - 0.001) / _tile))
	var reached := col
	var refilled := false
	for i in range(1, _dash_cells + 1):
		var next := col + dir * i
		var cells := _flag(next, top_row) | _flag(next, bottom_row)
		if cells & FLAG_SOLID != 0:
			break
		if _spiked(next, top_row, y) or _spiked(next, bottom_row, y):
			return
		reached = next
		refilled = refilled or (cells & FLAG_CRYSTAL) != 0
		_touch(next, top_row)
		_touch(next, bottom_row)
	if reached == col:
		return
	for dx: int in [0, dir]:
		var outcome := _slice(reached, y, 0.0, dx)
		if outcome == SLICE_LANDED:
			_visit_ground(_out_col, int(round(_out_y / _tile)) - 1)
		elif outcome == SLICE_AIRBORNE and _out_bounced:
			_push_air(_out_col, _out_y, _out_vy, dir, false, true, true)
		elif outcome == SLICE_AIRBORNE:
			var again := refilled or _out_refilled
			_push_air(_out_col, _out_y, _out_vy, dir, false, again, again)


## True when a hero with its feet at [param y] is on the teeth of spikes in
## the cell at [param col], [param row].
func _spiked(col: int, row: int, y: float) -> bool:
	var flag := _flag(col, row)
	if flag & FLAG_SPIKES == 0:
		return false
	var top := row * _tile
	if flag & FLAG_SPIKE_UP != 0:
		return y > top + _tile - SPIKE_REACH and y - _box < top + _tile
	return y - _box < top + SPIKE_REACH and y > top


func _touch(col: int, row: int) -> void:
	if col >= 0 and col < _width and row >= 0 and row < _height:
		_touched[row * _width + col] = 1


## Simulates one slice from column [param col], feet at [param y], moving
## vertically at [param vy] and sideways by [param dx] cells.
##
## Returns [constant SLICE_BLOCKED] when the move is impossible or fatal,
## [constant SLICE_AIRBORNE] when the hero is still in the air afterwards and
## [constant SLICE_LANDED] when it has landed. The result is left in the
## [code]_out_[/code] members.
func _slice(col: int, y: float, vy: float, dx: int) -> int:
	var dest := col + dx
	@warning_ignore("integer_division")
	var half := _slice_frames / 2
	_out_bounced = false
	_out_refilled = false
	var floor_limit := (_height + 3) * _tile
	var outcome := SLICE_AIRBORNE
	for frame in _slice_frames:
		var here := dest if frame >= half else col
		var other := col if frame >= half else dest
		vy = minf(vy + (_fall_gravity if vy > 0.0 else _gravity) * FRAME, _max_fall)
		var next_y := y + vy * FRAME
		if vy < 0.0:
			var head_row := int(floor((next_y - _box) / _tile))
			if (_flag(here, head_row) | _flag(other, head_row)) & FLAG_SOLID != 0:
				# Bumped a ceiling: stop rising and start to fall from just under it.
				next_y = (head_row + 1) * _tile + _box
				vy = 0.0
		else:
			outcome = _landing(here, other, y, next_y, dx != 0)
			if outcome != SLICE_AIRBORNE:
				break
		y = next_y
		if y > floor_limit or _hits(here, other, y, dx != 0):
			outcome = SLICE_BLOCKED
			break
		var top_row := int(floor((y - _box) / _tile))
		var bottom_row := int(floor((y - 0.001) / _tile))
		var cells := _flag(here, top_row) | _flag(here, bottom_row)
		_touch(here, top_row)
		_touch(here, bottom_row)
		if cells & FLAG_SPRING != 0:
			vy = -_spring_speed
			_out_bounced = true
		if cells & FLAG_CRYSTAL != 0:
			_out_refilled = true
	if outcome == SLICE_AIRBORNE:
		_out_col = dest
		_out_y = y
		_out_vy = vy
	return outcome


## What a fall from [param y] to [param next_y] meets: something to land on in
## the hero's own column, the corner of a ledge in the column beside it (which
## the careful player does not risk), or nothing.
func _landing(here: int, other: int, y: float, next_y: float, sideways: bool) -> int:
	var row_before := int(floor((y - 0.001) / _tile))
	var row_after := int(floor((next_y - 0.001) / _tile))
	if row_after <= row_before:
		return SLICE_AIRBORNE
	var entered := row_before + 1
	if _flag(here, entered) & (FLAG_SOLID | FLAG_ONE_WAY) != 0:
		_out_col = here
		_out_y = entered * _tile
		_out_vy = 0.0
		return SLICE_LANDED
	if sideways and _flag(other, entered) & FLAG_SOLID != 0:
		return SLICE_BLOCKED
	return SLICE_AIRBORNE


## True when a hero with its feet at [param y] overlaps something solid or the
## teeth of spikes, in its own column or, while moving [param sideways], the
## one beside it.
func _hits(here: int, other: int, y: float, sideways: bool) -> bool:
	var top_row := int(floor((y - _box) / _tile))
	var bottom_row := int(floor((y - 0.001) / _tile))
	if _column_hit(here, top_row, bottom_row, y):
		return true
	return sideways and _column_hit(other, top_row, bottom_row, y)


func _column_hit(column: int, top_row: int, bottom_row: int, y: float) -> bool:
	var cells := _flag(column, top_row) | _flag(column, bottom_row)
	if cells & FLAG_SOLID != 0:
		return true
	if cells & FLAG_SPIKES == 0:
		return false
	return _spiked(column, top_row, y) or _spiked(column, bottom_row, y)
