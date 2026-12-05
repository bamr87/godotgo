class_name BoardView
extends Node2D
## Draws a [Board] with pooled tiles and plays back what a pop did, link by
## link, with a framework [StateMachine].
##
## The board mutates the instant a pop is accepted: the rules never wait for an
## animation. This node is therefore always catching up with a truth that has
## already moved on. [signal Board.popped] hands it a [PopResult], and the state
## machine turns that into a sequence: the group goes, each blast in the chain
## goes after it, the special the group earned pops in, and the survivors fall.
## [signal Board.rose] is the other thing a board can do, and plays as everything
## sliding up a row.
##
## Unlike Swarm's per-enemy machine this one runs the board rather than an
## entity, and its states are as much a lock as an animation: [method is_idle] is
## false while anything is still moving, and [Level] refuses input until it is
## true again. Without that, a second pop would be accepted against cells the
## player can see but the board has already vacated. [method finish_animation]
## skips straight to the end, which is how a test asserts the settled board
## without waiting out real seconds.
##
## The tile pool deliberately has no [member ObjectPool.max_size]. In Swarm the
## cap is the point (it is the ceiling on bullets in flight) but a board's tile
## count is dictated by the rules, so a cap here would silently leave tiles the
## player is supposed to be able to click undrawn.

## Emitted once everything has landed and input is live again.
signal animation_finished
## Emitted as each link of a chain starts to go on screen, [param index] counted
## from 0. [Level] hangs the sound, the particles and the shake on it, so they
## land with the picture rather than with the rules.
signal link_started(index: int, link: PopResult.Link)
## Emitted when the special a big group left behind appears.
signal special_created(cell: Vector2i, value: int)
## Emitted when tiles that fell have come to rest.
signal landed

## Waiting for input; the board on screen matches the board in memory.
const STATE_IDLE := &"idle"
## The first link is going: the popped group, or a special set off by hand.
const STATE_POPPING := &"popping"
## The rest of the chain is going off, one blast after another.
const STATE_BLASTING := &"blasting"
## Survivors are dropping to the cells they already occupy in the rules.
const STATE_FALLING := &"falling"
## A Surge row is coming in from below and everything is moving up one cell.
const STATE_RISING := &"rising"
## Share of the fall spent dropping; the rest is the bounce.
const FALL_SHARE := 0.74
## How high a landed tile bounces, in pixels.
const BOUNCE_PIXELS := 5.0
## Margin between the tiles and the frame drawn round them.
const FRAME_MARGIN := 10.0

## Pixel pitch of the grid. The tile itself is drawn smaller by
## [member tile_inset], and the difference is the gap between tiles.
@export_range(8, 128, 1) var cell_size := 44
## Pixels trimmed off a tile so neighbours do not touch.
@export_range(0, 32, 1) var tile_inset := 4
## Seconds the first link takes to shrink away.
@export_range(0.0, 1.0, 0.01) var pop_time := 0.14
## Seconds each later link of a chain takes.
@export_range(0.0, 1.0, 0.01) var blast_time := 0.19
## Seconds the survivors take to drop and bounce.
@export_range(0.0, 1.0, 0.01) var fall_time := 0.28
## Seconds a Surge row takes to slide in.
@export_range(0.0, 1.0, 0.01) var rise_time := 0.16

## The board's phase machine. Public so a test can watch
## [signal StateMachine.transitioned] rather than poll for a state.
var state_machine := StateMachine.new()
## How often the view found its tiles disagreeing with the board at the end of
## an animation and had to redraw. It should stay at zero; the tests hold it
## there, so a bookkeeping slip shows up as a number rather than as a ghost tile.
var resyncs := 0
## Draws the line a Surge board must stay under.
var show_limit := false
## Lights that line up: a column has reached it.
var danger := false

var _board: Board
var _tiles: Dictionary[Vector2i, Tile] = {}
var _result: PopResult
var _link_index := 0
var _link_elapsed := 0.0
var _leaving: Array[Tile] = []
var _arriving: Tile
var _moving: Array[Tile] = []
var _move_from := PackedVector2Array()
var _move_to := PackedVector2Array()
var _marked: Array[Tile] = []
var _pulse := 0.0

@onready var pool: ObjectPool = $TilePool
@onready var _tile_layer: Control = $Tiles
@onready var _cursor: Sprite2D = $Cursor


