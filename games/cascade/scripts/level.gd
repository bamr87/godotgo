class_name Level
extends Node2D
## Cascade's main scene: the only place where a [Board], the [code]Game[/code]
## session, the [BoardView], the menus and the pointer meet.
##
## Everything here is wiring. The rules are in the board, the round is in the
## session, the pixels are in the view, Surge's pacing is in [Surge] and the
## records are in the store; a change that belongs to one of those does not
## belong in this file. What this file does own is the order things happen in:
## a pop is resolved by the board, counted by the session and only then played
## back by the view, and the sound, the particles and the shake hang off the
## view's playback so they land with the picture.
##
## Mouse, keyboard and gamepad drive the same [member cursor] rather than three
## notions of what is selected: moving the pointer puts the cursor under it, the
## arrows and the stick step it, and a pop always takes the group the cursor is
## in. The pointer is followed from the events it sends, never polled, so a
## scripted click and a Wayland session behave the same as a real mouse. That is
## what lets the game be played, driven by a script and photographed without a
## pointer, and it is why the preview has exactly one thing to follow.

## Which action steps the cursor which way.
const CURSOR_ACTIONS: Dictionary[StringName, Vector2i] = {
	&"move_up": Vector2i.UP,
	&"move_down": Vector2i.DOWN,
	&"move_left": Vector2i.LEFT,
	&"move_right": Vector2i.RIGHT,
}
## Seconds a direction is held before the cursor starts repeating.
const REPEAT_DELAY := 0.28
## Seconds between repeats once it has.
const REPEAT_RATE := 0.085
## The part of the screen the board is centred in: everything right of the HUD
## and above the status line.
const BOARD_AREA := Rect2(240.0, 0.0, 720.0, 510.0)
## Cell sizes the board may be drawn at, largest first, each with the gap that
## leaves its tiles a whole multiple of their texture. The first that fits wins.
const CELL_SIZES: Array[Vector2i] = [Vector2i(62, 2), Vector2i(44, 4), Vector2i(32, 2)]
## The Surge board, in cells.
const SURGE_SIZE := Vector2i(9, 11)
## Seconds between a round ending and its result panel opening, so the last pop
## is seen landing first.
const RESULT_DELAY := 0.55
## Points for emptying the Surge board outright.
const SURGE_CLEAR_BONUS := 500
## Semitones above the chain note's own pitch for each successive link: a
## pentatonic scale, which climbs without ever sounding like a wrong note.
const CHAIN_SCALE: Array[int] = [0, 2, 4, 7, 9]
## The scale stops climbing after this many steps, two octaves up.
const CHAIN_TOP_STEP := 10

## Journey level to open on boot, 1-based. 0 resumes at the first level without
## a star.
@export_range(0, 64, 1) var starting_level := 0
## Seed for Surge runs. 0 picks a new one for every run.
@export_range(0, 999999, 1) var surge_seed := 0
## Open the title screen on boot. Tests switch it off to land in a level.
@export var open_on_title := true
## Idle seconds before the hint lights up. 0 switches the automatic hint off.
@export_range(0.0, 60.0, 0.5) var hint_delay := 7.0

## The board being played.
var board: Board
## Which Journey level is open, 1-based.
var level_number := 1
## The cell a pop would take, kept inside the board at all times.
var cursor := Vector2i.ZERO
## Record storage. Replaceable so a test can point it at a scratch slot.
var score_store: ScoreStore
## Surge's clock and row supply. Null in Journey.
var surge: Surge
## The screen shake blasts feed.
var shake := Shake.new(7)
## The pitch asked of the chain note for each link of the pop being played back
## after its first, in order. Cleared by the next pop. A test reads it to hear
## the chain climb without a sound card.
var chain_pitches: Array[float] = []

var _pointer_active := false
var _pointer_position := Vector2.ZERO
var _repeat_direction := Vector2i.ZERO
var _repeat_timer := 0.0
var _idle_time := 0.0
var _hint_shown := false
var _result_due := -1.0
var _was_in_danger := false
var _lost_reason := ""
var _new_best := false
var _surge_place := 0
var _chain_length := 0

@onready var board_view: BoardView = $World/Board
@onready var hud: HUD = $HUD
@onready var menus: Menus = $Menus
@onready var sounds: SoundBank = $Sounds
@onready var _world: Node2D = $World
@onready var _effects: Node2D = $World/Effects


