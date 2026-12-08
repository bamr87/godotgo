class_name Level
extends Node2D
## Shift's main scene: the only place where a [Puzzle], the [code]Game[/code]
## session, the [BoardView], the [Solver] and the player's hands meet.
##
## Everything here is wiring. The rules are in the puzzle, the round is in the
## session, the pixels are in the view, the records are in the store and the
## thinking is in the solver; a change that belongs to one of those does not
## belong in this file.
##
## The solver runs here, a few milliseconds a frame, after every change to the
## board. That one background search does three jobs: it makes the hint ready
## before it is asked for, it tells the player when the board can no longer be
## finished, and it stays out of the way of input, because it is sliced and
## thrown away the moment the position changes.

## Which action pushes the mover which way.
const MOVE_ACTIONS: Dictionary[StringName, Vector2i] = {
	&"move_up": Puzzle.UP,
	&"move_down": Puzzle.DOWN,
	&"move_left": Puzzle.LEFT,
	&"move_right": Puzzle.RIGHT,
}
const DIRECTION_WORDS: Dictionary[Vector2i, String] = {
	Puzzle.UP: "up",
	Puzzle.DOWN: "down",
	Puzzle.LEFT: "left",
	Puzzle.RIGHT: "right",
}
const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"step": preload("res://assets/audio/step.wav"),
	&"push": preload("res://assets/audio/push.wav"),
	&"slide": preload("res://assets/audio/slide.wav"),
	&"bump": preload("res://assets/audio/bump.wav"),
	&"fall": preload("res://assets/audio/fall.wav"),
	&"home": preload("res://assets/audio/home.wav"),
	&"plate": preload("res://assets/audio/plate.wav"),
	&"gate": preload("res://assets/audio/gate.wav"),
	&"warp": preload("res://assets/audio/warp.wav"),
	&"undo": preload("res://assets/audio/undo.wav"),
	&"hint": preload("res://assets/audio/hint.wav"),
	&"stuck": preload("res://assets/audio/stuck.wav"),
	&"star": preload("res://assets/audio/star.wav"),
	&"solved": preload("res://assets/audio/solved.wav"),
	&"select": preload("res://assets/audio/select.wav"),
	&"deny": preload("res://assets/audio/deny.wav"),
}
## Cell sizes the board may be drawn at, largest first. All multiples of the
## tile art, so the pixels stay square.
const CELL_SIZES: Array[int] = [64, 48, 32, 16]

## Level to open on boot, 1-based. 0 means "wherever the player left off": the
## first level not yet solved.
@export_range(0, 24, 1) var starting_level := 0
## Positions the background search may hold. Past this the game says it cannot
## see a way rather than guess.
@export_range(1000, 2000000, 1000) var hint_budget := 250000
## Microseconds a frame the background search may spend.
@export_range(200, 12000, 100) var solver_slice_usec := 3000
## Seconds a direction must be held before it starts repeating.
@export_range(0.05, 1.0, 0.01) var repeat_delay := 0.24
## Seconds between repeats while it is held.
@export_range(0.02, 0.5, 0.01) var repeat_interval := 0.1

## The board being played.
var puzzle: Puzzle
## Its level file: title, par and stored solution.
var spec: LevelSpec
## Which level is open, 1-based.
var level_number := 1
## Best-score storage. Replaceable so a test can point it at a scratch slot.
var progress_store: ProgressStore
## The background search for the current position, or null when its answer is
## already known. Public so a test can run it to the end.
var solver: Solver

# Position -> direction index of the next move of a shortest solution. Seeded
# from the level's stored solution and extended by every search that finds one,
# so a hint on a known line costs a dictionary lookup.
var _known_moves: Dictionary[PackedByteArray, int] = {}
var _known_left: Dictionary[PackedByteArray, int] = {}
var _searched_out := false
var _hint_wanted := false
var _buffered := Vector2i.ZERO
var _held: StringName = &""
var _repeat_in := 0.0

@onready var board: BoardView = $Board
@onready var hud: HUD = $HUD
@onready var select: LevelSelect = $LevelSelect
@onready var sounds: SoundBank = $Sounds


func _ready() -> void:
	progress_store = ProgressStore.new()
	for sound: StringName in SOUNDS:
		sounds.add(sound, SOUNDS[sound])
	board.sounds = sounds
	hud.sounds = sounds
	select.sounds = sounds
	Game.won.connect(_on_won)
	select.level_chosen.connect(_on_level_chosen)
	select.dismissed.connect(_on_select_dismissed)
	hud.set_title(ProjectSettings.get_setting("application/config/name", "Shift"))
	open_level(starting_level if starting_level > 0 else Campaign.next_unsolved(progress_store))


func _process(delta: float) -> void:
	_advance_solver()
	if select.is_open():
		return
	if _buffered != Vector2i.ZERO and not board.is_busy():
		var direction := _buffered
		_buffered = Vector2i.ZERO
		try_move(direction)
	if _held == &"":
		return
	if not Input.is_action_pressed(_held):
		_held = &""
		return
	_repeat_in -= delta
	if _repeat_in <= 0.0 and not board.is_busy():
		_repeat_in = repeat_interval
		request_move(MOVE_ACTIONS[_held])


