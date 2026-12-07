extends GodotGoTest
## The session rules, played through [method Game.run_line] with no scene: the
## shipped keep is won by typing the walkthrough, each quest falls to the
## command it teaches, and the keep's four programs cannot be cheated.

## The walkthrough is the port kit's, so the game, the transcript and a port
## all answer to the same one.
const WALKTHROUGH := PortKit.WALKTHROUGH


func before_each() -> void:
	Game.reset()
	Game.begin()


func after_each() -> void:
	Game.reset()


func _play(lines: PackedStringArray) -> ShellResult:
	var result: ShellResult
	for line in lines:
		result = Game.run_line(line)
	return result


## Plays the walkthrough up to, but not including, the first line equal to [param stop].
func _play_until(stop: String) -> void:
	for line in WALKTHROUGH:
		if line == stop:
			return
		Game.run_line(line)


func test_begin_starts_a_round_in_the_gate_hall() -> void:
	assert_true(Game.is_playing())
	assert_eq(Game.cwd(), "/keep")
	assert_eq(Game.goal, QuestLog.QUESTS.size())
	assert_eq(Game.progress, 0)
	assert_eq(Game.hp, Game.START_HP)
	assert_eq(Game.current_quest()["id"], &"whereami")
	assert_true(Game.here().visited)


func test_the_walkthrough_wins_the_keep() -> void:
	var won := record(Game.won)
	var objective := record(Game.objective_reached)
	var result := _play(WALKTHROUGH)
	assert_eq(Game.state, Session.State.WON)
	assert_eq(won.size(), 1)
	assert_eq(objective.size(), 1)
	assert_eq(Game.progress, Game.goal, "every quest is done by the walkthrough")
	assert_true(Game.current_quest().is_empty())
	assert_true(result.out.contains("You lift the crown"))
	assert_true(result.notes.contains("Quest complete: The crown"))
	var gold := 15 * Game.QUEST_GOLD + 50 + 30 + 10 + 100 + 250
	assert_eq(Game.score, gold, "quests, chest, lectern, rat, lich and crown")
	assert_eq(won[0][0]["commands"], WALKTHROUGH.size() - 1, "the password is not a command")


func test_each_quest_falls_to_the_command_that_teaches_it() -> void:
	var expected := {
		"pwd": &"whereami",
		"ls": &"look",
		"cat scroll": &"read",
		"cd cellar": &"descend",
		"ls -a": &"unseen",
		"./coins": &"loot",
		"kill 1207": &"vermin",
		"./potion": &"brew",
		"grep Warden tome": &"word",
		"./lectern 9": &"count",
		"find . -name sigil": &"seek",
		"mv ./north/lower/.gap/sigil ~": &"carry",
		"cd crypt": &"unseal",
		"sudo kill -9 666": &"unmake",
		"./crown": &"crown",
	}
	var done := record(Game.quest_completed)
	for line in WALKTHROUGH:
		var before := done.size()
		Game.run_line(line)
		var fresh := done.slice(before)
		if expected.has(line):
			assert_eq(fresh.size(), 1, line)
			if fresh.size() == 1:
				assert_eq(fresh[0][0]["id"], expected[line], line)
		else:
			assert_eq(fresh.size(), 0, line)


func test_quest_news_is_printed_under_the_command() -> void:
	var result := Game.run_line("pwd")
	assert_eq(result.out, "/keep")
	assert_true(result.notes.contains("Quest complete: Find your bearings (+10 gold)"))
	assert_true(result.notes.contains("Next: The room is dark."))
	assert_eq(Game.score, Game.QUEST_GOLD)
	assert_eq(Game.progress, 1)


func test_a_player_who_skips_ahead_is_led_on_from_there_and_back_at_the_end() -> void:
	var result := Game.run_line("cd cellar")
	assert_true(Game.quests.is_done(&"descend"))
	assert_false(Game.quests.is_done(&"whereami"))
	assert_eq(Game.current_quest()["id"], &"unseen", "the quest after the one just done")
	assert_true(result.notes.contains("Next: Something in the cellar is hidden."))
	assert_true(Game.hint().contains("ls -a"))
	for id in Game.quests.open_ids():
		if not id in [&"whereami", &"look"]:
			Game.quests.complete(id)
	assert_eq(Game.current_quest()["id"], &"whereami", "what was skipped comes round again")


func test_a_failed_command_completes_nothing() -> void:
	Game.run_line("ls nowhere")
	Game.run_line("cat nothing")
	assert_eq(Game.progress, 0)