func _ready() -> void:
	if score_store == null:
		score_store = ScoreStore.new()
	_load_sounds()
	Game.won.connect(_on_won)
	Game.lost.connect(_on_lost)
	Game.objective_reached.connect(_on_objective_reached)
	board_view.link_started.connect(_on_link_started)
	board_view.special_created.connect(_on_special_created)
	board_view.landed.connect(_on_tiles_landed)
	board_view.animation_finished.connect(_on_animation_finished)
	menus.journey_chosen.connect(open_map)
	menus.surge_chosen.connect(start_surge)
	menus.level_chosen.connect(_on_level_chosen)
	menus.resume_chosen.connect(resume)
	menus.retry_chosen.connect(restart)
	menus.next_chosen.connect(next_level)
	menus.map_chosen.connect(open_map)
	menus.title_chosen.connect(open_title)
	menus.new_run_chosen.connect(start_surge)
	menus.star_shown.connect(_on_star_shown)
	hud.set_title(ProjectSettings.get_setting("application/config/name", "Cascade"))
	load_level(starting_level if starting_level > 0 else score_store.next_unbeaten())
	if open_on_title:
		open_title()


func _process(delta: float) -> void:
	shake.update(delta)
	_world.position = shake.offset()
	_step_result_panel(delta)
	if not Game.is_playing() or menus.is_open():
		return
	_step_cursor_repeat(delta)
	_step_hint(delta)
	if Game.mode == Game.MODE_SURGE:
		_step_surge(delta)


func _unhandled_input(event: InputEvent) -> void:
	var wants_pause := event.is_action_pressed(&"pause")
	if wants_pause and (not menus.is_open() or menus.screen == Menus.SCREEN_PAUSE):
		toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if menus.is_open():
		# Esc, Start and the pad's cancel button all back out of the map; the
		# buttons themselves are driven by the engine's own focus handling.
		if wants_pause or event.is_action_pressed(&"ui_cancel"):
			if menus.screen == Menus.SCREEN_MAP:
				open_title()
				get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_follow_pointer((event as InputEventMouseMotion).position)
		return
	if _handle_cursor_keys(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"pop"):
		# A click says where as well as when; a key means the cursor as it is.
		if event is InputEventMouseButton:
			_follow_pointer((event as InputEventMouseButton).position)
			if not board.in_bounds(cell_at(_pointer_position)):
				return
		_note_input()
		if try_pop(cursor) == null and Game.is_playing() and board_view.is_idle():
			sounds.play(&"deny")
	elif event.is_action_pressed(&"restart"):
		restart()
	elif event.is_action_pressed(&"next_level"):
		if Game.state == Session.State.WON:
			next_level()
		else:
			bank()
	elif event.is_action_pressed(&"hint"):
		show_hint()
	elif event.is_action_pressed(&"raise"):
		raise_row()
	else:
		return
	get_viewport().set_input_as_handled()


## Opens a Journey level by its 1-based number and starts a fresh round on it.
## Restarting a level is this again: a level is data both of its sources can
## produce on demand, and a seeded board rebuilds identically, so a restart is a
## genuine retry of the same puzzle rather than a new one.
func load_level(number: int) -> void:
	level_number = clampi(number, 1, LevelBuilder.level_count())
	surge = null
	_show_board(LevelBuilder.load_level(level_number))
	board_view.show_limit = false
	var objective := LevelBuilder.objective_for(level_number, board)
	var stars := LevelBuilder.star_scores(level_number)
	Game.start_journey(objective, LevelBuilder.moves_for(level_number), stars[0], stars[1])
	hud.set_level(level_number, LevelBuilder.level_count(), LevelBuilder.level_name(level_number))
	hud.refresh()
	hud.set_message(LevelBuilder.level_tip(level_number))
	_after_round_started()


## Starts a Surge run. [param run_seed] of 0 uses [member surge_seed], and a
## fresh seed when that is 0 too. The opening rows come from the same seed as
## every row after them, so the whole run replays.
func start_surge(run_seed: int = 0) -> void:
	var chosen := run_seed if run_seed != 0 else surge_seed
	if chosen == 0:
		chosen = _fresh_seed()
	surge = Surge.new(chosen, SURGE_SIZE.x)
	var opening := Board.create(SURGE_SIZE, PackedInt32Array())
	for i in Surge.START_ROWS:
		opening.push_row(surge.next_row())
	_show_board(opening)
	board_view.show_limit = true
	board_view.danger = false
	_was_in_danger = false
	Game.start_surge()
	hud.set_surge(chosen, score_store.surge_best())
	hud.refresh()
	_after_round_started()


