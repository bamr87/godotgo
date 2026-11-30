extends GodotGoTest
## The shell itself: parsing, pipelines, redirection, variables, moving about,
## running programs, sudo and tab completion.

const Fixture := preload("res://tests/unit/shell_fixture.gd")

var _sh: Shell


func before_each() -> void:
	_sh = Fixture.build()


func after_each() -> void:
	_sh = null


func _out(line: String) -> String:
	return _sh.run(line).out


func _err(line: String) -> String:
	return _sh.run(line).err


func test_lexer_groups_quotes_and_keeps_empty_strings() -> void:
	var lexed := ShellLexer.tokenize('echo \'two words\' "and $USER" ""', {"USER": "hero"})
	var texts: Array = lexed["tokens"].map(func(token: Dictionary) -> String: return token["text"])
	assert_eq(texts, ["echo", "two words", "and hero", ""])
	assert_eq(lexed["error"], "")


func test_lexer_reports_an_open_quote() -> void:
	var lexed := ShellLexer.tokenize("echo 'never closed")
	assert_true(String(lexed["error"]).contains("unexpected EOF"))
	assert_eq(_sh.run('echo "oops').code, 2)


func test_single_quotes_stop_expansion_and_wildcards() -> void:
	assert_eq(_out("echo '$HOME' \"$HOME\""), "$HOME /home/hero")
	var lexed := ShellLexer.tokenize("ls '*' *")
	assert_false(lexed["tokens"][1]["glob"])
	assert_true(lexed["tokens"][2]["glob"])


func test_variables_expand_and_unset_ones_vanish() -> void:
	_sh.run("export TORCH=lit")
	assert_eq(_out("echo $TORCH ${TORCH}s"), "lit lits")
	assert_eq(_out("echo [$NOPE]"), "[]")
	_sh.run("GEM=ruby")
	assert_eq(_out("echo $GEM"), "ruby")
	assert_eq(_out("echo a $ b"), "a $ b", "a lone dollar is itself")


func test_tilde_is_home_only_at_the_start_of_a_word() -> void:
	assert_eq(_out("echo ~ ~/pack a~b"), "/home/hero /home/hero/pack a~b")


func test_exit_code_is_remembered_in_dollar_question() -> void:
	_sh.run("cat nothing-here")
	assert_eq(_out("echo $?"), "2")
	assert_eq(_out("echo $?"), "0")


func test_comments_and_blank_lines_do_nothing() -> void:
	assert_eq(_sh.run("   ").events.size(), 0)
	assert_eq(_sh.run("# just a note").events.size(), 0)
	assert_eq(_out("echo hi # trailing"), "hi")
	assert_eq(_sh.history.size(), 2, "blank lines are not history")


func test_a_pipe_feeds_one_command_into_the_next() -> void:
	assert_eq(_out("cat library/roster | sort | uniq | wc -l"), "3")
	assert_eq(
		_out("sort library/roster | uniq -c | sort -rn | head -n 1").strip_edges(), "3 Brenna"
	)


func test_a_failing_stage_reports_its_error_but_the_pipe_goes_on() -> void:
	var result := _sh.run("cat nope | wc -l")
	assert_eq(result.out, "0")
	assert_true(result.err.contains("nope: No such file or directory"))


func test_semicolon_always_continues_and_double_ampersand_only_on_success() -> void:
	assert_eq(_out("cat nope ; echo after"), "after")
	assert_eq(_out("cat nope && echo after"), "")
	assert_eq(_out("echo one && echo two"), "one\ntwo")


func test_syntax_errors_are_bash_errors() -> void:
	assert_true(_err("| wc").contains("syntax error near unexpected token `|'"))
	assert_true(_err("echo hi >").contains("syntax error"))
	assert_true(_err("echo hi |").contains("syntax error"))


func test_redirect_writes_and_appends() -> void:
	_sh.run("cd ~")
	_sh.run("echo first > note")
	_sh.run("echo second >> note")
	assert_eq(_out("cat note"), "first\nsecond")
	_sh.run("echo replaced > note")
	assert_eq(_out("cat note"), "replaced")
	assert_eq(_sh.vfs.lookup("/home/hero/note").owner, "hero")


