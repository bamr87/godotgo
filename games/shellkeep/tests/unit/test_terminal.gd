extends GodotGoTest
## The prompt: what is typed runs, what comes back is printed, and the habits
## a real terminal teaches - history, completion, Ctrl+C - work here too.

const TERMINAL_SCENE := preload("res://scenes/ui/terminal.tscn")

var _terminal: TerminalPanel


func before_each() -> void:
	Game.reset()
	Game.begin()
	_terminal = add_scene(TERMINAL_SCENE) as TerminalPanel


func after_each() -> void:
	await free_node(_terminal)
	Game.reset()


func test_it_shows_the_shell_prompt() -> void:
	assert_eq(_terminal.prompt_text(), "hero@keep:/keep$ ")
	_terminal.submit("cd cellar")
	assert_eq(_terminal.prompt_text(), "hero@keep:/keep/cellar$ ")
	_terminal.submit("cd")
	assert_eq(_terminal.prompt_text(), "hero@keep:~$ ")


func test_a_line_is_echoed_after_the_prompt_and_its_output_follows() -> void:
	var result := _terminal.submit("pwd")
	assert_eq(result.out, "/keep")
	var lines := _terminal.output_text().split("\n")
	assert_eq(lines[0], "hero@keep:/keep$ pwd")
	assert_eq(lines[1], "/keep")
	assert_true(lines[2].begins_with("Quest complete: Find your bearings"))


func test_errors_and_narration_are_printed_too() -> void:
	_terminal.submit("cat nothing")
	assert_true(_terminal.output_text().contains("cat: nothing: No such file or directory"))
	_terminal.submit("scroll")
	assert_true(_terminal.output_text().contains("./scroll"), "the tip for a file run without ./")


func test_submitting_reports_the_line_and_its_result() -> void:
	var runs := record(_terminal.line_run)
	_terminal.submit("ls")
	assert_eq(runs.size(), 1)
	assert_eq(runs[0][0], "ls")
	assert_true((runs[0][1] as ShellResult).ran("ls"))


func test_text_that_looks_like_markup_is_printed_as_it_is() -> void:
	_terminal.submit("echo [b]bold[/b] [sudo]")
	assert_true(_terminal.output_text().contains("[b]bold[/b] [sudo]"))


func test_clear_wipes_the_scrollback() -> void:
	_terminal.submit("pwd")
	_terminal.submit("clear")
	assert_eq(_terminal.output_text(), "")


func test_a_blank_line_just_prints_a_fresh_prompt() -> void:
	_terminal.submit("")
	assert_eq(_terminal.output_text().strip_edges(), "hero@keep:/keep$")


func test_the_password_prompt_replaces_the_shell_prompt_and_hides_typing() -> void:
	_terminal.submit("sudo ls crypt")
	assert_eq(_terminal.prompt_text(), "[sudo] password for hero: ")
	_terminal.submit("emberglass")
	assert_false(_terminal.output_text().contains("emberglass"), "a password is never echoed")
	assert_eq(_terminal.prompt_text(), "hero@keep:/keep$ ")
	assert_true(_terminal.output_text().contains("crown*"))


func test_ctrl_c_abandons_a_password_prompt() -> void:
	_terminal.submit("sudo ls crypt")
	_terminal.set_input_text("oops")
	_terminal.interrupt()
	assert_false(Game.shell.awaiting_password())
	assert_eq(_terminal.prompt_text(), "hero@keep:/keep$ ")
	assert_eq(_terminal.input_text(), "")
	assert_true(_terminal.output_text().contains("^C"))
	assert_false(_terminal.output_text().contains("oops"))


func test_ctrl_c_drops_the_line_being_typed() -> void:
	_terminal.set_input_text("rm -rf /")
	_terminal.interrupt()
	assert_eq(_terminal.input_text(), "")
	assert_true(_terminal.output_text().contains("rm -rf /^C"))
	assert_true(Game.vfs.exists("/keep"))


func test_up_and_down_walk_the_history_and_restore_the_draft() -> void:
	_terminal.submit("pwd")
	_terminal.submit("ls")
	_terminal.set_input_text("ca")
	_terminal.recall(-1)
	assert_eq(_terminal.input_text(), "ls")
	_terminal.recall(-1)
	assert_eq(_terminal.input_text(), "pwd")
	_terminal.recall(-1)
	assert_eq(_terminal.input_text(), "pwd", "the oldest entry is the end of the road")
	_terminal.recall(1)
	assert_eq(_terminal.input_text(), "ls")
	_terminal.recall(1)
	assert_eq(_terminal.input_text(), "ca", "past the newest is what you were typing")
	_terminal.recall(1)
	assert_eq(_terminal.input_text(), "ca")


func test_history_starts_over_after_each_command() -> void:
	_terminal.submit("pwd")
	_terminal.submit("ls")
	_terminal.recall(-1)
	_terminal.recall(-1)
	_terminal.submit("whoami")
	_terminal.recall(-1)
	assert_eq(_terminal.input_text(), "whoami")


func test_history_is_not_offered_at_a_password_prompt() -> void:
	_terminal.submit("pwd")
	_terminal.submit("sudo ls")
	_terminal.recall(-1)
	assert_eq(_terminal.input_text(), "")


func test_tab_completes_a_single_match() -> void:
	_terminal.set_input_text("cat sc")
	_terminal.complete()
	assert_eq(_terminal.input_text(), "cat scroll ")
	assert_eq(_terminal.output_text(), "", "one match is filled in silently")


func test_tab_lists_the_choices_when_there_are_several() -> void:
	_terminal.set_input_text("cd c")
	_terminal.complete()
	assert_eq(_terminal.input_text(), "cd c")
	var lines := _terminal.output_text().split("\n")
	assert_eq(lines[0], "hero@keep:/keep$ cd c")
	assert_eq(lines[1], "cellar/  crypt/")


func test_narration_from_the_game_appears_in_the_scrollback() -> void:
	Game.hurt(99, "rat")
	assert_true(_terminal.output_text().contains("The rat gets the better of you"))
	_terminal.print_banner("A banner.")
	assert_true(_terminal.output_text().contains("A banner."))


func test_the_prompt_follows_the_hero_when_they_are_moved() -> void:
	_terminal.submit("cd cellar")
	Game.hurt(99, "rat")
	assert_eq(_terminal.prompt_text(), "hero@keep:/keep$ ")


func test_focus_grows_the_panel_and_tells_the_game() -> void:
	var changes := record(_terminal.focus_changed)
	assert_false(_terminal.is_focused())
	assert_false(_terminal.is_expanded())
	_terminal.focus()
	assert_true(_terminal.is_focused())
	assert_true(_terminal.is_expanded())
	_terminal.blur()
	assert_false(_terminal.is_focused())
	assert_false(_terminal.is_expanded())
	assert_eq(changes.map(func(change: Array) -> bool: return change[0]), [true, false])


func test_before_a_round_begins_it_shows_a_bare_prompt() -> void:
	Game.reset()
	_terminal.refresh_prompt()
	assert_eq(_terminal.prompt_text(), "$ ")
	_terminal.recall(-1)
	_terminal.complete()
	assert_eq(_terminal.input_text(), "")
