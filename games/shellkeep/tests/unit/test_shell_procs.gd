extends GodotGoTest
## The process commands: ps and kill, and the process table under them.

const Fixture := preload("res://tests/unit/shell_fixture.gd")

var _sh: Shell


func before_each() -> void:
	_sh = Fixture.build()


func after_each() -> void:
	_sh = null


func test_ps_lists_your_shell_and_what_shares_the_room() -> void:
	assert_eq(_sh.run("ps").out, "    PID USER     CMD\n   1000 hero     bash")
	_sh.run("cd cellar")
	var result := _sh.run("ps")
	assert_eq(result.out.split("\n")[2], "   1207 hero     rat")
	assert_eq(result.events[0]["pids"], [1207])


func test_ps_e_lists_the_whole_keep_and_where_things_lurk() -> void:
	var result := _sh.run("ps -e")
	var lines := result.out.split("\n")
	assert_eq(lines.size(), 4)
	assert_eq(lines[2], "    666 root     lich         /keep/crypt")
	assert_eq(lines[3], "   1207 hero     rat          /keep/cellar")
	assert_true(result.events[0]["everything"])
	assert_eq(_sh.run("ps aux").out, result.out)


func test_ps_marks_what_it_shows_as_spotted() -> void:
	var rat := _sh.procs.find(1207)
	assert_false(rat["spotted"])
	_sh.run("ps")
	assert_false(rat["spotted"], "the rat is in another room")
	_sh.run("cd cellar && ps")
	assert_true(rat["spotted"])


func test_kill_ends_a_process_you_own() -> void:
	var result := _sh.run("kill 1207")
	assert_eq(result.code, 0)
	assert_eq(result.events[0]["killed"], ["rat"])
	assert_eq(result.notes, "The rat is no more.")
	assert_false(_sh.procs.is_alive("rat"))
	assert_eq(_sh.run("kill 1207").err, "bash: kill: (1207) - No such process")


func test_kill_speaks_a_death_line_from_the_manifest() -> void:
	_sh.procs.find(1207)["meta"] = {"death": "The rat squeaks its last."}
	assert_eq(_sh.run("kill 1207").notes, "The rat squeaks its last.")


func test_kill_may_not_touch_what_root_owns() -> void:
	var result := _sh.run("kill -9 666")
	assert_eq(result.err, "bash: kill: (666) - Operation not permitted")
	assert_true(result.notes.contains("belongs to root"))
	assert_true(_sh.procs.is_alive("lich"))


func test_a_stubborn_process_ignores_sigterm_but_not_sigkill() -> void:
	_sh.run("sudo kill 666")
	var polite := _sh.run(Fixture.PASSWORD)
	assert_eq(polite.code, 0)
	assert_true(polite.notes.contains("kill -9 666"))
	assert_eq(polite.events[0]["killed"], [])
	assert_true(_sh.procs.is_alive("lich"))
	var forced := _sh.run("sudo kill -9 666")
	assert_eq(forced.events[0]["killed"], ["lich"])
	assert_eq(forced.events[0]["signal"], ProcTable.SIGKILL)
	assert_false(_sh.procs.is_alive("lich"))


func test_kill_accepts_signal_names() -> void:
	for flag: String in ["-KILL", "-SIGKILL", "-kill", "-TERM", "-15"]:
		var shell := Fixture.build()
		assert_eq(shell.run("kill %s 1207" % flag).code, 0, flag)
		assert_false(shell.procs.is_alive("rat"), flag)


func test_kill_rejects_nonsense() -> void:
	assert_eq(_sh.run("kill").err, "kill: usage: kill [-9] PID...")
	assert_eq(_sh.run("kill rat").err, "bash: kill: rat: arguments must be process or job IDs")
	assert_eq(_sh.run("kill -HUGS 1207").err, "bash: kill: HUGS: invalid signal specification")
	assert_true(_sh.procs.is_alive("rat"))


func test_your_own_shell_cannot_be_killed() -> void:
	var result := _sh.run("kill -9 1000")
	assert_eq(result.code, 1)
	assert_true(result.notes.contains("your own shell"))


func test_proc_table_assigns_free_pids_and_orders_by_pid() -> void:
	var procs := ProcTable.new()
	var first := procs.spawn("a", "/x")
	procs.spawn("b", "/x", "root", first + 1)
	var third := procs.spawn("c", "/y")
	assert_eq(first, 1001)
	assert_eq(third, 1003, "a taken PID is skipped")
	assert_eq(procs.living("/x").size(), 2)
	assert_eq(procs.living().map(func(p: Dictionary) -> int: return p["pid"]), [1001, 1002, 1003])
	assert_eq(procs.send(first, ProcTable.SIGTERM, "root"), ProcTable.KILLED)
	assert_eq(procs.living("/x").size(), 1)
	assert_true(procs.find(first).is_empty())
	assert_eq(procs.send(999, ProcTable.SIGTERM, "root"), ProcTable.NO_SUCH)


func test_a_number_too_big_to_be_a_pid_is_just_no_such_process() -> void:
	var result := _sh.run("kill 99999999999999999999")
	assert_eq(result.err, "bash: kill: (999999999999999999) - No such process")
	assert_eq(Shell.to_number("-99999999999999999999"), -999999999999999999)
	assert_eq(Shell.to_number("42"), 42)