## The machine is built here rather than in [method Node._ready] so that it is
## usable the moment the node exists. [method render] resets it, and a caller
## that renders before the node is in the tree would otherwise be transitioning
## into states that had not been registered yet.
func _init() -> void:
	state_machine.add_state(STATE_IDLE, _idle_update)
	state_machine.add_state(STATE_POPPING, _chain_update)
	state_machine.add_state(STATE_BLASTING, _chain_update)
	state_machine.add_state(STATE_FALLING, _falling_update)
	state_machine.add_state(STATE_RISING, _rising_update)
	state_machine.start(STATE_IDLE)


func _process(delta: float) -> void:
	state_machine.update(delta)
	if show_limit and danger:
		queue_redraw()


func _draw() -> void:
	if _board == null:
		return
	var extent := board_size()
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.045, 0.05, 0.1, 0.94)
	frame.border_color = Color(0.34, 0.4, 0.66, 1.0)
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(10)
	frame.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	frame.shadow_size = 8
	draw_style_box(frame, Rect2(Vector2.ZERO, extent).grow(FRAME_MARGIN))
	var pitch := float(cell_size)
	for y in _board.size.y:
		for x in _board.size.x:
			var well := Rect2(Vector2(x, y) * pitch + Vector2.ONE, Vector2.ONE * (pitch - 2.0))
			draw_rect(well, Color(1.0, 1.0, 1.0, 0.03 if (x + y) % 2 == 0 else 0.05))
	if show_limit:
		var glow := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 110.0) if danger else 0.35
		var tint := Color(1.0, 0.3, 0.32, glow) if danger else Color(1.0, 0.5, 0.4, glow)
		draw_dashed_line(Vector2(0.0, pitch), Vector2(extent.x, pitch), tint, 2.0, 8.0)


## Draws [param board] from scratch and listens to it from then on. Safe to call
## mid-animation: whatever was moving is abandoned, because the board being drawn
## is the board as it is now.
func render(board: Board) -> void:
	if board == null:
		return
	_stop_animating()
	if board != _board:
		_listen_to(board)
	_redraw()
	_tile_layer.size = board_size()
	queue_redraw()


## Centre of [param cell] in this node's own space. Tiles are centred rather than
## corner-aligned so the pop shrinks towards the middle of the cell.
func cell_to_local(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * float(cell_size)


## The cell a point in this node's space falls in. Points outside the board come
## back as out-of-range cells, which every [Board] query already tolerates.
func local_to_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / float(cell_size)).floor())


## The drawn board's pixel size, for whoever is centring it.
func board_size() -> Vector2:
	if _board == null:
		return Vector2.ZERO
	return Vector2(_board.size) * float(cell_size)


## How wide a tile's texture is drawn, once the gap is taken off the cell.
func tile_pixels() -> float:
	return float(maxi(cell_size - tile_inset, 1))


## True when nothing is moving and a pop may be accepted.
func is_idle() -> bool:
	return state_machine.current == STATE_IDLE


## Tiles currently drawn, ones on their way out excluded. Tests use it to prove
## the view is rebuilt rather than piled on top of itself.
func tile_count() -> int:
	return _tiles.size()


## The tile drawn in [param cell], or null when that cell is empty.
func tile_at(cell: Vector2i) -> Tile:
	return _tiles.get(cell)


## True when every cell of the board has exactly the tile it should and nothing
## else is drawn. Only meaningful while idle.
func matches_board() -> bool:
	if _board == null:
		return _tiles.is_empty()
	if _tiles.size() != _board.remaining():
		return false
	for cell: Vector2i in _tiles:
		if _tiles[cell].value != _board.value_at(cell):
			return false
	return true


## Shows what popping would do without doing it: the group lights up and
## everything the chain would take is tinted. [param result] comes from
## [method Board.preview]; null clears the marks. Ignored unless the view is
## idle, so a moving pointer cannot repaint tiles that are mid-animation.
func show_preview(result: PopResult) -> void:
	if not is_idle():
		return
	_clear_marks()
	if result == null or result.links.is_empty():
		return
	for cell: Vector2i in result.blast_cells():
		_mark(cell, Tile.Mark.BLAST)
	var first := result.links[0]
	if first.kind == PopResult.LINK_GROUP:
		for cell: Vector2i in first.cells:
			_mark(cell, Tile.Mark.GROUP)
	else:
		_mark(result.cell, Tile.Mark.GROUP)


## Pulses the tiles in [param cells]: the hint.
func show_hint(cells: Array[Vector2i]) -> void:
	if not is_idle():
		return
	_clear_marks()
	for cell: Vector2i in cells:
		_mark(cell, Tile.Mark.HINT)


## Stops picking anything out.
func clear_marks() -> void:
	_clear_marks()