func test_reading_any_scroll_counts_but_other_files_do_not() -> void:
	Game.run_line("cat cellar/barrel")
	assert_false(Game.quests.is_done(&"read"))
	Game.run_line("head -n 1 cellar/scroll")
	assert_true(Game.quests.is_done(&"read"))


func test_the_chest_pays_once() -> void:
	_play(["cd cellar/.alcove", "./coins"])
	var gold := Game.score
	var again := Game.run_line("./coins")
	assert_true(again.out.contains("empty"))
	assert_eq(Game.score, gold)


func test_the_potion_needs_chmod_then_raises_health_once() -> void:
	Game.hurt(3)
	_play(["cd armoury"])
	assert_eq(Game.run_line("./potion").code, 126)
	assert_eq(Game.max_hp, Game.START_HP)
	_play(["chmod +x potion", "./potion"])
	assert_eq(Game.max_hp, Game.START_HP + Game.POTION_BONUS)
	assert_eq(Game.hp, Game.max_hp, "it heals as well")
	Game.run_line("./potion")
	assert_eq(Game.max_hp, Game.START_HP + Game.POTION_BONUS)


func test_the_shield_is_roots_and_cannot_be_chmodded() -> void:
	var result := _play(["cd armoury", "chmod +x shield"])
	assert_true(result.err.contains("Operation not permitted"))


func test_the_lectern_wants_the_number_of_different_names() -> void:
	_play(["cd library"])
	assert_eq(Game.lectern_answer(), 9)
	assert_eq(Game.run_line("sort roster | uniq | wc -l").out, "9")
	assert_true(Game.run_line("./lectern").out.contains("How many different wardens"))
	assert_eq(Game.run_line("cd stacks").err, "bash: cd: stacks: Permission denied")
	var wrong := Game.run_line("./lectern 36")
	assert_eq(wrong.code, 1)
	assert_true(wrong.notes.contains("sort roster | uniq | wc -l"))
	assert_eq(Game.run_line("./lectern many").code, 1)
	assert_false(Game.has_used("lectern"))
	var right := Game.run_line("./lectern 9")
	assert_true(right.out.contains("slide back"))
	assert_eq(Game.run_line("cd stacks").code, 0)


func test_the_word_is_learned_by_grep_and_buried_too_deep_for_head_or_tail() -> void:
	_play(["cd library"])
	assert_eq(Game.run_line("grep -c Warden tome").out, "2")
	assert_false(Game.quests.is_done(&"word"), "counting the lines does not show the word")
	assert_false(Game.run_line("head -n 40 tome").out.contains("emberglass"))
	assert_false(Game.run_line("tail -n 40 tome").out.contains("emberglass"))
	assert_true(Game.run_line("grep -i warden tome").out.contains("emberglass"))
	assert_true(Game.quests.is_done(&"word"))
	assert_true(Game.run_line("wc -l tome").out.begins_with("262 "))


func test_the_crypt_stays_shut_without_the_word() -> void:
	assert_eq(Game.run_line("cd crypt").err, "bash: cd: crypt: Permission denied")
	assert_true(Game.run_line("chmod 755 crypt").err.contains("Operation not permitted"))
	Game.run_line("sudo chmod 755 crypt")
	assert_true(Game.run_line("opensesame").err.contains("incorrect password"))
	assert_eq(Game.run_line("cd crypt").code, 1)


func test_plus_x_alone_opens_the_crypt_but_leaves_it_dark() -> void:
	_play(["sudo chmod +x crypt", "emberglass", "cd crypt"])
	assert_eq(Game.cwd(), Game.CRYPT)
	assert_true(
		Game.run_line("ls").err.contains("Permission denied"), "entering needs x, listing needs r"
	)
	assert_false(Game.here().listed)
	Game.run_line("sudo chmod +r .")
	assert_eq(Game.run_line("ls").code, 0)


func test_the_lich_refuses_the_hero_and_ignores_a_polite_root() -> void:
	_play_until("ps")
	_play(["cd /keep", "sudo chmod 755 crypt", "emberglass", "cd crypt"])
	assert_true(Game.run_line("kill -9 666").err.contains("Operation not permitted"))
	assert_true(Game.run_line("sudo kill 666").notes.contains("kill -9 666"))
	assert_true(Game.procs.is_alive("lich"))
	assert_false(Game.quests.is_done(&"unmake"))
	var result := Game.run_line("sudo kill -9 666")
	assert_true(result.notes.contains("The crypt is very quiet"))
	assert_true(result.notes.contains("100 gold"))
	assert_true(Game.quests.is_done(&"unmake"))


