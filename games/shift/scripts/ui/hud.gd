class_name HUD
extends CanvasLayer
## Shift's heads-up display: which level, how it is going against par, what
## the round is doing, and the panel that celebrates a solve.
##
## Pure presentation, and it builds itself: there is no scene to keep in step
## with this script. The counters arrive as [code]Game[/code] signals; the level
## name, par and best come from [Level], because they outlive a round and so
## are not the session's business.

const STAR_FULL := preload("res://assets/textures/star_full.png")
const STAR_EMPTY := preload("res://assets/textures/star_empty.png")
## Width of the column down the left edge. [Level] centres the board in what
## is left.
const COLUMN_WIDTH := 240.0
const TEXT := Color(0.92, 0.94, 1.0)
const DIM := Color(0.62, 0.66, 0.8)
const GOLD := Color(1.0, 0.84, 0.36)
const WARN := Color(1.0, 0.62, 0.45)
const LEGEND := (
	"Move   Arrows / WASD / stick\n"
	+ "Undo   U  (pad B)    Redo  Y  (RB)\n"
	+ "Hint   H  (pad X)    Restart  R  (pad Y)\n"
	+ "Levels   Esc  (Start)"
)

## Where the star reveal's sound goes. Optional.
var sounds: SoundBank

var _notice := ""
var _lesson := ""
var _solved_stars := 0
var _title_label: Label
var _wing_label: Label
var _level_label: Label
var _moves_label: Label
var _pushes_label: Label
var _par_label: Label
var _best_label: Label
var _targets_label: Label
var _message_label: Label
var _stars: Array[TextureRect] = []
var _solved_panel: PanelContainer
var _solved_title: Label
var _solved_result: Label
var _solved_best: Label
var _solved_prompt: Label
var _solved_star_rects: Array[TextureRect] = []


func _ready() -> void:
	_build_column()
	_build_solved_panel()
	# Nothing here is for clicking. Left at their defaults, the containers would
	# swallow a click meant for the board behind them.
	for node in find_children("*", "Control", true, false):
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	Game.progress_changed.connect(_on_progress_changed)
	Game.counts_changed.connect(_on_counts_changed)
	Game.state_changed.connect(_on_state_or_stuck_changed.unbind(1))
	Game.stuck_changed.connect(_on_state_or_stuck_changed.unbind(1))
	_on_progress_changed(Game.progress, Game.goal)
	_on_counts_changed(Game.moves, Game.pushes)
	_refresh_message()


func set_title(title: String) -> void:
	_title_label.text = title.to_upper()


## Names the level being played and the wing it belongs to.
func set_level(number: int, total: int, level_name: String, wing: String) -> void:
	_level_label.text = "%d/%d  %s" % [number, total, level_name]
	_wing_label.text = wing.to_upper()


func set_par(par: int) -> void:
	_par_label.text = str(par)


## Shows the stored best for this level. 0 moves means it has never been solved.
func set_best(best_moves: int, best_stars: int) -> void:
	if best_moves <= 0:
		_best_label.text = "-"
	else:
		_best_label.text = "%d  %s" % [best_moves, "*".repeat(best_stars)]


## Sets what the status line says while a round is simply being played: the
## one-line lesson of the level's wing. Empty falls back to the plain prompt.
func set_lesson(text: String) -> void:
	_lesson = text
	_refresh_message()


## Puts a line over the status message until it is cleared with an empty
## string: the hint's words, mostly.
func set_notice(text: String) -> void:
	_notice = text
	_refresh_message()


## Opens the solved panel and reveals [param stars] of the three, one at a time.
func show_solved(moves: int, par: int, stars: int, new_best: bool, is_last: bool) -> void:
	_solved_stars = clampi(stars, 0, Campaign.MAX_STARS)
	_solved_title.text = "Solved!" if _solved_stars < Campaign.MAX_STARS else "Perfect!"
	_solved_result.text = "%d moves, par %d" % [moves, par]
	if Game.hints > 0:
		_solved_result.text += ", %d hint%s" % [Game.hints, "" if Game.hints == 1 else "s"]
	_solved_best.text = "New best!" if new_best else ""
	var onward := "Enter: level select" if is_last else "Enter: next level"
	_solved_prompt.text = "%s     R: replay     Esc: levels" % onward
	for rect in _solved_star_rects:
		rect.texture = STAR_EMPTY
	_solved_panel.visible = true
	var reveal := create_tween()
	for i in _solved_stars:
		reveal.tween_interval(0.22)
		reveal.tween_callback(_reveal_star.bind(i))


func hide_solved() -> void:
	_solved_panel.visible = false
	_solved_stars = 0


func is_solved_panel_visible() -> bool:
	return _solved_panel.visible


func title_text() -> String:
	return _title_label.text


func level_text() -> String:
	return _level_label.text


func wing_text() -> String:
	return _wing_label.text


func moves_text() -> String:
	return _moves_label.text


func pushes_text() -> String:
	return _pushes_label.text


func par_text() -> String:
	return _par_label.text


func best_text() -> String:
	return _best_label.text


func targets_text() -> String:
	return _targets_label.text


func message_text() -> String:
	return _message_label.text


## How many of the three stars in the column are lit: the stars a solve on the
## next move would still earn.
func stars_lit() -> int:
	var lit := 0
	for rect in _stars:
		if rect.texture == STAR_FULL:
			lit += 1
	return lit