func _unhandled_input(event: InputEvent) -> void:
	if select.is_open():
		_select_input(event)
		return
	for action: StringName in MOVE_ACTIONS:
		if event.is_action_pressed(action):
			_held = action
			_repeat_in = repeat_delay
			request_move(MOVE_ACTIONS[action])
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed(&"undo", true):
		undo_move()
	elif event.is_action_pressed(&"redo", true):
		redo_move()
	elif event.is_action_pressed(&"restart"):
		restart_level()
	elif event.is_action_pressed(&"hint"):
		request_hint()
	elif event.is_action_pressed(&"menu"):
		open_select()
	elif event.is_action_pressed(&"next_level"):
		next_level()
	elif event.is_action_pressed(&"mute"):
		sounds.muted = not sounds.muted
	elif _is_left_click(event):
		# On a solved board a click is "go on"; otherwise it is a step.
		if not next_level():
			_click_board((event as InputEventMouseButton).position)
	else:
		return
	get_viewport().set_input_as_handled()


## Opens a level by its 1-based number and starts a fresh round on it.
func open_level(number: int) -> void:
	level_number = Campaign.clamped(number)
	spec = Campaign.load_level(level_number)
	puzzle = spec.puzzle
	_buffered = Vector2i.ZERO
	_held = &""
	_known_moves.clear()
	_known_left.clear()
	_remember_line(puzzle, spec.solution)
	board.cell_size = _fitting_cell_size()
	board.show_puzzle(puzzle)
	board.rest_position = _centred_board_origin()
	board.position = board.rest_position
	hud.set_level(
		level_number, Campaign.level_count(), spec.title, Campaign.wing_name(level_number)
	)
	hud.set_par(spec.par)
	hud.set_lesson(Campaign.wing_lesson(level_number))
	hud.hide_solved()
	_show_best()
	_begin_round()


## The save key for the open level.
func level_id() -> String:
	return Campaign.level_id(level_number)


## Takes a move from the player. While the board is still animating the last
## one it is held, and made the moment the board is still: the lock that stops
## a fast player outrunning the picture, without dropping the key press.
func request_move(direction: Vector2i) -> void:
	if select.is_open() or not Game.is_playing():
		return
	if board.is_busy():
		_buffered = direction
	else:
		try_move(direction)


## Makes a move now. Returns false when the round is not running or the puzzle
## refused the move, and in neither case does anything change.
func try_move(direction: Vector2i) -> bool:
	if not Game.is_playing():
		return false
	if not puzzle.move(direction):
		board.bump(direction)
		return false
	board.play_move(puzzle.last_report)
	_position_changed()
	return true


## Takes the last move back. Free: the move counter goes back with it.
func undo_move() -> bool:
	if not Game.is_playing() or not puzzle.undo():
		return false
	_rewound()
	return true


## Replays a move that was undone.
func redo_move() -> bool:
	if not Game.is_playing() or not puzzle.redo():
		return false
	_rewound()
	return true


## Puts the level back to its starting layout. During a round that is a rewind,
## and redo walks it forward again; after the round is over it starts a new one.
func restart_level() -> void:
	puzzle.reset()
	if Game.is_playing():
		_rewound()
		return
	board.sync()
	hud.hide_solved()
	_begin_round()


## Asks for the next move of a shortest solution. Says so when the board is
## past saving, and when the search has not found a way within its budget. A
## hint asked for while the search is still running arrives when it finishes.
func request_hint() -> bool:
	if not Game.use_hint():
		return false
	_hint_wanted = true
	return _answer_hint()


## The hint's direction when one is known for the position on the board, or
## zero. Does not count as taking a hint.
func known_hint() -> Vector2i:
	var key := puzzle.snapshot()
	if not _known_moves.has(key):
		return Vector2i.ZERO
	return Puzzle.DIRECTIONS[_known_moves[key]]


## Moves on to the next level once this one is solved; after the last level it
## opens the level select instead. Refused while the board is unsolved, so the
## key cannot be used to skip a puzzle.
func next_level() -> bool:
	if Game.state != Session.State.WON:
		return false
	if level_number >= Campaign.level_count():
		open_select()
	else:
		open_level(level_number + 1)
	return true


## Opens the level select over the board, pausing the round behind it.
func open_select() -> void:
	if select.is_open():
		return
	Game.pause()
	select.open(progress_store, level_number)


## Walks away from the level in play. This is the only way a round is lost.
func abandon_level() -> bool:
	Game.resume()
	return Game.give_up()


## Runs the background search to its end in one go. For tests and tools; in
## play it is advanced a slice at a time by [method _process].
func finish_search() -> void:
	while solver != null and not solver.is_finished():
		solver.advance(4096)
	_advance_solver()


func _begin_round() -> void:
	Game.begin_level(level_number, puzzle.target_count(), spec.par)
	Game.seed_targets_filled(puzzle.targets_satisfied())
	_study_position()


