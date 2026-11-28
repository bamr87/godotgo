class_name ProcTable
extends RefCounted
## The keep's process table. In this dungeon a process is a monster: it has a
## PID, an owner, and a directory it stalks, and it dies to [code]kill[/code].
##
## Each process is a Dictionary so the table stays plain data:
## [code]pid[/code], [code]name[/code], [code]cwd[/code], [code]owner[/code],
## [code]stubborn[/code] (ignores SIGTERM), [code]alive[/code],
## [code]spotted[/code] (the hero has seen it in [code]ps[/code]) and
## [code]meta[/code] (the manifest's game attributes).

## A polite request to stop, the default signal. A stubborn process ignores it.
const SIGTERM := 15
## The signal no process can refuse.
const SIGKILL := 9

## Outcome of [method send]: the process died.
const KILLED := &"killed"
## Outcome of [method send]: the process ignored a SIGTERM.
const IGNORED := &"ignored"
## Outcome of [method send]: no living process has that PID.
const NO_SUCH := &"no_such"
## Outcome of [method send]: the process belongs to somebody else.
const DENIED := &"denied"

var _procs: Array[Dictionary] = []
var _next_pid := 1001


## Adds a process and returns its PID. A [param pid] of 0 picks the next free one.
func spawn(
	proc_name: String,
	cwd: String,
	owner := "root",
	pid := 0,
	stubborn := false,
	meta: Dictionary = {},
) -> int:
	var assigned := pid
	if assigned <= 0:
		while not find(_next_pid).is_empty():
			_next_pid += 1
		assigned = _next_pid
		_next_pid += 1
	(
		_procs
		. append(
			{
				"pid": assigned,
				"name": proc_name,
				"cwd": cwd,
				"owner": owner,
				"stubborn": stubborn,
				"alive": true,
				"spotted": false,
				"meta": meta,
			}
		)
	)
	return assigned


## The living process with this PID, or an empty Dictionary.
func find(pid: int) -> Dictionary:
	for proc in _procs:
		if proc["pid"] == pid and proc["alive"]:
			return proc
	return {}


## Living processes, lowest PID first. A non-empty [param cwd] keeps only those
## in that directory.
func living(cwd := "") -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for proc in _procs:
		if proc["alive"] and (cwd.is_empty() or proc["cwd"] == cwd):
			found.append(proc)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pid"] < b["pid"])
	return found


## Every process ever spawned, the dead included, in spawn order.
func every() -> Array[Dictionary]:
	return _procs


## Follows a directory that was moved or renamed: every process in
## [param old_path] or beneath it now stalks the same place under [param new_path].
func rehome(old_path: String, new_path: String) -> void:
	for proc in _procs:
		var cwd: String = proc["cwd"]
		if cwd == old_path:
			proc["cwd"] = new_path
		elif cwd.begins_with(old_path + "/"):
			proc["cwd"] = new_path + cwd.substr(old_path.length())


## True while a process called [param proc_name] is alive anywhere.
func is_alive(proc_name: String) -> bool:
	for proc in _procs:
		if proc["alive"] and proc["name"] == proc_name:
			return true
	return false


## Delivers [param sig] to [param pid] on behalf of [param user] and returns one
## of [constant KILLED], [constant IGNORED], [constant NO_SUCH] or [constant DENIED].
func send(pid: int, sig: int, user: String) -> StringName:
	var proc := find(pid)
	var outcome := KILLED
	if proc.is_empty():
		outcome = NO_SUCH
	elif user != "root" and proc["owner"] != user:
		outcome = DENIED
	elif proc["stubborn"] and sig != SIGKILL:
		outcome = IGNORED
	else:
		proc["alive"] = false
	return outcome
