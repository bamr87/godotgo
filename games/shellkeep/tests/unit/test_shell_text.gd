extends GodotGoTest
## The text commands: cat, head, tail, grep, wc, sort, uniq and echo.

const Fixture := preload("res://tests/unit/shell_fixture.gd")

var _sh: Shell


func before_each() -> void:
	_sh = Fixture.build()
	_sh.run("cd library")


func after_each() -> void:
	_sh = null


func _out(line: String) -> String:
	return _sh.run(line).out


func _err(line: String) -> String:
	return _sh.run(line).err


func test_cat_prints_files_end_to_end() -> void:
	assert_eq(_out("cat ../scroll"), "Welcome to the keep.\nRead on.")
	assert_eq(_out("cat ../scroll ../cellar/barrel").split("\n").size(), 3)
	assert_eq(_out("cat -n ../scroll"), "     1  Welcome to the keep.\n     2  Read on.")
	var event: Dictionary = _sh.run("cat tome").events[0]
	assert_eq(event["paths"], ["/keep/library/tome"])


func test_cat_reports_what_it_cannot_read() -> void:
	assert_eq(_err("cat nope"), "cat: nope: No such file or directory")
	assert_eq(_err("cat .."), "cat: ..: Is a directory")
	assert_eq(_err("cat ../crypt/crown"), "cat: ../crypt/crown: Permission denied")
	assert_true(_err("cat").contains("nothing to read"))
	var mixed := _sh.run("cat nope ../cellar/barrel")
	assert_eq(mixed.out, "An empty barrel.")
	assert_eq(mixed.code, 2)


func test_cat_passes_piped_text_through() -> void:
	assert_eq(_out("echo carried | cat"), "carried")


func test_head_and_tail_take_the_ends() -> void:
	assert_eq(
		_out("head -n 2 tome"), "The first line speaks of dust.\nA secret lies beneath the stair."
	)
	assert_eq(_out("head -1 tome"), "The first line speaks of dust.")
	assert_eq(_out("tail -n 1 tome"), "The last line.")
	assert_eq(_out("tail -n2 tome"), "The Secret is twice told.\nThe last line.")
	assert_eq(_out("head tome").split("\n").size(), 5, "ten lines or the whole file")
	assert_eq(_out("cat tome | tail -n 1"), "The last line.")
	assert_true(_out("head -n 1 tome roster").begins_with("==> tome <=="))


func test_grep_finds_lines() -> void:
	assert_eq(_out("grep secret tome"), "A secret lies beneath the stair.")
	assert_eq(_out("grep -i secret tome").split("\n").size(), 2)
	assert_eq(_out("grep -n line tome"), "1:The first line speaks of dust.\n5:The last line.")
	assert_eq(_out("grep -c line tome"), "2")
	assert_eq(_out("grep -v line tome").split("\n").size(), 3)
	assert_eq(_out("grep -in SECRET tome").split("\n")[1], "4:The Secret is twice told.")
	assert_eq(_out("grep -l Brenna tome roster"), "roster")


func test_grep_exit_code_says_whether_anything_matched() -> void:
	assert_eq(_sh.run("grep secret tome").code, 0)
	var nothing := _sh.run("grep dragon tome")
	assert_eq(nothing.code, 1)
	assert_eq(nothing.out, "")
	assert_eq(nothing.events[0]["matched"], 0)
	assert_eq(_sh.run("grep secret nope").code, 2)
	assert_eq(_sh.run("grep").code, 2)
	assert_eq(_out("grep dragon tome || echo unreachable"), "", "there is no || here")


func test_grep_understands_patterns_and_survives_bad_ones() -> void:
	assert_eq(_out("grep '^The' tome").split("\n").size(), 3)
	assert_eq(_out("grep 'line\\.$' tome"), "The last line.")
	assert_eq(_out("grep 's.cret' tome"), "A secret lies beneath the stair.")
	_sh.run("cd ~")
	_sh.run("echo 'a (b' > odd")
	assert_eq(_out("grep '(b' odd"), "a (b", "an invalid pattern is matched literally")


func test_grep_names_files_when_there_are_several() -> void:
	assert_eq(_out("grep Corwin tome roster"), "roster:Corwin")
	assert_eq(_out("grep -c Brenna tome roster"), "tome:0\nroster:3")


func test_grep_r_searches_below_and_skips_locked_rooms() -> void:
	_sh.run("cd /keep")
	var result := _sh.run("grep -r secret .")
	assert_eq(result.out, "./library/tome:A secret lies beneath the stair.")
	assert_eq(result.err, "grep: ./crypt: Permission denied")
	assert_eq(_out("grep -r barrel cellar"), "cellar/barrel:An empty barrel.")
	assert_eq(_out("grep -rc Welcome scroll"), "scroll:1")


