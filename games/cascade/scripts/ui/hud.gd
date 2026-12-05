class_name HUD
extends CanvasLayer
## Cascade's heads-up display: the mode and level, the objective and how far
## along it is, the moves left (or, in Surge, the row that is coming), the score
## with its stars, the last chain, and what the group under the cursor would do.
##
## Pure presentation, built in code from [UiKit]. The counters arrive as
## [code]Game[/code] signals; the level name, the preview and the Surge clock are
## pushed in by [Level], because they are not the session's business.
##
## Every line the player reads comes from a static formatter, so a test can
## assert the wording without building a [CanvasLayer].

## Width of the column the HUD occupies. The board is laid out clear of it.
const PANEL_WIDTH := 232.0
## What the objective card reads once the objective has been met.
const OBJECTIVE_MET := "OBJECTIVE MET!"

var _target_met := false
var _last_chain := 0
var _lost_reason := ""

var _title: Label
var _mode: Label
var _level: Label
var _objective: Label
var _objective_bar: ProgressBar
var _objective_count: Label
var _moves_title: Label
var _moves: Label
var _surge_bar: ProgressBar
var _surge_detail: Label
var _score: Label
var _stars: HBoxContainer
var _next_star: Label
var _chain: Label
var _preview: Label
var _message: Label


func _ready() -> void:
	_build()
	Game.score_changed.connect(_on_score_changed)
	Game.progress_changed.connect(_on_progress_changed)
	Game.moves_changed.connect(_on_moves_changed)
	Game.popped.connect(_on_popped)
	Game.rows_changed.connect(_on_rows_changed)
	Game.objective_reached.connect(_on_objective_reached)
	Game.state_changed.connect(_on_state_changed)
	Game.lost.connect(_on_lost)
	refresh()


## Re-reads everything from the session. [Level] calls it after a round starts,
## because starting a round changes more than any one signal carries.
func refresh() -> void:
	_target_met = Game.objective_complete()
	_last_chain = 0
	if not Game.is_over():
		_lost_reason = ""
	_on_score_changed(Game.score)
	_on_progress_changed(Game.progress, Game.goal)
	_on_moves_changed(Game.moves_left, Game.moves_limit)
	_on_rows_changed(Game.rows)
	_chain.text = format_chain(0, Game.best_chain)
	var surge := Game.mode == Game.MODE_SURGE
	_objective_bar.visible = not surge
	_objective_count.visible = not surge
	_surge_bar.visible = surge
	_surge_detail.visible = surge
	_moves.visible = not surge
	_stars.visible = not surge
	_moves_title.text = "NEXT ROW" if surge else "MOVES"
	if surge:
		_objective.text = "Survive. Keep every column under the line."
	elif Game.objective != null:
		_objective.text = Game.objective.describe()
	_refresh_message()


func set_title(title: String) -> void:
	_title.text = title.to_upper()


## Names the Journey level being played.
func set_level(number: int, total: int, level_name: String) -> void:
	_mode.text = "JOURNEY  %d / %d" % [number, total]
	_level.text = level_name


## Labels a Surge run with the seed that would replay it.
func set_surge(run_seed: int, best: int) -> void:
	_mode.text = "SURGE  seed %d" % run_seed
	_level.text = "Best %d" % best if best > 0 else "No best yet"


## Shows what popping at the cursor would do. Null clears the readout.
func set_preview(result: PopResult) -> void:
	_preview.text = format_preview(result)


## Shows the Surge clock: [param pressure] is 0 to 1 towards the next row.
func set_surge_clock(pressure: float, freeze_left: float, level: int, in_danger: bool) -> void:
	_surge_bar.value = clampf(pressure, 0.0, 1.0)
	_surge_detail.text = format_surge(level, Game.rows, freeze_left, in_danger)
	_surge_detail.add_theme_color_override(
		&"font_color", UiKit.BAD if in_danger else (UiKit.COOL if freeze_left > 0.0 else UiKit.DIM)
	)


## Replaces the status line, for a level's opening tip. The next state change
## puts the usual line back.
func set_message(text: String) -> void:
	_message.text = text


func title_text() -> String:
	return _title.text


func mode_text() -> String:
	return _mode.text


func level_text() -> String:
	return _level.text


func objective_text() -> String:
	return _objective.text


func progress_text() -> String:
	return _objective_count.text


## True while the objective card is dressed as met: green bar, green banner.
func objective_banner_shown() -> bool:
	return _objective_count.text == OBJECTIVE_MET


func moves_text() -> String:
	return _moves.text


func score_text() -> String:
	return _score.text


func next_star_text() -> String:
	return _next_star.text


func chain_text() -> String:
	return _chain.text