## How the tile in [param cell] is picked out, for tests.
func mark_at(cell: Vector2i) -> Tile.Mark:
	var tile: Tile = _tiles.get(cell)
	return tile.mark if tile != null else Tile.Mark.NONE


## Puts the cursor brackets round [param cell], or hides them.
func set_cursor(cell: Vector2i, shown: bool) -> void:
	_cursor.visible = shown and _board != null and _board.in_bounds(cell)
	_cursor.position = cell_to_local(cell)
	_cursor.scale = Vector2.ONE * (float(cell_size) / float(_cursor.texture.get_width()))


## Jumps to the end of whatever is playing: the view is redrawn from the board
## as it now is and returns to [constant STATE_IDLE], emitting
## [signal animation_finished] as usual. Links that had not started yet are not
## announced. Tests use it instead of waiting out real seconds.
func finish_animation() -> void:
	if is_idle():
		return
	_redraw()
	_stop_animating()
	animation_finished.emit()


func _listen_to(board: Board) -> void:
	if _board != null:
		_board.popped.disconnect(_on_board_popped)
		_board.rose.disconnect(_on_board_rose)
	_board = board
	_board.popped.connect(_on_board_popped)
	_board.rose.connect(_on_board_rose)


func _spawn_tile(value: int, cell: Vector2i) -> Tile:
	var tile := pool.acquire() as Tile
	if tile == null:
		push_error("BoardView: the tile pool handed back nothing on %s" % get_path())
		return null
	_tile_layer.add_child(tile)
	tile.apply(value, tile_pixels())
	tile.position = cell_to_local(cell)
	return tile


## Releases every tile and draws the board as it stands.
func _redraw() -> void:
	_marked.clear()
	for tile: Tile in _leaving:
		pool.release(tile)
	_leaving.clear()
	for cell: Vector2i in _tiles:
		pool.release(_tiles[cell])
	_tiles.clear()
	_arriving = null
	if _board == null:
		return
	for y in _board.size.y:
		for x in _board.size.x:
			var cell := Vector2i(x, y)
			var value := _board.value_at(cell)
			if value == Board.EMPTY:
				continue
			var tile := _spawn_tile(value, cell)
			if tile != null:
				_tiles[cell] = tile


func _on_board_popped(result: PopResult) -> void:
	# A pop arriving while the last one is still playing means something drove
	# the board past the input lock: a test, or a tool. The board has already
	# moved on twice, so the only honest picture is the current one.
	if not is_idle():
		finish_animation()
		return
	_clear_marks()
	_result = result
	_link_index = 0
	_begin_link()
	state_machine.transition_to(STATE_POPPING)


func _on_board_rose(row: PackedInt32Array) -> void:
	if not is_idle():
		finish_animation()
		return
	_clear_marks()
	var next: Dictionary[Vector2i, Tile] = {}
	_clear_moves()
	for cell: Vector2i in _tiles:
		var target := cell + Vector2i.UP
		next[target] = _tiles[cell]
		_queue_move(_tiles[cell], cell_to_local(target))
	var bottom := _board.size.y - 1
	for x in mini(row.size(), _board.size.x):
		if row[x] < 0:
			continue
		var tile := _spawn_tile(row[x], Vector2i(x, bottom + 1))
		if tile == null:
			continue
		next[Vector2i(x, bottom)] = tile
		_queue_move(tile, cell_to_local(Vector2i(x, bottom)))
	_tiles = next
	state_machine.transition_to(STATE_RISING)


## Starts the current link on screen: its tiles and stones begin to leave, its
## ice cracks at once, and the link is announced.
func _begin_link() -> void:
	var link := _result.links[_link_index]
	_link_elapsed = 0.0
	for cell: Vector2i in link.cells + link.stones:
		var tile: Tile = _tiles.get(cell)
		if tile == null:
			continue
		_tiles.erase(cell)
		_leaving.append(tile)
	for cell: Vector2i in link.cracked:
		var iced: Tile = _tiles.get(cell)
		if iced != null:
			iced.apply(Board.make(Board.Kind.TILE, Board.colour_of(iced.value)), tile_pixels())
	link_started.emit(_link_index, link)


func _idle_update(delta: float) -> void:
	if _marked.is_empty():
		return
	_pulse += delta * 7.0
	for tile: Tile in _marked:
		tile.pulse(_pulse)