func test_the_crown_cannot_be_taken_early() -> void:
	_play(["sudo chmod 755 crypt", "emberglass", "cd crypt"])
	var guarded := Game.run_line("./crown")
	assert_true(guarded.err.contains("while the Warden lives"))
	Game.run_line("sudo kill -9 666")
	var unworthy := Game.run_line("./crown")
	assert_true(unworthy.err.contains("sigil"))
	assert_true(Game.is_playing())


func test_a_file_merely_named_sigil_does_not_fool_the_crown() -> void:
	_play(["sudo chmod 755 crypt", "emberglass", "sudo kill -9 666", "touch ~/sigil", "cd crypt"])
	assert_false(Game.sigil_in_home())
	assert_true(Game.run_line("./crown").err.contains("sigil"))
	assert_false(Game.quests.is_done(&"carry"))


func test_a_copy_of_the_sigil_is_as_good_as_the_sigil() -> void:
	_play_until("mv ./north/lower/.gap/sigil ~")
	Game.run_line("cp north/lower/.gap/sigil ~/token")
	assert_true(Game.sigil_in_home())
	assert_true(Game.quests.is_done(&"carry"))


func test_the_stacks_can_be_forced_open_with_sudo_instead_of_the_lectern() -> void:
	_play(["cd library", "sudo chmod 755 stacks", "emberglass", "cd stacks"])
	assert_eq(Game.cwd(), Game.STACKS)
	assert_true(Game.quests.is_done(&"word"), "using the word proves you learned it")
	assert_false(Game.quests.is_done(&"count"))


func test_killing_from_another_room_still_pays_the_bounty() -> void:
	var result := Game.run_line("kill 1207")
	assert_true(result.notes.contains("10 gold where the rat was"))
	assert_true(Game.quests.is_done(&"vermin"))
	assert_eq(Game.score, 10 + Game.QUEST_GOLD)


func test_a_blow_costs_health_and_the_last_one_carries_you_back() -> void:
	_play(["pwd", "ls", "cd cellar"])
	var gold := Game.score
	var fell := record(Game.hero_fell)
	var moved := record(Game.room_changed)
	var told := record(Game.narrated)
	assert_true(Game.hurt(2, "rat"))
	assert_eq(Game.hp, Game.START_HP - 2)
	assert_eq(fell.size(), 0)
	Game.hurt(99, "rat")
	assert_eq(fell.size(), 1)
	assert_eq(Game.hp, Game.max_hp, "you wake restored")
	assert_eq(Game.cwd(), "/keep")
	assert_eq(moved[0], ["/keep/cellar", "/keep", null])
	assert_eq(Game.score, gold - Game.FALL_PENALTY)
	assert_true(String(told[0][0]).contains("rat gets the better of you"))
	assert_true(Game.is_playing(), "falling is a setback, not the end")


func test_falling_never_takes_more_gold_than_you_have() -> void:
	Game.hurt(99)
	assert_eq(Game.score, 0)


func test_healing_stops_at_full_health() -> void:
	Game.hurt(1)
	Game.heal(10)
	assert_eq(Game.hp, Game.max_hp)


func test_destroying_the_sigil_loses_the_keep() -> void:
	_play_until("mv ./north/lower/.gap/sigil ~")
	var lost := record(Game.lost)
	var result := Game.run_line("rm north/lower/.gap/sigil")
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost[0][0], Game.REASON_UNMADE)
	assert_eq(Game.unmade_kind, "sigil")
	assert_true(result.notes.contains("the shell has no undo"))


func test_the_sigil_may_be_deleted_once_a_copy_exists() -> void:
	_play_until("mv ./north/lower/.gap/sigil ~")
	_play(["cp north/lower/.gap/sigil ~", "rm north/lower/.gap/sigil"])
	assert_true(Game.is_playing())


func test_the_hero_cannot_unmake_the_keep_without_root() -> void:
	for line: String in ["rm -rf /", "rm -rf /keep", "rm -r /keep/crypt", "rm scroll", "rm -rf ~"]:
		Game.run_line(line)
	assert_true(Game.is_playing())
	assert_true(Game.vfs.exists("/keep/scroll"))
	assert_true(Game.vfs.exists("/home/hero/journal"))


func test_root_can_unmake_the_crown_and_that_is_the_end() -> void:
	_play(["sudo rm -r crypt", "emberglass"])
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(Game.unmade_kind, "crown")