## The cell a point on screen falls in, in board coordinates. Points off the
## board come back out of range, which every [Board] query already tolerates.
func cell_at(screen_point: Vector2) -> Vector2i:
	return board_view.local_to_cell(board_view.to_local(screen_point))


## Where the middle of [param cell] is on screen: where a click has to land to
## hit it. Tests and scripted runs use it to aim.
func screen_point_of(cell: Vector2i) -> Vector2:
	return board_view.to_global(board_view.cell_to_local(cell))


## Puts the cursor on [param cell], clamped onto the board. Clamping rather than
## refusing means an arrow key at the edge holds position instead of doing
## nothing visible.
func move_cursor_to(cell: Vector2i) -> Vector2i:
	if board == null:
		return cursor
	var clamped := Vector2i(
		clampi(cell.x, 0, maxi(board.size.x - 1, 0)), clampi(cell.y, 0, maxi(board.size.y - 1, 0))
	)
	if clamped != cursor:
		cursor = clamped
		_refresh_preview()
	board_view.set_cursor(cursor, true)
	return cursor


## Pops the group under [param cell] and folds the result into the round.
## Returns what happened, or null for a refusal: the round is not running, a
## menu is open, the view is still playing the last pop, or nothing can be
## popped there. A refusal changes nothing at all.
func try_pop(cell: Vector2i) -> PopResult:
	if not Game.is_playing() or menus.is_open() or not board_view.is_idle():
		return null
	var result := board.pop(cell)
	if result == null:
		return null
	hud.set_preview(null)
	_chain_length = result.chain()
	chain_pitches.clear()
	Game.record_pop(result)
	if Game.mode == Game.MODE_SURGE:
		_after_surge_pop(result)
	elif Game.out_of_moves(board.is_stuck()):
		# No pop left, or no move left, ends the round whichever way it goes;
		# the session reads the objective to say which.
		Game.finish_board(board.is_empty(), board.is_stuck(), board.remaining())
	return result


## Ends a Journey level early once its objective is met, keeping the unused
## moves as bonus. Returns false when there is nothing to bank yet.
func bank() -> bool:
	return Game.bank(board.is_empty(), board.remaining())


## Starts the current level, or the current Surge seed, over.
func restart() -> void:
	menus.close()
	if Game.mode == Game.MODE_SURGE and surge != null:
		start_surge(surge.seed_value)
	else:
		load_level(level_number)


## Moves on to the next Journey level, or to the map after the last. Refused
## until the level has been won, so it cannot be used to skip one.
func next_level() -> bool:
	if Game.state != Session.State.WON or Game.mode != Game.MODE_JOURNEY:
		return false
	menus.close()
	if level_number >= LevelBuilder.level_count():
		open_map()
	else:
		load_level(level_number + 1)
	return true


## Pauses a running round behind the pause menu, or resumes one that this
## paused. Does nothing on any other screen.
func toggle_pause() -> void:
	if menus.screen == Menus.SCREEN_PAUSE:
		resume()
	elif not menus.is_open() and Game.pause():
		sounds.play(&"select")
		_hide_preview()
		menus.show_pause(Game.mode == Game.MODE_SURGE)


## Closes the pause menu and carries on.
func resume() -> void:
	menus.close()
	Game.resume()
	_refresh_preview()


## Opens the title screen over whatever is on the board, pausing a running round.
func open_title() -> void:
	Game.pause()
	_result_due = -1.0
	_hide_preview()
	var most := LevelBuilder.level_count() * 3
	menus.show_title(score_store.total_stars(), most, score_store.surge_best())


## Opens the Journey level map.
func open_map() -> void:
	Game.pause()
	_result_due = -1.0
	_hide_preview()
	menus.show_map(score_store)


## Lights up the pop the solver likes best right now. Returns the cell it would
## pop, or [constant Solver.NO_MOVE] when there is nothing to suggest.
func show_hint() -> Vector2i:
	if not Game.is_playing() or not board_view.is_idle():
		return Solver.NO_MOVE
	var cell := hint_cell()
	if cell == Solver.NO_MOVE:
		return cell
	board_view.show_hint(board.group_at(cell))
	hud.set_preview(board.preview(cell))
	_hint_shown = true
	return cell


## The pop the hint would point at.
func hint_cell() -> Vector2i:
	var objective := Game.objective
	if objective == null:
		# Surge has nothing to aim at but points.
		objective = Objective.new()
		objective.target = maxi(Game.score, 0) + 1000000
	return Solver.best_move(board, objective, Game.progress)