func test_redirect_needs_write_permission() -> void:
	assert_true(_err("echo graffiti > scroll").contains("scroll: Permission denied"))
	assert_true(_err("echo x > newfile").contains("newfile: Permission denied"))
	assert_true(_err("echo x > cellar").contains("cellar: Is a directory"))
	assert_eq(_sh.vfs.lookup("/keep/scroll").content, "Welcome to the keep.\nRead on.")


func test_pwd_and_cd_move_through_the_tree() -> void:
	assert_eq(_out("pwd"), "/keep")
	_sh.run("cd cellar")
	assert_eq(_sh.cwd, "/keep/cellar")
	assert_true(_sh.vfs.lookup("/keep/cellar").visited)
	_sh.run("cd ..")
	assert_eq(_sh.cwd, "/keep")
	_sh.run("cd /keep/library")
	assert_eq(_out("pwd"), "/keep/library")
	_sh.run("cd")
	assert_eq(_sh.cwd, "/home/hero")
	assert_eq(_out("cd -"), "/keep/library", "cd - prints where it went")
	assert_eq(_sh.cwd, "/keep/library")
	assert_eq(_out("echo $PWD $OLDPWD"), "/keep/library /home/hero")


func test_cd_refuses_what_bash_refuses() -> void:
	assert_eq(_err("cd dungeon"), "bash: cd: dungeon: No such file or directory")
	assert_eq(_err("cd scroll"), "bash: cd: scroll: Not a directory")
	assert_eq(_err("cd crypt"), "bash: cd: crypt: Permission denied")
	assert_eq(_err("cd crypt/crown"), "bash: cd: crypt/crown: Permission denied")
	assert_eq(_sh.cwd, "/keep")


func test_cd_records_where_it_went() -> void:
	var event: Dictionary = _sh.run("cd cellar").events[0]
	assert_eq(event["cmd"], "cd")
	assert_eq(event["from"], "/keep")
	assert_eq(event["to"], "/keep/cellar")
	assert_eq(event["code"], 0)


func test_prompt_shortens_home_to_a_tilde() -> void:
	assert_eq(_sh.prompt(), "hero@keep:/keep$ ")
	_sh.run("cd ~")
	assert_eq(_sh.prompt(), "hero@keep:~$ ")
	_sh.run("mkdir pack && cd pack")
	assert_eq(_sh.prompt(), "hero@keep:~/pack$ ")


func test_an_unknown_command_is_not_found_and_a_file_here_earns_a_tip() -> void:
	var result := _sh.run("frobnicate")
	assert_eq(result.err, "bash: frobnicate: command not found")
	assert_eq(result.code, 127)
	assert_eq(result.notes, "")
	assert_true(_sh.run("scroll").notes.contains("./scroll"))
	assert_true(_sh.run("cellar").notes.contains("cd cellar"))


func test_running_a_program_needs_the_execute_bit() -> void:
	var calls: Array = []
	_sh.program_runner = func(
		node: VfsNode, path: String, args: PackedStringArray, io: ShellIo
	) -> void:
		calls.append([node.name, path, Array(args)])
		io.say("ran")
	_sh.run("cd armoury")
	var denied := _sh.run("./potion")
	assert_eq(denied.err, "bash: ./potion: Permission denied")
	assert_eq(denied.code, 126)
	assert_eq(calls.size(), 0)
	_sh.run("chmod +x potion")
	var result := _sh.run("./potion deep draught")
	assert_eq(result.out, "ran")
	assert_eq(calls, [["potion", "/keep/armoury/potion", ["deep", "draught"]]])
	assert_eq(result.events[0]["exec"], "/keep/armoury/potion")
	assert_eq(result.events[0]["program"], "potion")
	_sh.program_runner = Callable()


func test_running_things_that_cannot_be_run() -> void:
	assert_eq(_err("./nothing"), "bash: ./nothing: No such file or directory")
	assert_eq(_err("./cellar"), "bash: ./cellar: Is a directory")
	assert_eq(_sh.run("./scroll").code, 126)


func test_a_text_file_made_executable_runs_as_a_script() -> void:
	_sh.run("cd ~")
	_sh.run("echo '# my first script' > look")
	_sh.run("echo 'echo hello from a script' >> look")
	_sh.run("echo pwd >> look")
	_sh.run("chmod +x look")
	assert_eq(_out("./look"), "hello from a script\n/home/hero")


