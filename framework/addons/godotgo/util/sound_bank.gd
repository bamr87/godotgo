class_name SoundBank
extends Node
## Named sound effects played on a small set of shared voices.
##
## A scene with one [AudioStreamPlayer] per sound cuts a sound off every time it
## retriggers, and thirty pickups collected in one frame play thirty times as
## loud. A bank fixes both: sounds overlap across [member voices] players, and
## the same sound cannot restart inside [member min_interval].
##
## A voice that is still sounding is never cut short. When every voice is busy
## the new sound is simply not heard, which with short effects is inaudible,
## where restarting a voice is not: Godot retires a stopped playback on the
## audio thread a few frames later, and one stopped in the last moments before
## the game quits is reported as a leak at exit.
##
## [codeblock]
## bank.add(&"coin", preload("res://assets/audio/coin.wav"))
## bank.play(&"coin", 0.08)        # a little pitch variation each time
## bank.play(&"pop", 0.0, 0.0, 1.0 + 0.12 * chain)   # higher with every link
## [/codeblock]
##
## It also counts. [method play_count] says how often a sound was started, so a
## headless test can assert "the hurt sound played once" without a sound card.
##
## In a headless run the bank is [member silent]: it accepts and counts every
## sound and starts none. That is not a convenience. Godot reports any sound
## still playing when a headless run quits as leaked objects, so a game that
## makes a noise in its first second would fail [code]tools/smoke.sh[/code],
## which treats every warning as a failure. Route a game's effects through a
## bank and that cannot happen.

## Emitted each time [method play] accepts a sound.
signal played(sound: StringName)

## How many sounds can overlap. A sound asked for while all are busy is counted
## but not heard.
@export_range(1, 32, 1) var voices := 8
## Audio bus every voice plays on.
@export var bus: StringName = &"Master"
## Seconds before the same sound may start again. 0 disables the limit. This is
## real time, not game time: a test that asks for the same sound twice in a row
## gets it once, so set this to 0 there or wait the interval out.
@export_range(0.0, 1.0, 0.005) var min_interval := 0.03
## Sounds available from the start, by name. [method add] registers more.
@export var streams: Dictionary[StringName, AudioStream] = {}

## While true every [method play] is refused. Counts do not advance. This is
## the player's "sound off" switch.
var muted := false
## While true sounds are accepted and counted but no voice is started. Defaults
## to true when there is no display, which is how CI, the test runner and
## [code]tools/smoke.sh[/code] run; set it to false to exercise real voices.
var silent := DisplayServer.get_name() == "headless"

var _volumes: Dictionary[StringName, float] = {}
var _counts: Dictionary[StringName, int] = {}
var _last_played_msec: Dictionary[StringName, int] = {}
var _players: Array[AudioStreamPlayer] = []
var _rng := Rng.new(0)


func _ready() -> void:
	_ensure_players()


## Registers [param stream] under [param sound], replacing any earlier one.
## [param volume_db] is that sound's own level, added to whatever
## [method play] is asked for.
func add(sound: StringName, stream: AudioStream, volume_db: float = 0.0) -> void:
	if stream == null:
		push_error("SoundBank: no stream given for %s" % sound)
		return
	streams[sound] = stream
	_volumes[sound] = volume_db


## True when [param sound] has been registered.
func has(sound: StringName) -> bool:
	return streams.has(sound)


## Registered sound names, in alphabetical order.
func sounds() -> Array[StringName]:
	var names: Array[StringName] = []
	names.assign(streams.keys())
	names.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return names


## Starts [param sound]. [param pitch_variation] of 0.1 picks a pitch between
## 0.9 and 1.1, which is what stops a repeated effect sounding like a machine.
## [param pitch] is the pitch that variation is spread around: step it up along
## a combo (1.0, 1.12, 1.26, a semitone or two each time) and one sound file
## becomes the rising run that tells a player a chain is building.
## Returns false, and plays nothing, when the bank is muted, the name is
## unknown, or the same sound started less than [member min_interval] ago.
## A sound accepted while every voice is busy, or while the bank is
## [member silent], still returns true and is still counted, so what a test
## asserts does not depend on how long a sound lasts or where it runs.
func play(
	sound: StringName, pitch_variation: float = 0.0, volume_db: float = 0.0, pitch: float = 1.0
) -> bool:
	if muted:
		return false
	if not streams.has(sound):
		push_error("SoundBank: unknown sound %s" % sound)
		return false
	var now := Time.get_ticks_msec()
	if min_interval > 0.0 and _last_played_msec.has(sound):
		if float(now - _last_played_msec[sound]) < min_interval * 1000.0:
			return false
	_last_played_msec[sound] = now
	_counts[sound] = play_count(sound) + 1
	var player: AudioStreamPlayer = null if silent else _take_voice()
	if player != null:
		player.stream = streams[sound]
		player.volume_db = float(_volumes.get(sound, 0.0)) + volume_db
		var spread := absf(pitch_variation)
		player.pitch_scale = maxf(pitch + _rng.randf_range(-spread, spread), 0.05)
		player.play()
	played.emit(sound)
	return true


## How many times [param sound] has been accepted by [method play] since the
## bank was created or [method reset_counts] was called.
func play_count(sound: StringName) -> int:
	return int(_counts.get(sound, 0))


## Every sound started so far, summed.
func total_plays() -> int:
	var total := 0
	for count: int in _counts.values():
		total += count
	return total


## Forgets the counts and the per-sound timers, so a test starts from zero and
## a new round is not throttled by the last one.
func reset_counts() -> void:
	_counts.clear()
	_last_played_msec.clear()


## Silences every voice at once.
func stop_all() -> void:
	for player in _players:
		player.stop()


# Voices are children, so they need the bank in the tree. Outside it (a rule
# test that never adds the node) a play still counts and still reports true.
func _ensure_players() -> void:
	if not is_inside_tree():
		return
	while _players.size() < voices:
		var player := AudioStreamPlayer.new()
		player.bus = bus
		add_child(player)
		_players.append(player)


func _take_voice() -> AudioStreamPlayer:
	_ensure_players()
	if _players.is_empty():
		return null
	for player in _players:
		if not player.playing:
			return player
	return null