func test_commands_still_run_after_the_round_is_over() -> void:
	_play(WALKTHROUGH)
	assert_eq(Game.run_line("pwd").out, "/keep/crypt")
	assert_true(Game.run_line("./crown").out.contains("already yours"))
	assert_eq(Game.state, Session.State.WON)


func test_reset_clears_the_keep() -> void:
	Game.run_line("pwd")
	Game.reset()
	assert_null(Game.shell)
	assert_eq(Game.state, Session.State.READY)
	assert_eq(Game.cwd(), "/")
	assert_null(Game.here())
	assert_true(Game.current_quest().is_empty())
	assert_eq(Game.run_line("pwd").out, "", "nothing runs before a round begins")


func test_a_manifest_can_be_passed_in() -> void:
	Game.reset()
	var ok := Game.begin(
		"@meta start=/hut home=/hut\n@dir /hut owner=hero\n@file /hut/note\nhi\n@end"
	)
	assert_true(ok)
	assert_eq(Game.cwd(), "/hut")
	assert_eq(Game.run_line("cat note").out, "hi")


func test_copying_the_library_does_not_carry_the_sigil_out_of_the_locked_stacks() -> void:
	var result := Game.run_line("cp -r /keep/library ~")
	assert_true(result.err.contains("cannot access '/keep/library/stacks': Permission denied"))
	assert_false(Game.sigil_in_home())
	assert_false(Game.quests.is_done(&"seek"))
	assert_false(Game.quests.is_done(&"carry"))
	assert_false(Game.vfs.exists("/home/hero/library/stacks"))


func test_reading_a_file_and_deleting_it_on_one_line_is_not_an_error() -> void:
	var result := Game.run_line("cat ~/journal && rm ~/journal")
	assert_eq(result.code, 0)
	assert_false(Game.vfs.exists("/home/hero/journal"))
	assert_false(Game.quests.is_done(&"read"), "the journal is not a scroll")


func test_asking_for_help_or_reading_nothing_completes_no_quest() -> void:
	_play(["pwd --help", "ls --help", "head -n 0 scroll"])
	assert_eq(Game.progress, 0)


func test_killing_and_crowning_on_one_line_pays_the_same_as_on_two() -> void:
	_play_until("sudo kill -9 666")
	var result := Game.run_line("sudo kill -9 666 ; ./crown")
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.progress, Game.goal, "the last Warden counts")
	assert_eq(Game.score, 15 * Game.QUEST_GOLD + 50 + 30 + 10 + 100 + 250)
	assert_true(result.notes.contains("100 gold where the lich was"))


func test_copying_over_the_carried_sigil_is_refused_not_a_loss() -> void:
	_play_until("cd /keep")
	var result := _play(["cd", "cp journal sigil"])
	assert_eq(result.err, "cp: cannot create regular file 'sigil': Permission denied")
	assert_true(Game.is_playing())
	assert_true(Game.sigil_in_home())


func test_a_room_root_renames_is_still_the_same_room() -> void:
	_play(["sudo mv /keep/crypt /keep/tomb", "emberglass", "sudo chmod 755 /keep/tomb"])
	Game.run_line("cd /keep/tomb")
	assert_true(Game.quests.is_done(&"unseal"), "it is the crypt by any name")
	assert_true(Game.run_line("ps").out.contains("lich"), "and its Warden came with it")


func test_text_piped_or_redirected_away_was_never_seen() -> void:
	_play(["cat scroll | wc -l", "cat scroll > ~/copy", "head -n 2 scroll > /keep/notes"])
	assert_false(Game.quests.is_done(&"read"), "a line count is not the scroll")
	_play(["cd library", "grep Warden tome | wc -l", "grep -i warden tome > ~/found"])
	assert_false(Game.quests.is_done(&"word"), "the word went into a file, not your eyes")
	before_each()
	_play_until("find . -name sigil")
	assert_eq(Game.cwd(), "/keep/library/stacks")
	_play(["find . -name sigil | wc -l", "find . > ~/everything"])
	assert_false(Game.quests.is_done(&"seek"), "a count of one is not where it is")


func test_text_that_reaches_the_screen_through_a_pipe_is_seen() -> void:
	Game.run_line("cat scroll | sort")
	assert_true(Game.quests.is_done(&"read"))
	_play(["cd library", "grep Warden tome | head -n 5"])
	assert_true(Game.quests.is_done(&"word"))
	before_each()
	_play_until("find . -name sigil")
	Game.run_line("find . | grep sigil")
	assert_true(Game.quests.is_done(&"seek"))