func test_a_script_that_runs_itself_is_stopped() -> void:
	_sh.run("cd ~")
	_sh.run("echo ./loop > loop")
	_sh.run("chmod +x loop")
	assert_true(_err("./loop").contains("nests too deeply"))


func test_sudo_asks_for_the_password_then_runs_as_root() -> void:
	var asked := _sh.run("sudo chmod 755 crypt")
	assert_eq(asked.prompt, "[sudo] password for hero: ")
	assert_true(_sh.awaiting_password())
	assert_eq(asked.events.size(), 0, "nothing runs until the password is given")
	var result := _sh.run(Fixture.PASSWORD)
	assert_false(_sh.awaiting_password())
	assert_eq(result.code, 0)
	assert_true(result.events[0]["sudo"])
	assert_eq(result.events[0]["cmd"], "chmod")
	assert_eq(_sh.vfs.lookup("/keep/crypt").mode_string(), "drwxr-xr-x")
	assert_eq(_sh.history.size(), 1, "the password is never history")
	assert_eq(_sh.run("sudo whoami").out, "root", "a second sudo does not ask again")
	assert_eq(_out("whoami"), "hero")


func test_a_wrong_password_runs_nothing() -> void:
	_sh.run("sudo chmod 755 crypt")
	var result := _sh.run("guess")
	assert_true(result.err.contains("incorrect password"))
	assert_eq(result.code, 1)
	assert_false(_sh.sudo_authed)
	assert_eq(_sh.vfs.lookup("/keep/crypt").mode, 0)


func test_a_password_prompt_can_be_abandoned() -> void:
	_sh.run("sudo ls")
	_sh.cancel_prompt()
	assert_false(_sh.awaiting_password())
	assert_eq(_out("pwd"), "/keep")


func test_sudo_cannot_cd_and_forgets_on_k() -> void:
	_sh.run("sudo ls")
	_sh.run(Fixture.PASSWORD)
	var result := _sh.run("sudo cd crypt")
	assert_eq(result.err, "sudo: cd: command not found")
	assert_true(result.notes.contains("sudo chmod +x"))
	assert_eq(_sh.cwd, "/keep")
	_sh.run("sudo -k")
	assert_false(_sh.sudo_authed)
	assert_eq(_sh.run("sudo ls").prompt, "[sudo] password for hero: ")


func test_sudo_in_a_pipeline_reruns_the_whole_line() -> void:
	_sh.run("sudo ls crypt | wc -l")
	assert_eq(_sh.run(Fixture.PASSWORD).out, "1")


func test_session_commands() -> void:
	assert_eq(_out("whoami"), "hero")
	assert_true(_out("env").contains("HOME=/home/hero"))
	assert_false(_out("env").contains("?="), "the exit code is not a variable to list")
	assert_true(_out("help").contains("grep"))
	assert_true(_out("man grep").begins_with("GREP - "))
	assert_true(_out("ls --help").begins_with("LS - "))
	assert_eq(_sh.run("man frobnicate").code, 16)
	assert_true(_sh.run("clear").clear)
	assert_true(_out("history").contains("1  whoami"))
	_sh.run("unset HOME")
	assert_eq(_out("echo [$HOME]"), "[]")


func test_hint_asks_the_game() -> void:
	assert_eq(_sh.run("hint").notes, "No one answers.")
	_sh.hint_provider = func() -> String: return "Try ls."
	assert_eq(_sh.run("hint").notes, "Try ls.")
	_sh.hint_provider = Callable()


func test_every_documented_command_is_understood() -> void:
	for command in ManPages.commands():
		var result := _sh.run(command)
		assert_false(result.err.contains("command not found"), command)
		assert_false(ManPages.summary(command).is_empty(), command)
		_sh.cancel_prompt()


func test_wildcards_expand_in_byte_order_and_skip_hidden_names() -> void:
	_sh.run("cd cellar")
	assert_eq(_out("echo *"), "barrel")
	assert_eq(_out("echo .*"), ".alcove")
	assert_eq(_out("echo b?rrel ../li*/t*"), "barrel ../library/tome")
	assert_eq(_out("echo *.nothing"), "*.nothing", "no match leaves the pattern alone")
	assert_eq(_out("echo '*'"), "*")