## What the solved panel says about the result.
func solved_text() -> String:
	return _solved_result.text


## What the solved panel says about the record: "New best!" or nothing.
func solved_best_text() -> String:
	return _solved_best.text


## The stars the solved panel is awarding.
func solved_stars() -> int:
	return _solved_stars


## Status line for a session state. Being stuck outranks the usual prompt,
## because it is the one thing the player cannot see for themselves.
static func message_for(state: Session.State, stuck: bool) -> String:
	if state == Session.State.PLAYING and stuck:
		return "No way to finish from here. Undo (U) or restart (R)."
	match state:
		Session.State.PLAYING:
			return "Put a crate on every mark."
		Session.State.PAUSED:
			return "Paused."
		Session.State.WON:
			return "Solved."
		Session.State.LOST:
			return "Level left unfinished."
	return ""


func _build_column() -> void:
	var back := ColorRect.new()
	back.color = Color(0.06, 0.07, 0.105, 0.94)
	back.size = Vector2(COLUMN_WIDTH, 540.0)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	var edge := ColorRect.new()
	edge.color = Color(0.2, 0.22, 0.32)
	edge.position = Vector2(COLUMN_WIDTH - 2.0, 0.0)
	edge.size = Vector2(2.0, 540.0)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(edge)
	var box := VBoxContainer.new()
	box.position = Vector2(16.0, 12.0)
	box.size = Vector2(COLUMN_WIDTH - 32.0, 516.0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 4)
	add_child(box)
	_title_label = _label(box, "SHIFT", 30, GOLD)
	_wing_label = _label(box, "", 12, DIM)
	_level_label = _label(box, "", 17, TEXT)
	_level_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_spacer(box, 8.0)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 2)
	box.add_child(grid)
	_label(grid, "Moves", 15, DIM)
	_moves_label = _label(grid, "0", 17, TEXT)
	_label(grid, "Pushes", 15, DIM)
	_pushes_label = _label(grid, "0", 17, TEXT)
	_label(grid, "Par", 15, DIM)
	_par_label = _label(grid, "0", 17, TEXT)
	_label(grid, "Best", 15, DIM)
	_best_label = _label(grid, "-", 17, TEXT)
	_label(grid, "Marks", 15, DIM)
	_targets_label = _label(grid, "0 / 0", 17, TEXT)
	_spacer(box, 6.0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	box.add_child(row)
	for i in Campaign.MAX_STARS:
		_stars.append(_star_rect(row, 30.0))
	_spacer(box, 6.0)
	_message_label = _label(box, "", 14, TEXT)
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.custom_minimum_size = Vector2(0.0, 84.0)
	var filler := Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	filler.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(filler)
	_label(box, LEGEND, 10, DIM)


func _build_solved_panel() -> void:
	_solved_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.12, 0.96)
	style.border_color = GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(18.0)
	_solved_panel.add_theme_stylebox_override(&"panel", style)
	_solved_panel.size = Vector2(400.0, 236.0)
	var area_centre := Vector2(COLUMN_WIDTH + (960.0 - COLUMN_WIDTH) * 0.5, 270.0)
	_solved_panel.position = area_centre - _solved_panel.size * 0.5
	_solved_panel.visible = false
	add_child(_solved_panel)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override(&"separation", 8)
	_solved_panel.add_child(box)
	_solved_title = _label(box, "Solved!", 32, GOLD)
	_solved_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 14)
	box.add_child(row)
	for i in Campaign.MAX_STARS:
		_solved_star_rects.append(_star_rect(row, 56.0))
	_solved_result = _label(box, "", 18, TEXT)
	_solved_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_solved_best = _label(box, "", 16, GOLD)
	_solved_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_solved_prompt = _label(box, "", 13, DIM)
	_solved_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _spacer(parent: Node, height: float) -> void:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, height)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(gap)


func _star_rect(parent: Node, side: float) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = STAR_EMPTY
	rect.custom_minimum_size = Vector2(side, side)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.pivot_offset = Vector2(side, side) * 0.5
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rect)
	return rect


func _reveal_star(index: int) -> void:
	var rect := _solved_star_rects[index]
	rect.texture = STAR_FULL
	Fx.punch(rect, 1.5, 0.25)
	if sounds != null and sounds.has(&"star"):
		sounds.play(&"star")


func _refresh_message() -> void:
	var stuck_now := Game.stuck and Game.is_playing()
	if not _notice.is_empty() and not stuck_now:
		_message_label.text = _notice
	elif Game.is_playing() and not stuck_now and not _lesson.is_empty():
		_message_label.text = _lesson
	else:
		_message_label.text = message_for(Game.state, Game.stuck)
	_message_label.add_theme_color_override(&"font_color", WARN if stuck_now else TEXT)


func _on_progress_changed(progress: int, goal: int) -> void:
	_targets_label.text = "%d / %d" % [progress, goal]


func _on_counts_changed(moves: int, pushes: int) -> void:
	_moves_label.text = str(moves)
	_pushes_label.text = str(pushes)
	var reach := Game.stars_in_reach() if Game.par > 0 else Campaign.MAX_STARS
	for i in _stars.size():
		_stars[i].texture = STAR_FULL if i < reach else STAR_EMPTY


func _on_state_or_stuck_changed() -> void:
	_refresh_message()
