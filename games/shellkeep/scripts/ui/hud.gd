class_name HUD
extends CanvasLayer
## Heads-up display driven by the [code]Game[/code] session's signals: health
## pips, gold, the current quest and its goal, the room's name and path, and a
## line describing whatever the hero is looking at. Pure presentation; it never
## changes state.

const PIP_FULL := preload("res://assets/textures/pip_full.png")
const PIP_EMPTY := preload("res://assets/textures/pip_empty.png")

const TYPING_HINT := "Typing  -  Esc to walk"
const WALKING_HINT := "Walking  -  WASD move, Q/E or mouse turn, Enter to type"

@onready var _pips: HBoxContainer = %Pips
@onready var _gold_label: Label = %GoldLabel
@onready var _quest_label: Label = %QuestLabel
@onready var _goal_label: Label = %GoalLabel
@onready var _room_label: Label = %RoomLabel
@onready var _path_label: Label = %PathLabel
@onready var _mode_label: Label = %ModeLabel
@onready var _focus_label: Label = %FocusLabel
@onready var _message_label: Label = %MessageLabel
@onready var _crosshair: Control = %Crosshair


func _ready() -> void:
	Game.score_changed.connect(_on_score_changed)
	Game.progress_changed.connect(_on_progress_changed)
	Game.health_changed.connect(_on_health_changed)
	Game.state_changed.connect(_on_state_changed)
	Game.world_changed.connect(_on_world_changed)
	_on_score_changed(Game.score)
	_on_progress_changed(Game.progress, Game.goal)
	_on_health_changed(Game.hp, Game.max_hp)
	_on_state_changed(Game.state)
	_on_world_changed()
	set_typing(false)


## Shows which mode the keyboard is in, and hides the crosshair while typing.
func set_typing(typing: bool) -> void:
	_mode_label.text = TYPING_HINT if typing else WALKING_HINT
	_crosshair.visible = not typing
	_focus_label.visible = not typing


## Sets the line under the crosshair describing what the hero is looking at.
func set_focus_text(text: String) -> void:
	_focus_label.text = text


func focus_text() -> String:
	return _focus_label.text


## Health as "hp/max", read back from the pips drawn.
func health_text() -> String:
	var full := 0
	for pip: TextureRect in _pips.get_children():
		full += 1 if pip.texture == PIP_FULL else 0
	return "%d/%d" % [full, _pips.get_child_count()]


func gold_text() -> String:
	return _gold_label.text


## The quest line, e.g. "Read the scroll  (2 of 15 done)".
func quest_text() -> String:
	return _quest_label.text


## What the current quest asks for.
func goal_text() -> String:
	return _goal_label.text


## The room's title.
func room_text() -> String:
	return _room_label.text


## The room's path.
func path_text() -> String:
	return _path_label.text


func mode_text() -> String:
	return _mode_label.text


## The banner shown when the round is over; empty while playing.
func message_text() -> String:
	return _message_label.text


## Banner for a [enum Session.State] value.
static func message_for(state: Session.State, unmade_kind: String, gold: int) -> String:
	match state:
		Session.State.WON:
			return "The keep is yours.  %d gold.  Press Esc, then R, to play again." % gold
		Session.State.LOST:
			return (
				"The %s is gone, and the shell has no undo.  Press Esc, then R, to begin again."
				% unmade_kind
			)
	return ""


func _on_score_changed(score: int) -> void:
	_gold_label.text = "Gold %d" % score


func _on_progress_changed(progress: int, goal: int) -> void:
	var quest := Game.current_quest()
	if quest.is_empty():
		_quest_label.text = "Quests %d of %d" % [progress, goal]
		_goal_label.text = "" if goal == 0 else "Every quest is done."
	else:
		_quest_label.text = "%s  (%d of %d done)" % [quest["title"], progress, goal]
		_goal_label.text = quest["goal"]


func _on_health_changed(hp: int, max_hp: int) -> void:
	while _pips.get_child_count() > max_hp:
		var extra := _pips.get_child(_pips.get_child_count() - 1)
		_pips.remove_child(extra)
		extra.queue_free()
	while _pips.get_child_count() < max_hp:
		var pip := TextureRect.new()
		pip.custom_minimum_size = Vector2(20, 20)
		pip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pips.add_child(pip)
	for index in _pips.get_child_count():
		var pip: TextureRect = _pips.get_child(index)
		pip.texture = PIP_FULL if index < hp else PIP_EMPTY


func _on_state_changed(state: Session.State) -> void:
	_message_label.text = message_for(state, Game.unmade_kind, Game.score)
	# A reset clears the keep without a world_changed of its own.
	_on_world_changed()


func _on_world_changed() -> void:
	var node := Game.here()
	_room_label.text = "" if node == null else String(node.meta.get("title", node.name))
	_path_label.text = "" if node == null else Game.cwd()
	_on_progress_changed(Game.progress, Game.goal)
