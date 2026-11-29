class_name ShellProcs
extends RefCounted
## The process commands: ps and kill. In the keep a process is a monster, so
## these are how a fight is fought.

## The PID [code]ps[/code] shows for the hero's own shell.
const SELF_PID := 1000


## ps: lists processes. Plain ps shows the hero's shell and whatever stalks the
## room they stand in; [code]-e[/code] (or [code]-A[/code], [code]aux[/code])
## shows every process in the keep with the directory it is in. Listing a
## process marks it [code]spotted[/code], which is when its PID appears above it.
static func ps(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var everything := false
	for arg in args:
		everything = everything or arg in ["-e", "-A", "-ef", "aux", "-aux", "ax"]
	var pids: Array[int] = []
	io.say(_row("PID", "USER", "CMD", "CWD", everything))
	io.say(_row(str(SELF_PID), sh.user, "bash", sh.cwd, everything))
	for proc in sh.procs.living("" if everything else sh.cwd):
		proc["spotted"] = true
		pids.append(proc["pid"])
		io.say(_row(str(proc["pid"]), proc["owner"], proc["name"], proc["cwd"], everything))
	io.event["pids"] = pids
	io.event["everything"] = everything


## kill: sends SIGTERM, or with [code]-9[/code] SIGKILL, to each PID. The names
## of the processes that died are recorded in the event as [code]killed[/code].
static func kill(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var sig := ProcTable.SIGTERM
	var pids := PackedStringArray()
	var bad := ""
	for arg in args:
		var signal_name := arg.substr(1).to_upper().trim_prefix("SIG")
		if not arg.begins_with("-"):
			pids.append(arg)
		elif signal_name in ["9", "KILL"]:
			sig = ProcTable.SIGKILL
		elif signal_name in ["15", "TERM"]:
			sig = ProcTable.SIGTERM
		else:
			bad = "bash: kill: %s: invalid signal specification" % arg.substr(1)
	var killed: Array[String] = []
	if not bad.is_empty():
		io.fail(bad)
	elif pids.is_empty():
		io.fail("kill: usage: kill [-9] PID...")
	else:
		for text in pids:
			_signal(sh, text, sig, killed, io)
	io.event["killed"] = killed
	io.event["signal"] = sig


static func _signal(sh: Shell, text: String, sig: int, killed: Array[String], io: ShellIo) -> void:
	var pid := Shell.to_number(text) if text.is_valid_int() else 0
	var proc := sh.procs.find(pid)
	var proc_name := String(proc.get("name", ""))
	if not text.is_valid_int():
		io.fail("bash: kill: %s: arguments must be process or job IDs" % text)
	elif pid == SELF_PID:
		io.fail("bash: kill: (%d) - Operation not permitted" % pid)
		io.note("That is your own shell. End it and the dungeon ends with you.")
	else:
		match sh.procs.send(pid, sig, sh.acting_user()):
			ProcTable.NO_SUCH:
				io.fail("bash: kill: (%d) - No such process" % pid)
			ProcTable.DENIED:
				io.fail("bash: kill: (%d) - Operation not permitted" % pid)
				io.note(
					(
						"The %s belongs to %s. Only its owner, or root, may signal it."
						% [proc_name, proc["owner"]]
					)
				)
			ProcTable.IGNORED:
				io.note(
					(
						(
							"The %s shrugs off your polite request (SIGTERM)."
							+ " Some things must be forced: kill -9 %d"
						)
						% [proc_name, pid]
					)
				)
			ProcTable.KILLED:
				killed.append(proc_name)
				var meta: Dictionary = proc["meta"]
				io.note(String(meta.get("death", "The %s is no more." % proc_name)))


static func _row(pid: String, owner: String, command: String, cwd: String, wide: bool) -> String:
	var row := "%s %s %s" % [pid.lpad(7), owner.rpad(8), command]
	if wide:
		row = "%s %s %s %s" % [pid.lpad(7), owner.rpad(8), command.rpad(12), cwd]
	return row