# A move was made: tell the session, which may win the round, then think.
func _position_changed() -> void:
	Game.set_counts(puzzle.move_count(), puzzle.push_count())
	Game.set_targets_filled(puzzle.targets_satisfied())
	_study_position()


func _rewound() -> void:
	_buffered = Vector2i.ZERO
	board.sync()
	sounds.play(&"undo", 0.05)
	_position_changed()


# Works out what is known about the position now on the board: dead for a
# cheap reason, on a line already solved, or in need of a search.
func _study_position() -> void:
	board.clear_hint()
	hud.set_notice("")
	_hint_wanted = false
	_searched_out = false
	solver = null
	if not Game.is_playing():
		return
	if puzzle.is_dead():
		_declare_stuck()
		return
	Game.set_stuck(false)
	if not _known_moves.has(puzzle.snapshot()):
		solver = Solver.new()
		solver.begin(puzzle, hint_budget)


func _advance_solver() -> void:
	if solver == null or not Game.is_playing():
		return
	if not solver.is_finished():
		solver.advance_for(solver_slice_usec)
	if not solver.is_finished():
		return
	var finished := solver
	solver = null
	match finished.status:
		Solver.Status.SOLVED:
			_remember_line(puzzle, finished.moves_text())
		Solver.Status.UNSOLVABLE:
			_declare_stuck()
		Solver.Status.OUT_OF_BUDGET:
			_searched_out = true
	if _hint_wanted:
		_answer_hint()


func _declare_stuck() -> void:
	if Game.set_stuck(true):
		sounds.play(&"stuck")


func _answer_hint() -> bool:
	var direction := known_hint()
	if Game.stuck:
		hud.set_notice("")
	elif direction != Vector2i.ZERO:
		var left: int = _known_left[puzzle.snapshot()]
		board.show_hint(direction)
		hud.set_notice("Hint: go %s. %d to finish." % [DIRECTION_WORDS[direction], left])
		sounds.play(&"hint")
	elif _searched_out:
		hud.set_notice("Too far ahead to see a way from here. Try undoing a little.")
	else:
		hud.set_notice("Thinking...")
		return false
	_hint_wanted = false
	return direction != Vector2i.ZERO


# Records every position along a solution played from `from`, with the move
# that continues it and how many are left.
func _remember_line(from: Puzzle, letters: String) -> void:
	var walker := from.clone()
	for i in letters.length():
		var dir := Puzzle.DIRECTION_LETTERS.find(letters[i])
		if dir < 0:
			return
		var key := walker.snapshot()
		if walker.step(dir) == Puzzle.REFUSED:
			return
		_known_moves[key] = dir
		_known_left[key] = letters.length() - i


func _show_best() -> void:
	hud.set_best(progress_store.best_moves(level_id()), progress_store.stars(level_id()))


func _fitting_cell_size() -> int:
	var room := _board_area().size - Vector2(16.0, 16.0)
	for cell: int in CELL_SIZES:
		if puzzle.size.x * cell <= room.x and puzzle.size.y * cell <= room.y:
			return cell
	return CELL_SIZES[CELL_SIZES.size() - 1]


func _board_area() -> Rect2:
	var view := get_viewport_rect().size
	return Rect2(HUD.COLUMN_WIDTH, 0.0, view.x - HUD.COLUMN_WIDTH, view.y)


func _centred_board_origin() -> Vector2:
	var area := _board_area()
	return (area.position + (area.size - board.board_size()) * 0.5).round()


func _is_left_click(event: InputEvent) -> bool:
	var click := event as InputEventMouseButton
	return click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT


# A click on the board is a step towards it: along whichever axis the clicked
# cell is further from the mover.
func _click_board(at: Vector2) -> void:
	var offset := board.local_to_cell(board.to_local(at)) - puzzle.player
	if offset == Vector2i.ZERO:
		return
	if absi(offset.x) >= absi(offset.y):
		request_move(Vector2i(signi(offset.x), 0))
	else:
		request_move(Vector2i(0, signi(offset.y)))


func _select_input(event: InputEvent) -> void:
	for action: StringName in MOVE_ACTIONS:
		if event.is_action_pressed(action, true):
			select.move_cursor(MOVE_ACTIONS[action])
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed(&"next_level"):
		select.choose()
	elif event.is_action_pressed(&"menu") or event.is_action_pressed(&"undo"):
		select.dismiss()
	else:
		return
	get_viewport().set_input_as_handled()


func _on_level_chosen(number: int) -> void:
	select.close()
	if number == level_number and Game.state == Session.State.PAUSED:
		Game.resume()
		return
	abandon_level()
	open_level(number)


func _on_select_dismissed() -> void:
	Game.resume()


func _on_won(_result: Dictionary) -> void:
	var stars := Game.stars_in_reach()
	var new_best := progress_store.record_completion(level_id(), Game.moves, stars)
	solver = null
	board.clear_hint()
	board.celebrate()
	sounds.play(&"solved")
	_show_best()
	var is_last := level_number >= Campaign.level_count()
	hud.show_solved(Game.moves, spec.par, stars, new_best, is_last)