## Both chain states run this: shrink the current link's tiles away, then start
## the next link, or the fall when there are no more.
func _chain_update(delta: float) -> void:
	_link_elapsed += delta
	var duration := pop_time if _link_index == 0 else blast_time
	var progress := 1.0 if duration <= 0.0 else minf(_link_elapsed / duration, 1.0)
	for tile: Tile in _leaving:
		tile.set_pop_progress(progress)
	if progress < 1.0:
		return
	for tile: Tile in _leaving:
		pool.release(tile)
	_leaving.clear()
	_link_index += 1
	if _link_index < _result.links.size():
		_begin_link()
		state_machine.transition_to(STATE_BLASTING)
		return
	_begin_fall()


func _begin_fall() -> void:
	if _result.made_special():
		_arriving = _spawn_tile(_result.created, _result.created_cell)
		if _arriving != null:
			_tiles[_result.created_cell] = _arriving
			_arriving.set_spawn_progress(0.0)
			special_created.emit(_result.created_cell, _result.created)
	_take_up_moves(_result.moves)
	if _moving.is_empty() and _arriving == null:
		_land()
		return
	state_machine.transition_to(STATE_FALLING)


func _falling_update(_delta: float) -> void:
	var progress := _phase_progress(fall_time)
	var drop := minf(progress / FALL_SHARE, 1.0)
	# Squared, so tiles start slowly and gather speed the way falling looks.
	var eased := drop * drop
	var bounce := 0.0
	if progress > FALL_SHARE:
		bounce = sin((progress - FALL_SHARE) / (1.0 - FALL_SHARE) * PI) * BOUNCE_PIXELS
	for i in _moving.size():
		var at := _move_from[i].lerp(_move_to[i], eased)
		if _move_to[i].y > _move_from[i].y:
			at.y -= bounce
		_moving[i].position = at
	if _arriving != null:
		_arriving.set_spawn_progress(minf(progress * 1.6, 1.0))
	if progress >= 1.0:
		if not _moving.is_empty():
			landed.emit()
		_land()


func _rising_update(_delta: float) -> void:
	var progress := _phase_progress(rise_time)
	var eased := 1.0 - (1.0 - progress) * (1.0 - progress)
	for i in _moving.size():
		_moving[i].position = _move_from[i].lerp(_move_to[i], eased)
	if progress >= 1.0:
		_land()


## Re-keys the drawn tiles onto the cells the board has already put them in, and
## notes which ones have somewhere to travel.
##
## The whole dictionary is rebuilt rather than edited in place because one pop's
## moves routinely use a cell as both a source and a destination; editing would
## overwrite a tile that had not been read yet.
func _take_up_moves(moves: Dictionary) -> void:
	var next: Dictionary[Vector2i, Tile] = {}
	_clear_moves()
	for cell: Vector2i in _tiles:
		var tile: Tile = _tiles[cell]
		var target: Vector2i = moves.get(cell, cell)
		next[target] = tile
		if target != cell:
			_queue_move(tile, cell_to_local(target))
	_tiles = next


func _queue_move(tile: Tile, to: Vector2) -> void:
	_moving.append(tile)
	_move_from.append(tile.position)
	_move_to.append(to)


func _clear_moves() -> void:
	_moving.clear()
	_move_from.clear()
	_move_to.clear()


## Everything is where the board says it is: snap it there, check it, unlock.
func _land() -> void:
	for i in _moving.size():
		_moving[i].position = _move_to[i]
	if _arriving != null:
		_arriving.set_spawn_progress(1.0)
	_arriving = null
	_result = null
	_clear_moves()
	if not matches_board():
		resyncs += 1
		_redraw()
	state_machine.transition_to(STATE_IDLE)
	animation_finished.emit()


## Drops every trace of an animation in progress and returns to idle, without
## announcing an arrival. The caller redraws.
func _stop_animating() -> void:
	_result = null
	_arriving = null
	_link_index = 0
	_clear_moves()
	state_machine.transition_to(STATE_IDLE)


func _mark(cell: Vector2i, mark: Tile.Mark) -> void:
	var tile: Tile = _tiles.get(cell)
	if tile == null:
		return
	tile.set_mark(mark)
	if not _marked.has(tile):
		_marked.append(tile)


func _clear_marks() -> void:
	for tile: Tile in _marked:
		if tile.value != Board.EMPTY:
			tile.set_mark(Tile.Mark.NONE)
			tile.scale = tile.base_scale
	_marked.clear()


## How far the current phase has run, 0 to 1. A duration of zero is complete
## immediately, which is what makes the animations switchable off.
func _phase_progress(duration: float) -> float:
	if duration <= 0.0:
		return 1.0
	return minf(state_machine.time_in_state / duration, 1.0)
