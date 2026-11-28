class_name Main
extends Node3D
## Shellkeep's root scene. It starts the round and wires the pieces to the
## [code]Game[/code] session: the room redraws when the filesystem changes, the
## hero is set down by the right door when the directory changes, and walking
## into a door types the [code]cd[/code] it stands for.
##
## There are two modes and one key between them. While the terminal has focus
## the player types and the world holds still; otherwise they walk. No rule
## lives here: everything this node does is reachable from a test.

const INTRO := """You wake on cold flagstones with a prompt blinking in front of you.

The keep answers to commands. Type one and press Enter.
Esc switches between typing and walking. Type hint if you are lost.
"""

const SOUNDS := {
	&"type": preload("res://assets/audio/type.wav"),
	&"error": preload("res://assets/audio/error.wav"),
	&"door": preload("res://assets/audio/door.wav"),
	&"torch": preload("res://assets/audio/torch.wav"),
	&"quest": preload("res://assets/audio/quest.wav"),
	&"hurt": preload("res://assets/audio/hurt.wav"),
	&"slay": preload("res://assets/audio/slay.wav"),
	&"win": preload("res://assets/audio/win.wav"),
}

var _players: Dictionary = {}
var _hp_seen := 0
var _view_tween: Tween

@onready var room: RoomView = $Room
@onready var player: Player = $Player
@onready var hud: HUD = $HUD
@onready var terminal: TerminalPanel = $Terminal
@onready var _flash: ColorRect = %Flash


func _ready() -> void:
	for sound: StringName in SOUNDS:
		var speaker := AudioStreamPlayer.new()
		speaker.stream = SOUNDS[sound]
		add_child(speaker)
		_players[sound] = speaker
	room.hero = player
	room.door_touched.connect(_on_door_touched)
	room.lit.connect(play_sound.bind(&"torch"))
	terminal.focus_changed.connect(_on_terminal_focus)
	terminal.line_run.connect(_on_line_run)
	Game.room_changed.connect(_on_room_changed)
	Game.world_changed.connect(room.refresh)
	Game.health_changed.connect(_on_health_changed)
	Game.quest_completed.connect(_on_quest_completed)
	Game.won.connect(_on_won)
	Game.begin()
	_hp_seen = Game.hp
	room.show_room(Game.cwd())
	arrive("", Game.cwd())
	player.view_shift = view_shift_for(false)
	terminal.print_banner(INTRO)
	terminal.focus()


func _physics_process(_delta: float) -> void:
	hud.set_focus_text(room.describe_focus(player.eye_position(), player.look_direction()))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"terminal") or event.is_action_pressed(&"ui_cancel"):
		terminal.focus()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"restart") and Game.is_over():
		restart()
	elif is_click(event):
		terminal.blur()
		player.set_mouse_captured(true)


## Sets the hero down in the room for [param to], having come from
## [param from]: just inside the way back when they went deeper, in front of
## the door they came out of when they went up, and mid-room otherwise.
func arrive(from: String, to: String) -> void:
	var spot := RoomLayout.centre_arrival()
	if not from.is_empty() and from != to and Vfs.dirname(to) == from:
		spot = RoomLayout.arrival(RoomLayout.exit_slot())
	elif from != to and Vfs.dirname(from) == to:
		var slot := room.door_slot(Vfs.basename(from))
		if not slot.is_empty():
			spot = RoomLayout.arrival(slot)
	player.place(spot["position"], spot["facing"])


## True for a press of a real mouse button. The wheel arrives as button
## presses too, and scrolling must not throw the player out of the prompt.
static func is_click(event: InputEvent) -> bool:
	var button := event as InputEventMouseButton
	var buttons := [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]
	return button != null and button.pressed and button.button_index in buttons


## The command that walking into the door called [param door_name] stands for.
static func door_command(door_name: String) -> String:
	var plain := RegEx.create_from_string("^[A-Za-z0-9._-]+$")
	return "cd %s" % door_name if plain.search(door_name) != null else "cd '%s'" % door_name


## Plays one of [constant SOUNDS].
func play_sound(sound: StringName) -> void:
	var speaker: AudioStreamPlayer = _players.get(sound)
	if speaker != null:
		speaker.play()


## Resets the round and reloads the scene. Outside the tree's current scene
## (tests, tools) only the reset happens.
func restart() -> void:
	Game.reset()
	if get_tree().current_scene == null:
		push_warning("Main.restart: no current scene to reload")
		return
	var err := get_tree().reload_current_scene()
	if err != OK:
		push_warning("Main.restart: reload_current_scene failed (%s)" % error_string(err))


func _flash_screen(color: Color, seconds: float) -> void:
	_flash.color = color
	var clear := Color(color, 0.0)
	create_tween().tween_property(_flash, "color", clear, seconds)


func _on_door_touched(door_name: String, state: StringName) -> void:
	if Game.shell != null and Game.shell.awaiting_password():
		# A door is not a password: drop the question rather than answer it.
		terminal.interrupt()
	if state == RoomView.DOOR_SEALED:
		terminal.narrate(
			(
				"The door is sealed. A door opens the first time you cd through it:  %s"
				% door_command(door_name)
			)
		)
	else:
		terminal.submit(door_command(door_name))


func _on_terminal_focus(focused: bool) -> void:
	player.controls_enabled = not focused
	room.frozen = focused
	hud.set_typing(focused)
	player.set_mouse_captured(not focused)
	# Keep what the hero is looking at in the middle of the screen the terminal
	# leaves uncovered.
	if _view_tween != null:
		_view_tween.kill()
	_view_tween = create_tween()
	_view_tween.tween_property(player, "view_shift", view_shift_for(focused), 0.15)


## How far up the view is shifted so its centre sits mid-way down the part of
## the screen above the terminal: see [member Player.view_shift].
static func view_shift_for(typing: bool) -> float:
	var top := TerminalPanel.EXPANDED_TOP if typing else TerminalPanel.COMPACT_TOP
	return 0.5 - top * 0.5


func _on_line_run(_line: String, result: ShellResult) -> void:
	var slain := false
	for event in result.events:
		slain = slain or not (event.get("killed", []) as Array).is_empty()
	if slain:
		play_sound(&"slay")
	elif result.code != 0:
		play_sound(&"error")
	else:
		play_sound(&"type")


func _on_room_changed(from: String, to: String) -> void:
	room.show_room(to)
	arrive(from, to)
	play_sound(&"door")
	_flash_screen(Color(0, 0, 0, 0.7), 0.3)


func _on_health_changed(hp: int, _max_hp: int) -> void:
	if hp < _hp_seen:
		play_sound(&"hurt")
		_flash_screen(Color(0.8, 0.05, 0.05, 0.4), 0.35)
	_hp_seen = hp


func _on_quest_completed(_quest: Dictionary) -> void:
	play_sound(&"quest")


func _on_won(_result: Dictionary) -> void:
	play_sound(&"win")