func preview_text() -> String:
	return _preview.text


func surge_text() -> String:
	return _surge_detail.text


func message_text() -> String:
	return _message.text


## Stars currently lit beside the score.
func stars_lit() -> int:
	var lit := 0
	for child in _stars.get_children():
		if (child as TextureRect).texture == UiKit.STAR_FULL:
			lit += 1
	return lit


## True once this round has met its objective.
func target_met() -> bool:
	return _target_met


## What the group under the cursor would do, in two short lines: its size and
## points, then what it leaves behind or sets off. Empty when nothing can be
## popped there. The numbers are [PopResult]'s own, so the readout cannot
## promise something the pop does not deliver.
static func format_preview(result: PopResult) -> String:
	if result == null or result.links.is_empty():
		return "Point at a group of two or more."
	var first := ""
	if result.group_size > 0:
		first = "Group of %d: %d pts" % [result.group_size, result.links[0].points]
	else:
		first = "Set off the %s" % String(result.links[0].kind).to_upper()
	var second := ""
	if result.chain() > 1:
		second = "Chain x%d: %d pts in all" % [result.chain(), result.score]
	elif result.group_size == 0:
		second = "%d pts" % result.score
	if result.made_special():
		var made := TileArt.special_name(Board.kind_of(result.created))
		second = "%sLeaves a %s" % [second + ". " if not second.is_empty() else "", made]
	if second.is_empty():
		second = _next_special_text(result.group_size)
	return "%s\n%s" % [first, second]


## The line under the objective bar: the count while the objective is open,
## and the banner once it is met. The banner lives here, in the panel, rather
## than over the board, so it never sits across the board's frame.
static func format_progress(progress: int, goal: int, met: bool) -> String:
	if met:
		return OBJECTIVE_MET
	return "%d / %d" % [clampi(progress, 0, goal), goal]


## The chain readout: the last chain when it was worth calling out, and the
## round's best.
static func format_chain(last: int, best: int) -> String:
	var shown := "Chain x%d!" % last if last > 1 else "Chain -"
	if best > 1:
		shown += "   best x%d" % best
	return shown


## The moves readout: the number left, or a dash when the level has no limit.
static func format_moves(moves_left: int, moves_limit: int) -> String:
	return str(moves_left) if moves_limit > 0 else "-"


## What the score still needs for its next star, or that it has them all.
static func format_next_star(score: int, two_stars: int, three_stars: int) -> String:
	if score < two_stars:
		return "2 stars at %d" % two_stars
	if score < three_stars:
		return "3 stars at %d" % three_stars
	return "3-star score!"


## The Surge detail line under the row bar.
static func format_surge(level: int, rows: int, freeze_left: float, in_danger: bool) -> String:
	if in_danger:
		return "DANGER  -  row %d" % rows
	if freeze_left > 0.0:
		return "FROZEN %.1fs  -  row %d" % [freeze_left, rows]
	return "Speed %d  -  row %d" % [level, rows]


## Status line for a round. [param met] is whether the objective has been met,
## which while playing is the difference between chasing it and banking it.
static func message_for(
	state: Session.State, mode: StringName, met: bool, reason: String = ""
) -> String:
	var surge := mode == Game.MODE_SURGE
	var line := ""
	match state:
		Session.State.PLAYING:
			if surge:
				line = "Pop fast. Chains freeze the rise. E calls a row early for points."
			elif met:
				line = "Objective met! N banks the level: +%d per move left." % Objective.MOVE_BONUS
			else:
				line = "Click a group, or move with the arrows and press Space."
		Session.State.PAUSED:
			line = "Paused."
		Session.State.WON:
			line = "Level complete!"
		Session.State.LOST:
			if surge:
				line = "Topped out."
			elif reason == Game.REASON_MOVES:
				line = "Out of moves."
			else:
				line = "No pops left."
	return line


static func _next_special_text(group_size: int) -> String:
	for threshold: int in [Board.BOMB_AT, Board.LINE_AT, Board.PRISM_AT]:
		if group_size < threshold:
			var made := TileArt.special_name(Board.special_for(threshold))
			return "%d more would leave a %s" % [threshold - group_size, made]
	return ""