func test_tab_completes_commands_and_paths() -> void:
	assert_eq(_sh.complete("gr")["line"], "grep ")
	assert_eq(_sh.complete("cat sc")["line"], "cat scroll ")
	assert_eq(_sh.complete("cd ce")["line"], "cd cellar/")
	assert_eq(_sh.complete("cat cellar/b")["line"], "cat cellar/barrel ")
	assert_eq(_sh.complete("cat library/")["options"].size(), 2)
	assert_eq(_sh.complete("cat library/")["line"], "cat library/", "nothing in common to add")
	assert_eq(_sh.complete("ls | so")["line"], "ls | sort ")
	assert_eq(_sh.complete("man ch")["line"], "man chmod ")


func test_tab_lists_choices_and_fills_what_they_share() -> void:
	var completed := _sh.complete("c")
	assert_eq(completed["line"], "c")
	assert_true(completed["options"].has("cat"))
	assert_true(completed["options"].has("cd"))
	assert_eq(_sh.complete("cd c")["line"], "cd c", "cellar and crypt share only the c")
	assert_eq(Array(_sh.complete("cd c")["options"]), ["cellar/", "crypt/"])


func test_tab_shows_hidden_names_only_after_a_dot() -> void:
	_sh.run("cd cellar")
	assert_eq(_sh.complete("cd ")["line"], "cd barrel ")
	assert_eq(_sh.complete("cd .")["line"], "cd .alcove/")
	assert_eq(_sh.complete("./")["line"], "./barrel ")
	assert_eq(_sh.complete("ls ~/")["line"], "ls ~/")


func test_each_command_is_expanded_just_before_it_runs() -> void:
	assert_eq(_out("export TORCH=lit ; echo $TORCH"), "lit")
	assert_eq(_out("cd cellar && echo $PWD"), "/keep/cellar")
	assert_eq(_out("ls /nope ; echo $?"), "2")
	assert_eq(_out("echo ok ; echo $?"), "ok\n0")
	assert_eq(_out("echo 'a ; b' ; echo \"c && d\""), "a ; b\nc && d", "quotes hide separators")
	assert_eq(_out("echo a # b ; echo c"), "a", "a comment runs to the end of the line")


func test_a_redirection_is_opened_before_the_command_runs() -> void:
	_sh.run("cd ~")
	_sh.run("echo keep > n")
	var refused := _sh.run("rm n > /nope/out")
	assert_eq(refused.err, "bash: /nope/out: No such file or directory")
	assert_true(_sh.vfs.exists("/home/hero/n"), "the command never ran")
	_sh.run("sort n > n")
	assert_eq(_out("cat n"), "", "the file was emptied before sort read it")
	_sh.run("> blank")
	assert_true(_sh.vfs.exists("/home/hero/blank"), "a bare redirection still creates the file")
	assert_eq(_err("echo x > /keep/crypt/note"), "bash: /keep/crypt/note: Permission denied")


func test_a_script_runs_in_a_shell_of_its_own() -> void:
	_sh.run("cd ~")
	_sh.run("echo 'cd /keep/cellar' > go && echo 'export LEAK=1' >> go && echo pwd >> go")
	_sh.run("chmod +x go")
	assert_eq(_out("./go"), "/keep/cellar")
	assert_eq(_sh.cwd, "/home/hero", "its cd does not follow you back")
	assert_eq(_out("echo [$LEAK]"), "[]", "nor do its variables")


func test_sudo_inside_a_script_run_with_sudo_stays_root() -> void:
	_sh.run("cd ~")
	_sh.run("echo 'sudo whoami' > s && echo whoami >> s && chmod +x s")
	_sh.run("sudo ./s")
	assert_eq(_sh.run(Fixture.PASSWORD).out, "root\nroot")
	assert_eq(_out("whoami"), "hero")


func test_bash_it_does_not_have_is_named_rather_than_called_wrong() -> void:
	assert_true(_err("ls /nope || echo fallback").contains("`||' is real bash"))
	assert_true(_err("wc -l < scroll").contains("`<' is real bash"))
	assert_true(_err("find . -name x 2>/dev/null").contains("file descriptor 2"))
	assert_eq(_out("echo 2 > ~/two ; cat ~/two"), "2", "a spaced digit is an argument")


func test_asking_for_help_is_not_running_the_command() -> void:
	var help := _sh.run("pwd --help")
	assert_true(help.out.begins_with("PWD - "))
	assert_false(help.ran("pwd"))
	assert_true(_sh.run("pwd").ran("pwd"))
