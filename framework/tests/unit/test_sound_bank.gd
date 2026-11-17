extends GodotGoTest
## Named sound effects: polyphony, the retrigger limit, and counts a headless
## test can assert on.

var _bank: SoundBank


func before_each() -> void:
	_bank = SoundBank.new()
	_bank.voices = 3
	_bank.min_interval = 0.0
	# These tests are about the voices, so they opt out of the headless default.
	_bank.silent = false
	add_node(_bank)
	_bank.add(&"coin", _tone())
	_bank.add(&"hurt", _tone())


func after_each() -> void:
	await free_node(_bank)


func test_a_registered_sound_plays_and_is_counted() -> void:
	var heard := record(_bank.played)
	assert_true(_bank.has(&"coin"))
	assert_true(_bank.play(&"coin"))
	assert_true(_bank.play(&"coin"))
	assert_true(_bank.play(&"hurt"))
	assert_eq(_bank.play_count(&"coin"), 2)
	assert_eq(_bank.play_count(&"hurt"), 1)
	assert_eq(_bank.total_plays(), 3)
	assert_eq(heard.size(), 3)
	assert_eq(heard[2][0], &"hurt")


func test_an_unknown_sound_is_reported_and_not_counted() -> void:
	assert_false(_bank.has(&"nope"))
	assert_false(_bank.play(&"nope"))
	assert_eq(_bank.play_count(&"nope"), 0)
	assert_eq(_bank.total_plays(), 0)


func test_sound_names_are_listed_alphabetically() -> void:
	_bank.add(&"alarm", _tone())
	assert_eq(_bank.sounds(), [&"alarm", &"coin", &"hurt"] as Array[StringName])


func test_a_muted_bank_refuses_and_does_not_count() -> void:
	_bank.muted = true
	assert_false(_bank.play(&"coin"))
	assert_eq(_bank.play_count(&"coin"), 0)
	_bank.muted = false
	assert_true(_bank.play(&"coin"))


func test_the_same_sound_cannot_restart_inside_the_interval() -> void:
	_bank.min_interval = 0.5
	assert_true(_bank.play(&"coin"))
	assert_false(_bank.play(&"coin"), "thirty coins in one frame should sound like one")
	assert_true(_bank.play(&"hurt"), "the limit is per sound, not for the whole bank")
	assert_eq(_bank.play_count(&"coin"), 1)


func test_reset_counts_also_clears_the_interval() -> void:
	_bank.min_interval = 0.5
	_bank.play(&"coin")
	_bank.reset_counts()
	assert_eq(_bank.total_plays(), 0)
	assert_true(_bank.play(&"coin"), "a new round is not throttled by the last one")


func test_it_creates_exactly_the_configured_voices() -> void:
	assert_eq(_bank.get_child_count(), 3)
	for i in 10:
		_bank.play(&"coin")
	assert_eq(_bank.get_child_count(), 3, "more plays than voices must not allocate")
	assert_eq(_bank.play_count(&"coin"), 10, "and every one of them is still counted")
	for child in _bank.get_children():
		assert_is(child, AudioStreamPlayer)
		assert_eq((child as AudioStreamPlayer).bus, &"Master")


func test_a_headless_bank_is_silent_by_default() -> void:
	var fresh := SoundBank.new()
	assert_eq(fresh.silent, is_headless(), "no display, no voices: see the class comment")
	fresh.free()


func test_a_silent_bank_counts_every_sound_and_starts_no_voice() -> void:
	var heard := record(_bank.played)
	_bank.silent = true
	assert_true(_bank.play(&"coin"))
	assert_true(_bank.play(&"hurt"))
	assert_eq(_bank.play_count(&"coin"), 1)
	assert_eq(_bank.total_plays(), 2)
	assert_eq(heard.size(), 2)
	for child in _bank.get_children():
		assert_false(
			(child as AudioStreamPlayer).playing, "a silent bank must leave nothing playing"
		)


func test_a_busy_voice_is_never_cut_short() -> void:
	var single := SoundBank.new()
	single.voices = 1
	single.min_interval = 0.0
	single.silent = false
	add_node(single)
	var long_sound := _tone(8000)
	single.add(&"long", long_sound)
	single.add(&"other", _tone())
	assert_true(single.play(&"long"))
	var voice := single.get_child(0) as AudioStreamPlayer
	assert_true(voice.playing)
	assert_true(single.play(&"other"), "still accepted, so counts stay deterministic")
	assert_eq(single.play_count(&"other"), 1)
	assert_eq(voice.stream, long_sound, "the sound already playing was left alone")
	await free_node(single)


func test_pitch_variation_stays_inside_its_range() -> void:
	for i in 12:
		_bank.play(&"coin", 0.2)
		for child in _bank.get_children():
			var pitch := (child as AudioStreamPlayer).pitch_scale
			assert_true(pitch >= 0.8 - 0.0001 and pitch <= 1.2 + 0.0001, "pitch %f" % pitch)


func test_an_explicit_pitch_is_the_centre_the_variation_spreads_around() -> void:
	_bank.play(&"coin", 0.0, 0.0, 1.5)
	assert_almost_eq((_bank.get_child(0) as AudioStreamPlayer).pitch_scale, 1.5)
	_bank.play(&"hurt", 0.1, 0.0, 2.0)
	var varied := (_bank.get_child(1) as AudioStreamPlayer).pitch_scale
	assert_true(varied >= 1.9 - 0.0001 and varied <= 2.1 + 0.0001, "pitch %f" % varied)
	_bank.play(&"coin", 0.0, 0.0, -3.0)
	for child in _bank.get_children():
		assert_true((child as AudioStreamPlayer).pitch_scale > 0.0, "a pitch must stay playable")


func test_per_sound_volume_is_added_to_the_requested_level() -> void:
	_bank.add(&"quiet", _tone(), -6.0)
	_bank.play(&"quiet", 0.0, -3.0)
	var levels: Array[float] = []
	for child in _bank.get_children():
		var player := child as AudioStreamPlayer
		if player.stream == _bank.streams[&"quiet"]:
			levels.append(player.volume_db)
	assert_eq(levels.size(), 1)
	assert_almost_eq(levels[0], -9.0)


func test_a_bank_outside_the_tree_still_counts() -> void:
	var loose := SoundBank.new()
	loose.min_interval = 0.0
	loose.add(&"coin", _tone())
	assert_true(loose.play(&"coin"))
	assert_eq(loose.play_count(&"coin"), 1)
	assert_eq(loose.get_child_count(), 0)
	loose.free()


func test_a_null_stream_is_refused() -> void:
	_bank.add(&"empty", null)
	assert_false(_bank.has(&"empty"))


func test_streams_exported_on_the_node_are_playable_without_add() -> void:
	var preset := SoundBank.new()
	preset.min_interval = 0.0
	preset.silent = false
	preset.streams = {&"jump": _tone()} as Dictionary[StringName, AudioStream]
	add_node(preset)
	assert_true(preset.play(&"jump"))
	assert_eq(preset.sounds(), [&"jump"] as Array[StringName])
	await free_node(preset)


## A silent clip, a tenth of a second long unless told otherwise.
func _tone(samples: int = 800) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(samples)
	stream.data = data
	return stream
