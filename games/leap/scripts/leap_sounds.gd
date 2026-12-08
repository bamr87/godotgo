class_name LeapSounds
extends RefCounted
## Every sound effect in Leap, by name, and the one place that turns them into
## a framework [SoundBank].
##
## All of the game's audio goes through a bank made here. That gives each sound
## a little pitch variation and stops thirty coins in a frame playing thirty
## times, and it is also what keeps the smoke test green: a bank is silent in a
## headless run, where a bare audio player node still sounding at quit is
## reported by Godot as a leak.

const STREAMS: Dictionary[StringName, AudioStream] = {
	&"jump": preload("res://assets/audio/jump.wav"),
	&"wall_jump": preload("res://assets/audio/wall_jump.wav"),
	&"dash": preload("res://assets/audio/dash.wav"),
	&"land": preload("res://assets/audio/land.wav"),
	&"coin": preload("res://assets/audio/coin.wav"),
	&"gem": preload("res://assets/audio/gem.wav"),
	&"key": preload("res://assets/audio/key.wav"),
	&"door": preload("res://assets/audio/door.wav"),
	&"heart": preload("res://assets/audio/heart.wav"),
	&"hurt": preload("res://assets/audio/hurt.wav"),
	&"stomp": preload("res://assets/audio/stomp.wav"),
	&"spring": preload("res://assets/audio/spring.wav"),
	&"checkpoint": preload("res://assets/audio/checkpoint.wav"),
	&"crumble": preload("res://assets/audio/crumble.wav"),
	&"crystal": preload("res://assets/audio/crystal.wav"),
	&"win": preload("res://assets/audio/win.wav"),
	&"lose": preload("res://assets/audio/lose.wav"),
	&"select": preload("res://assets/audio/select.wav"),
}


## A bank holding every sound, ready to be added to the tree.
static func create_bank() -> SoundBank:
	var bank := SoundBank.new()
	bank.name = "Sounds"
	bank.voices = 10
	for sound: StringName in STREAMS:
		bank.add(sound, STREAMS[sound])
	return bank