## Calls the next Surge row early, for points. Returns false outside Surge or
## while the board is busy.
func raise_row() -> bool:
	if Game.mode != Game.MODE_SURGE or not Game.is_playing() or not board_view.is_idle():
		return false
	Game.add_score(Surge.RAISE_POINTS)
	return push_row()


## Pushes the next Surge row now. A row that has nowhere to go ends the run.
## Returns true when the row went in.
func push_row() -> bool:
	if surge == null or not Game.is_playing():
		return false
	if not board.has_headroom():
		Game.top_out()
		return false
	board.push_row(surge.next_row())
	Game.record_row()
	sounds.play(&"row")
	# A tile under a still mouse is now a different tile; one the keyboard
	# cursor was on has moved up a row, and the cursor goes with it.
	if _pointer_active:
		move_cursor_to(cell_at(_pointer_position))
	else:
		move_cursor_to(cursor + Vector2i.UP)
	return true


## Opens the panel for the round that just ended, without waiting for the last
## animation. [Level] calls it itself after [constant RESULT_DELAY].
func show_result() -> void:
	_result_due = -1.0
	if Game.mode == Game.MODE_SURGE:
		_show_surge_result()
	elif Game.state == Session.State.WON:
		_show_complete()
	elif Game.state == Session.State.LOST:
		_show_failed()


## The save key for the open level.
func level_id() -> String:
	return LevelBuilder.level_id(level_number)


## The pitch the chain note is played at for the link in position [param link]
## of a chain, counted from 1. The first link is the pop itself and has no chain
## note; the second plays the note as generated, and each one after climbs a
## step of [constant CHAIN_SCALE], into the next octave when the scale runs out.
static func chain_pitch(link: int) -> float:
	var step := clampi(link - 2, 0, CHAIN_TOP_STEP)
	@warning_ignore("integer_division")
	var semitones := CHAIN_SCALE[step % CHAIN_SCALE.size()] + 12 * (step / CHAIN_SCALE.size())
	return pow(2.0, float(semitones) / 12.0)


func _show_board(new_board: Board) -> void:
	board = new_board
	var fit := cell_size_for(board.size)
	board_view.cell_size = fit.x
	board_view.tile_inset = fit.y
	board_view.render(board)
	var extent := board_view.board_size()
	board_view.position = (BOARD_AREA.position + (BOARD_AREA.size - extent) * 0.5).round()


## The cell size and tile gap a board of [param extent] cells is drawn at: the
## largest entry of [constant CELL_SIZES] that fits the board, frame included,
## in its part of the screen. A small board is drawn large rather than left
## adrift in the middle.
static func cell_size_for(extent: Vector2i) -> Vector2i:
	var room := BOARD_AREA.size - Vector2.ONE * (BoardView.FRAME_MARGIN * 2.0 + 4.0)
	for option: Vector2i in CELL_SIZES:
		if extent.x * option.x <= room.x and extent.y * option.x <= room.y:
			return option
	return CELL_SIZES[CELL_SIZES.size() - 1]


func _after_round_started() -> void:
	menus.close()
	shake.stop()
	_result_due = -1.0
	_lost_reason = ""
	_idle_time = 0.0
	_hint_shown = false
	sounds.reset_counts()
	# Out of range first, so the move below always registers as a change and
	# the preview is rebuilt for the new board.
	cursor = Vector2i(-1, -1)
	if _pointer_active:
		move_cursor_to(cell_at(_pointer_position))
	else:
		move_cursor_to(Vector2i(floori(board.size.x * 0.5), board.size.y - 1))
	_refresh_preview()


func _follow_pointer(screen_point: Vector2) -> void:
	_pointer_position = screen_point
	var cell := cell_at(screen_point)
	if not board.in_bounds(cell):
		return
	_pointer_active = true
	if cell != cursor:
		_note_input()
		move_cursor_to(cell)


## Steps the cursor for a direction that was just pressed and arms the repeat.
## Key echo is ignored on purpose: a stick has none, so the repeat is timed here
## and behaves the same on every device.
func _handle_cursor_keys(event: InputEvent) -> bool:
	for action: StringName in CURSOR_ACTIONS:
		if event.is_action_pressed(action):
			_pointer_active = false
			_repeat_direction = CURSOR_ACTIONS[action]
			_repeat_timer = REPEAT_DELAY
			_step_cursor(_repeat_direction)
			return true
		if event.is_action_released(action) and _repeat_direction == CURSOR_ACTIONS[action]:
			_repeat_direction = Vector2i.ZERO
			return true
	return false


