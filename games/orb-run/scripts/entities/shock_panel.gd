class_name ShockPanel
extends Area3D
## A floor panel that goes live on a cycle: safe, then a warning flicker, then
## live, then safe again.
##
## The cycle is a pure function of time ([method state_at]), so neighbouring
## panels can be offset into a rhythm the player learns, and a test can assert
## the whole cycle without waiting for it.
##
## Physics: layer 5 (hazards), mask 2 (player).

## Emitted when the panel is live and the player is standing on it.
signal hit(kind: StringName)

enum State { SAFE, WARNING, LIVE }

## Seconds of a full cycle.
const PERIOD := 3.2
## Seconds of warning before the panel goes live.
const WARNING_TIME := 0.7
## Seconds the panel stays live.
const LIVE_TIME := 0.9

## Seconds into the cycle this panel starts at.
var phase := 0.0
## The beam shader material; each panel gets its own so it can dim alone.
var material: ShaderMaterial

var _time := 0.0
var _state := State.SAFE


func _ready() -> void:
	Parts.watch_player(self, Parts.LAYER_HAZARDS)
	var size := SectorDef.CELL * 0.86
	add_child(Parts.box_shape(Vector3(size, 0.5, size), Vector3(0.0, 0.25, 0.0)))
	add_child(Parts.plate(Vector2(size, size), material, Vector3(0.0, 0.025, 0.0)))
	_time = phase
	_show(state_at(_time))


func _physics_process(delta: float) -> void:
	_time += delta
	var state := state_at(_time)
	if state != _state:
		_show(state)
	if state == State.LIVE:
		for body in get_overlapping_bodies():
			if body is Player:
				hit.emit(Game.HIT_SHOCK)
				break


## What the panel is doing [param seconds] into its cycle: live for the last
## [constant LIVE_TIME], warning for [constant WARNING_TIME] before that.
static func state_at(seconds: float) -> State:
	var at := fposmod(seconds, PERIOD)
	if at >= PERIOD - LIVE_TIME:
		return State.LIVE
	if at >= PERIOD - LIVE_TIME - WARNING_TIME:
		return State.WARNING
	return State.SAFE


## The panel's state right now.
func state() -> State:
	return _state


func _show(state: State) -> void:
	_state = state
	if material == null:
		return
	var level := 0.0
	if state == State.LIVE:
		level = 1.0
	elif state == State.WARNING:
		level = 0.35
	material.set_shader_parameter(&"level", level)