func _build() -> void:
	var root := PanelContainer.new()
	root.theme = UiKit.theme()
	root.position = Vector2(8.0, 8.0)
	root.custom_minimum_size = Vector2(PANEL_WIDTH - 8.0, 0.0)
	root.size = root.custom_minimum_size
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 6)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(column)

	_title = UiKit.label("CASCADE", 26, UiKit.GOLD)
	_mode = UiKit.label("JOURNEY", 12, UiKit.DIM)
	_level = UiKit.label("", 18)
	_level.clip_text = true
	column.add_child(_title)
	column.add_child(_mode)
	column.add_child(_level)

	_objective = UiKit.label("", 14)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective_bar = UiKit.bar()
	_objective_count = UiKit.label("0 / 0", 13, UiKit.DIM)
	column.add_child(
		UiKit.card(
			[UiKit.label("OBJECTIVE", 11, UiKit.DIM), _objective, _objective_bar, _objective_count]
		)
	)

	_moves_title = UiKit.label("MOVES", 11, UiKit.DIM)
	_moves = UiKit.label("0", 30)
	_surge_bar = UiKit.bar(12.0)
	_surge_detail = UiKit.label("", 13, UiKit.DIM)
	column.add_child(UiKit.card([_moves_title, _moves, _surge_bar, _surge_detail]))

	_score = UiKit.label("0", 28, UiKit.GOLD)
	_stars = UiKit.star_row(0, 22.0)
	_stars.alignment = BoxContainer.ALIGNMENT_BEGIN
	_next_star = UiKit.label("", 12, UiKit.DIM)
	column.add_child(UiKit.card([UiKit.label("SCORE", 11, UiKit.DIM), _score, _stars, _next_star]))

	_chain = UiKit.label("Chain -", 14, UiKit.COOL)
	_preview = UiKit.label("", 13)
	_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview.custom_minimum_size = Vector2(0.0, 38.0)
	column.add_child(UiKit.card([_chain, _preview]))

	# The status line runs along the bottom of the play area rather than down
	# the panel, where a two-line tip would push the cards off the screen.
	_message = UiKit.label("", 14, UiKit.TEXT)
	_message.theme = root.theme
	_message.position = Vector2(PANEL_WIDTH + 8.0, 512.0)
	_message.size = Vector2(960.0 - PANEL_WIDTH - 16.0, 22.0)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.clip_text = true
	add_child(_message)


func _on_score_changed(score: int) -> void:
	_score.text = str(score)
	UiKit.set_stars(_stars, Game.stars_at(score) if _target_met else 0)
	if Game.mode == Game.MODE_SURGE:
		_next_star.text = ""
	else:
		_next_star.text = format_next_star(score, Game.star_scores[0], Game.star_scores[1])


func _on_progress_changed(progress: int, goal: int) -> void:
	_objective_bar.value = clampf(float(progress) / float(maxi(goal, 1)), 0.0, 1.0)
	if progress == 0 and _target_met:
		# A board just started, and the flag belongs to the one before it.
		# Session.start() emits this on every round, which matters most when a
		# level is restarted from inside PLAYING: the state never changes
		# there, so state_changed never arrives at all.
		_target_met = false
		_refresh_message()
	_dress_objective(progress, goal)


func _on_moves_changed(moves_left: int, moves_limit: int) -> void:
	_moves.text = format_moves(moves_left, moves_limit)
	var tight := moves_limit > 0 and moves_left <= 3
	_moves.add_theme_color_override(&"font_color", UiKit.BAD if tight else UiKit.TEXT)


func _on_popped(result: PopResult) -> void:
	_last_chain = result.chain()
	_chain.text = format_chain(_last_chain, Game.best_chain)
	if _last_chain > 1:
		Fx.punch(_chain, 1.25, 0.2)
	Fx.punch(_score, 1.12, 0.15)


func _on_rows_changed(_rows: int) -> void:
	pass


func _on_objective_reached() -> void:
	_target_met = true
	_on_score_changed(Game.score)
	_dress_objective(Game.progress, Game.goal)
	Fx.punch(_objective_count, 1.25, 0.3)
	Fx.punch(_stars, 1.3, 0.25)
	_refresh_message()


## Shows the objective card as open or as met: the count or the banner, and the
## bar in the panel's blue or in green.
func _dress_objective(progress: int, goal: int) -> void:
	_objective_count.text = format_progress(progress, goal, _target_met)
	var tint := UiKit.GOOD if _target_met else UiKit.DIM
	_objective_count.add_theme_color_override(&"font_color", tint)
	var fill := UiKit.box(UiKit.GOOD if _target_met else UiKit.ACCENT, Color.TRANSPARENT, 5, 0)
	fill.set_content_margin_all(0.0)
	_objective_bar.add_theme_stylebox_override(&"fill", fill)


func _on_state_changed(_state: Session.State) -> void:
	_refresh_message()


# The session changes state before it says why the round was lost, so the line
# is written once without the reason and corrected here a moment later.
func _on_lost(reason: String) -> void:
	_lost_reason = reason
	_refresh_message()


func _refresh_message() -> void:
	_message.text = message_for(Game.state, Game.mode, _target_met, _lost_reason)