func _step_cursor(direction: Vector2i) -> void:
	var before := cursor
	_note_input()
	move_cursor_to(cursor + direction)
	if cursor != before:
		sounds.play(&"move")


func _step_cursor_repeat(delta: float) -> void:
	if _repeat_direction == Vector2i.ZERO:
		return
	var held := false
	for action: StringName in CURSOR_ACTIONS:
		if CURSOR_ACTIONS[action] == _repeat_direction and Input.is_action_pressed(action):
			held = true
	if not held:
		_repeat_direction = Vector2i.ZERO
		return
	_repeat_timer -= delta
	if _repeat_timer <= 0.0:
		_repeat_timer = REPEAT_RATE
		_step_cursor(_repeat_direction)


func _step_hint(delta: float) -> void:
	if hint_delay <= 0.0 or _hint_shown or Game.mode != Game.MODE_JOURNEY:
		return
	if not board_view.is_idle():
		_idle_time = 0.0
		return
	_idle_time += delta
	if _idle_time >= hint_delay:
		show_hint()


func _step_surge(delta: float) -> void:
	if surge == null:
		return
	surge.tick(delta)
	var in_danger := board.tallest_column() >= board.size.y - 1
	board_view.danger = in_danger
	if in_danger and not _was_in_danger:
		sounds.play(&"warn")
		board_view.queue_redraw()
	_was_in_danger = in_danger
	hud.set_surge_clock(surge.pressure(), surge.freeze_left, surge.level(), in_danger)
	if not board_view.is_idle():
		return
	# A Surge board with nothing to pop is fed at once: the mode cannot jam.
	if surge.is_due() or board.is_stuck():
		push_row()


func _step_result_panel(delta: float) -> void:
	if _result_due < 0.0 or not board_view.is_idle():
		return
	_result_due -= delta
	if _result_due <= 0.0:
		show_result()


func _after_surge_pop(result: PopResult) -> void:
	var earned := Surge.freeze_for(result)
	if earned > 0.0:
		surge.freeze(earned)
		sounds.play(&"freeze")
	if board.is_empty():
		Game.add_score(SURGE_CLEAR_BONUS)
		surge.freeze(Surge.MAX_FREEZE)


## Forgets the hint and restarts the idle clock: the player is doing something.
func _note_input() -> void:
	_idle_time = 0.0
	if _hint_shown:
		_hint_shown = false
		board_view.clear_marks()
		_refresh_preview()


func _refresh_preview() -> void:
	if board == null or _hint_shown or not board_view.is_idle():
		return
	var result: PopResult = board.preview(cursor) if Game.is_playing() else null
	board_view.show_preview(result)
	hud.set_preview(result)


## Stops picking anything out: a menu is going up over the board.
func _hide_preview() -> void:
	_hint_shown = false
	board_view.clear_marks()
	board_view.set_cursor(cursor, false)
	hud.set_preview(null)


func _fresh_seed() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0) % 899999 + 100000


func _load_sounds() -> void:
	var names: Array[String] = [
		"pop", "pop_big", "bomb", "line", "prism", "stone", "ice", "special", "fall", "move"
	]
	names.append_array(["select", "deny", "target", "win", "lose", "row", "warn", "freeze"])
	names.append_array(["clear", "star_1", "star_2", "star_3", "chain"])
	for sound: String in names:
		sounds.add(StringName(sound), load("res://assets/audio/%s.wav" % sound))


## Where the middle of a board cell is inside the effects layer.
func _effect_point(cell: Vector2i) -> Vector2:
	return board_view.position + board_view.cell_to_local(cell)


func _on_level_chosen(number: int) -> void:
	sounds.play(&"select")
	load_level(number)


