class_name Monster
extends Node3D
## A process given a body. It wakes a moment after the hero arrives, chases
## them, bites on contact and backs off before coming again. It cannot be
## fought with feet: only [code]kill[/code] ends it.
##
## Behaviour is a framework [StateMachine] with three states - [code]idle[/code],
## [code]chase[/code] and [code]recoil[/code] - and movement is plain arithmetic
## inside the room's walls, so a monster needs no physics body. While
## [member frozen] is set (the player is typing) it does not move at all.

## Emitted when the monster lands a blow.
signal bit(damage: int)

## How each kind looks: body colour, eye colour, body size, and how high it floats.
const KINDS := {
	"rat":
	{"body": Color(0.42, 0.31, 0.22), "eyes": Color(1.0, 0.25, 0.2), "size": 0.7, "hover": 0.0},
	"moth":
	{"body": Color(0.8, 0.78, 0.66), "eyes": Color(1.0, 0.85, 0.4), "size": 0.7, "hover": 1.5},
	"lich":
	{"body": Color(0.15, 0.19, 0.24), "eyes": Color(0.4, 0.95, 1.0), "size": 2.2, "hover": 0.0},
}
## Distance at which a monster bites.
const REACH := 1.0
## Seconds a monster waits after the hero enters before it moves.
const WAKE_TIME := 1.4
## Seconds a monster backs off after biting.
const RECOIL_TIME := 1.2
## How close to the walls a monster may go.
const WALL_MARGIN := 0.7

var pid := 0
var proc_name := ""
var kind := "rat"
var damage := 1
var speed := 2.0
## True while the world holds still: the player is at the prompt.
var frozen := false
## What the monster hunts.
var target: Node3D

var _fsm := StateMachine.new()
var _label: Label3D
var _hover := 0.0
var _age := 0.0


## Takes on the identity of [param proc], a [ProcTable] entry, and builds a body.
func setup(proc: Dictionary) -> void:
	var meta: Dictionary = proc["meta"]
	pid = proc["pid"]
	proc_name = proc["name"]
	kind = String(meta.get("kind", "rat"))
	if not KINDS.has(kind):
		kind = "rat"
	damage = int(meta.get("damage", "1"))
	speed = float(meta.get("speed", "2.0"))
	name = "Monster%d" % pid
	_build_body()
	_fsm.add_state(&"idle", _update_idle)
	_fsm.add_state(&"chase", _update_chase)
	_fsm.add_state(&"recoil", _update_recoil)
	_fsm.start(&"idle")


func _physics_process(delta: float) -> void:
	step(delta)


## Advances the monster by [param delta] seconds. Called every physics frame;
## call it directly in tests to step time deterministically.
func step(delta: float) -> void:
	if frozen or not Game.is_playing():
		return
	_age += delta
	_fsm.update(delta)
	position = RoomLayout.clamp_inside(position, WALL_MARGIN)
	position.y = _hover + (0.12 * sin(_age * 3.0) if _hover > 0.0 else 0.0)


## The state the monster is in: [code]idle[/code], [code]chase[/code] or [code]recoil[/code].
func state() -> StringName:
	return _fsm.current


## Shows the PID above the monster once [code]ps[/code] has listed it.
func set_spotted(spotted: bool) -> void:
	_label.text = "%s [%d]" % [proc_name, pid] if spotted else ""


## The text floating above the monster: empty until it has been spotted.
func label_text() -> String:
	return _label.text


## Shrinks the monster away and frees it.
func die() -> void:
	frozen = true
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.35)
	tween.tween_callback(queue_free)


func _update_idle(_delta: float) -> void:
	if _fsm.time_in_state >= WAKE_TIME and is_instance_valid(target):
		_fsm.transition_to(&"chase")


func _update_chase(delta: float) -> void:
	if not is_instance_valid(target):
		_fsm.transition_to(&"idle")
		return
	var offset := _offset_to_target()
	if offset.length() <= REACH:
		Game.hurt(damage, proc_name)
		bit.emit(damage)
		_fsm.transition_to(&"recoil")
		return
	_move(offset.normalized(), speed, delta)


func _update_recoil(delta: float) -> void:
	if _fsm.time_in_state >= RECOIL_TIME or not is_instance_valid(target):
		_fsm.transition_to(&"chase")
		return
	_move(-_offset_to_target().normalized(), speed * 1.3, delta)


## The flat vector from the monster to its target.
func _offset_to_target() -> Vector3:
	var offset := target.global_position - global_position
	offset.y = 0.0
	return offset


func _move(direction: Vector3, pace: float, delta: float) -> void:
	if direction.is_zero_approx():
		return
	position += direction * pace * delta
	rotation.y = atan2(direction.x, direction.z)


func _build_body() -> void:
	var look: Dictionary = KINDS[kind]
	var size: float = look["size"]
	_hover = look["hover"]
	var hide := Props.material(look["body"])
	var eyes := Props.material(look["eyes"], 3.0)
	var eye_height := size * 0.55
	var eye_forward := size * 0.42
	match kind:
		"moth":
			var wing := PrismMesh.new()
			wing.size = Vector3(size, size * 0.7, 0.04)
			Props.part(self, wing, hide, Vector3(size * 0.45, 0, 0), Vector3(0, 0, -100))
			Props.part(self, wing, hide, Vector3(-size * 0.45, 0, 0), Vector3(0, 0, 100))
			Props.part(
				self, Props.cylinder(0.05, size * 0.6), hide, Vector3.ZERO, Vector3(90, 0, 0)
			)
			eye_height = 0.02
			eye_forward = size * 0.32
		"lich":
			Props.part(
				self, Props.cylinder(0.5, size * 0.75, 0.22), hide, Vector3(0, size * 0.375, 0)
			)
			Props.part(self, Props.sphere(0.24), hide, Vector3(0, size * 0.84, 0))
			Props.part(
				self,
				Props.cylinder(0.2, 0.1),
				Props.material(Props.GOLD, 1.2),
				Vector3(0, size * 0.97, 0)
			)
			eye_height = size * 0.86
			eye_forward = 0.2
		_:
			var body := Props.cylinder(size * 0.34, size * 1.1, size * 0.2)
			Props.part(self, body, hide, Vector3(0, size * 0.36, 0), Vector3(90, 0, 0))
			Props.part(self, Props.sphere(size * 0.3), hide, Vector3(0, size * 0.42, size * 0.5))
			eye_forward = size * 0.74
	for side: float in [-1.0, 1.0]:
		var eye := Vector3(side * maxf(size * 0.12, 0.08), eye_height, eye_forward)
		Props.part(self, Props.sphere(maxf(size * 0.06, 0.04)), eyes, eye)
	_label = Props.label("", Props.LABEL_MONSTER, maxf(size, 0.6) + 0.45)
	add_child(_label)
