class_name Shake
extends RefCounted
## Trauma-based screen shake: hits add trauma, trauma decays on its own, and the
## offset is smooth noise scaled by trauma squared.
##
## Squaring is what makes it feel right. A small knock barely moves the camera
## and a large one throws it, where a linear shake makes every hit feel alike.
## The noise is a function of time and a seed rather than a fresh random number
## per frame, so the camera travels instead of teleporting, and the same seed
## shakes the same way every run, which keeps it assertable.
##
## It holds no node. Apply the result to whatever should move:
##
## [codeblock]
## var shake := Shake.new()
## shake.add(0.5)                      # something exploded
## # in _process:
## shake.update(delta)
## camera.offset = shake.offset()
## camera.rotation = shake.roll()
## [/codeblock]
##
## In 3D, feed the same two values to [member Camera3D.h_offset],
## [member Camera3D.v_offset] and the camera's roll, with a [member max_offset]
## in metres.

## Offset at full trauma, per axis. Pixels for a 2D camera.
var max_offset := Vector2(14.0, 10.0)
## Roll at full trauma, in radians.
var max_roll := 0.04
## Trauma lost per second. At the default a full shake is gone in under a second.
var decay := 1.4
## How quickly the noise moves, in lattice points per second. Higher is a
## buzzier shake, lower a slower sway.
var frequency := 26.0
## The current trauma, from 0.0 (still) to 1.0. Assigning it directly is
## allowed; [method add] is the usual way in and clamps for you.
var trauma := 0.0

var _time := 0.0
var _seed := 0


func _init(noise_seed: int = 0) -> void:
	_seed = noise_seed


## Adds [param amount] trauma, capped at 1.0. Roughly: 0.2 for a tap, 0.5 for a
## hit, 0.9 for the thing the whole screen should feel. Negative amounts are
## ignored so a caller cannot calm a shake by accident.
func add(amount: float) -> void:
	if amount <= 0.0:
		return
	trauma = minf(trauma + amount, 1.0)


## Decays the trauma and moves the noise on. Call once per frame.
func update(delta: float) -> void:
	if delta <= 0.0:
		return
	_time += delta
	trauma = maxf(trauma - decay * delta, 0.0)


## True while there is any shake left to apply.
func is_active() -> bool:
	return trauma > 0.0


## The trauma squared: the factor every output is scaled by.
func strength() -> float:
	return trauma * trauma


## The positional offset for this frame, within [member max_offset] on each
## axis. Exactly zero once the trauma has decayed.
func offset() -> Vector2:
	if trauma <= 0.0:
		return Vector2.ZERO
	var amount := strength()
	var at := _time * frequency
	return Vector2(max_offset.x * amount * _noise(at, 0), max_offset.y * amount * _noise(at, 1))


## The roll for this frame in radians, within [member max_roll].
func roll() -> float:
	if trauma <= 0.0:
		return 0.0
	return max_roll * strength() * _noise(_time * frequency, 2)


## Ends the shake at once, for a scene change or a pause menu.
func stop() -> void:
	trauma = 0.0


# Smooth one-dimensional value noise in [-1, 1]. Each channel is an independent
# stream, so the two axes and the roll never move in lockstep.
func _noise(at: float, channel: int) -> float:
	var cell := floori(at)
	var t := at - float(cell)
	var eased := t * t * (3.0 - 2.0 * t)
	return lerpf(_lattice(cell, channel), _lattice(cell + 1, channel), eased)


func _lattice(cell: int, channel: int) -> float:
	var n := (cell * 374761393 + channel * 668265263 + _seed * 362437) & 0x7FFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7FFFFFFF
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 32767.5 - 1.0