## One link of a chain has started on screen: make it felt.
func _on_link_started(index: int, link: PopResult.Link) -> void:
	var step := index + 1
	match link.kind:
		PopResult.LINK_BOMB:
			sounds.play(&"bomb", 0.06)
			shake.add(0.34 + 0.06 * index)
		PopResult.LINK_LINE:
			sounds.play(&"line", 0.04)
			shake.add(0.3 + 0.06 * index)
		PopResult.LINK_PRISM:
			sounds.play(&"prism")
			shake.add(0.4 + 0.06 * index)
		_:
			var big := link.cells.size() >= Board.BOMB_AT
			sounds.play(&"pop_big" if big else &"pop", 0.08)
			if big:
				shake.add(0.12 + 0.02 * link.cells.size())
	if index > 0:
		# The same note for every link, a step higher each time, so a long
		# chain is heard climbing.
		var pitch := chain_pitch(step)
		chain_pitches.append(pitch)
		sounds.play(&"chain", 0.0, 0.0, pitch)
	for i in link.cells.size():
		var tint := TileArt.colour_for(link.values[i])
		Fx.burst(_effects, _effect_point(link.cells[i]), tint, 6, 150.0, 0.42, 4.0)
	for cell: Vector2i in link.stones:
		Fx.burst(_effects, _effect_point(cell), TileArt.STONE_COLOUR, 9, 170.0, 0.5, 4.0)
	for cell: Vector2i in link.cracked:
		Fx.burst(_effects, _effect_point(cell), TileArt.ICE_COLOUR, 7, 120.0, 0.4, 3.0)
	if not link.stones.is_empty():
		sounds.play(&"stone", 0.08)
	if not link.cracked.is_empty():
		sounds.play(&"ice", 0.05)
	var text := "+%d" % link.points
	var tint := Color.WHITE
	var size := 18
	if step > 1:
		text = "x%d  +%d" % [link.multiplier, link.points]
		tint = UiKit.GOLD
		size = mini(18 + step * 3, 34)
	Fx.popup(_effects, _effect_point(link.origin), text, tint, 34.0, 0.85, size)
	# The last link of a long chain gets the whole chain called out.
	if step == _chain_length and _chain_length >= 3:
		var middle := board_view.position + board_view.board_size() * 0.5
		Fx.popup(_effects, middle, "CHAIN x%d!" % _chain_length, UiKit.GOLD, 40.0, 1.3, 34)


func _on_special_created(cell: Vector2i, value: int) -> void:
	sounds.play(&"special")
	var made := TileArt.special_name(Board.kind_of(value))
	Fx.popup(_effects, _effect_point(cell) + Vector2(0.0, -22.0), made + "!", UiKit.COOL, 26.0, 0.9)
	Fx.burst(_effects, _effect_point(cell), Color.WHITE, 10, 110.0, 0.4, 3.0)


func _on_tiles_landed() -> void:
	sounds.play(&"fall", 0.1)


func _on_animation_finished() -> void:
	_refresh_preview()


# The announcement itself is the HUD's: the objective card turns green and
# says so, clear of the board, where a banner over the frame's edge was not.
func _on_objective_reached() -> void:
	sounds.play(&"target")


func _on_star_shown(index: int) -> void:
	sounds.play(StringName("star_%d" % clampi(index, 1, 3)))


func _on_won(_result: Dictionary) -> void:
	sounds.play(&"win")
	_hide_preview()
	_new_best = score_store.record_level(level_id(), Game.score, Game.stars(), Game.best_chain)
	_result_due = RESULT_DELAY


func _on_lost(reason: String) -> void:
	sounds.play(&"lose")
	_hide_preview()
	_lost_reason = reason
	_surge_place = 0
	if Game.mode == Game.MODE_JOURNEY:
		score_store.record_level(level_id(), Game.score, 0, Game.best_chain)
	elif Game.score > 0:
		# A run that scored nothing is not a result worth a place on the table.
		var run_seed := surge.seed_value if surge != null else 0
		_surge_place = score_store.record_surge(Game.score, Game.rows, Game.best_chain, run_seed)
	_result_due = RESULT_DELAY


func _show_complete() -> void:
	var info := {
		"name": LevelBuilder.level_name(level_number),
		"stars": Game.stars(),
		"score": Game.score,
		"bonus": Game.bonus,
		"best": score_store.best_score(level_id()),
		"chain": Game.best_chain,
		"new_best": _new_best,
		"has_next": level_number < LevelBuilder.level_count(),
	}
	menus.show_complete(info)


func _show_failed() -> void:
	var info := {
		"name": LevelBuilder.level_name(level_number),
		"reason": _lost_reason,
		"objective": Game.objective.describe() if Game.objective != null else "",
		"progress": "%d / %d" % [mini(Game.progress, Game.goal), Game.goal],
	}
	menus.show_failed(info)


func _show_surge_result() -> void:
	var info := {
		"score": Game.score,
		"rows": Game.rows,
		"chain": Game.best_chain,
		"place": _surge_place,
		"table": score_store.surge_scores(),
	}
	menus.show_surge_over(info)