func test_grep_reads_a_pipe() -> void:
	assert_eq(_out("cat roster | grep -c Aldous"), "2")
	assert_eq(_out("ls | grep ro"), "roster  tome", "ls prints one line, and grep keeps it whole")
	assert_eq(_out("ls -1 | grep ro"), "roster")


func test_wc_counts() -> void:
	assert_eq(_out("wc -l roster"), "6 roster")
	assert_eq(_out("wc -w tome"), "22 tome")
	assert_eq(_out("wc roster"), "6 6 42 roster")
	assert_eq(_out("cat roster | wc -l"), "6")
	assert_eq(_out("wc -l roster tome"), "6 roster\n5 tome\n11 total")
	assert_eq(_out("grep dragon tome | wc -l"), "0")


func test_sort_orders_lines() -> void:
	assert_eq(_out("sort roster"), "Aldous\nAldous\nBrenna\nBrenna\nBrenna\nCorwin")
	assert_eq(_out("sort -r roster").split("\n")[0], "Corwin")
	assert_eq(_out("sort -u roster"), "Aldous\nBrenna\nCorwin")
	_sh.run("cd ~")
	_sh.run("echo 10 > tally && echo 9 >> tally && echo 100 >> tally")
	assert_eq(_out("sort tally"), "10\n100\n9", "plain sort compares text")
	assert_eq(_out("sort -n tally"), "9\n10\n100")


func test_uniq_only_collapses_neighbours() -> void:
	assert_eq(_out("uniq roster").split("\n").size(), 6, "nothing repeats side by side")
	assert_eq(_out("sort roster | uniq"), "Aldous\nBrenna\nCorwin")
	assert_eq(_out("sort roster | uniq -c"), "      2 Aldous\n      3 Brenna\n      1 Corwin")
	assert_eq(_out("sort roster | uniq -d"), "Aldous\nBrenna")
	assert_eq(_out("sort roster | uniq -u"), "Corwin")


func test_echo_joins_its_words() -> void:
	assert_eq(_out("echo one   two 'three  four'"), "one two three  four")
	assert_eq(_out("echo -n quiet"), "quiet")
	assert_eq(_out("echo"), "")


func test_grep_r_with_nothing_to_search_fails_cleanly() -> void:
	var locked := _sh.run("grep -r secret ../crypt")
	assert_eq(locked.code, 2)
	assert_eq(locked.err, "grep: ../crypt: Permission denied")
	assert_eq(_sh.run("grep -r secret nowhere").code, 2)
	_sh.run("cd ~ && mkdir pack")
	var empty := _sh.run("grep -r secret pack")
	assert_eq(empty.code, 1, "an empty directory holds no match")
	assert_eq(empty.out, "")


func test_head_and_tail_understand_signed_counts() -> void:
	assert_eq(_out("tail -n +4 tome"), "The Secret is twice told.\nThe last line.")
	assert_eq(_out("head -n -4 tome"), "The first line speaks of dust.")
	assert_eq(_out("tail -n +99 tome"), "")
	assert_eq(_out("head -n -99 tome"), "")
	assert_eq(_err("head -n many tome"), "head: invalid number of lines: 'many'")
	assert_eq(_out("head -n 99999999999999999999 tome").split("\n").size(), 5)


func test_plain_grep_is_basic_and_e_is_extended() -> void:
	_sh.run("cd ~")
	_sh.run("echo 'a|b' > t && echo a >> t && echo xxy >> t && echo 'x+y' >> t")
	assert_eq(_out("grep 'a|b' t"), "a|b", "in basic syntax a bar is just a bar")
	assert_eq(_out("grep -E 'a|b' t"), "a|b\na")
	assert_eq(_out("grep 'a\\|b' t"), "a|b\na", "escaped, it is alternation")
	assert_eq(_out("grep 'x+y' t"), "x+y")
	assert_eq(_out("grep -E 'x+y' t"), "xxy")
	assert_eq(ShellText.basic_to_extended("a\\(b\\)c+"), "a(b)c\\+")


func test_text_commands_refuse_flags_they_do_not_have() -> void:
	assert_true(_err("sort -k2 roster").begins_with("sort: invalid option -- 'k'"))
	assert_true(_err("wc -L roster").begins_with("wc: invalid option -- 'L'"))
	assert_true(_err("uniq -i roster").begins_with("uniq: invalid option -- 'i'"))
	assert_true(_err("cat -A roster").begins_with("cat: invalid option -- 'A'"))
