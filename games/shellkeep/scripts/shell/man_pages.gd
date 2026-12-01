class_name ManPages
extends RefCounted
## The in-game manual: one short page per command the keep's shell understands.
##
## Every command here is the real thing. Where the keep bends a rule for the
## sake of the dungeon (plain [code]ps[/code] lists the room you stand in), the
## page says so.

## Command groups in the order [code]help[/code] prints them.
const GROUPS: Array[Array] = [
	["Look", ["pwd", "ls", "cat", "head", "tail", "file", "tree"]],
	["Move", ["cd"]],
	["Search", ["grep", "find", "wc", "sort", "uniq"]],
	["Change", ["echo", "touch", "mkdir", "cp", "mv", "rm", "rmdir", "chmod"]],
	["Fight", ["ps", "kill", "sudo"]],
	["Self", ["whoami", "env", "export", "history", "clear", "hint", "man", "help"]],
]

## Each page: summary, usage, then the body.
const PAGES := {
	"pwd":
	[
		"print the working directory: where you are standing",
		"pwd",
		(
			"Every room in the keep is a directory, and every directory has a path\n"
			+ "from the root /. pwd tells you yours."
		),
	],
	"ls":
	[
		"list what is in a directory",
		"ls [-a] [-l] [DIR...]",
		(
			"A room is dark until you list it: ls lights the torches.\n"
			+ "  ls          what is here\n"
			+ "  ls -a       ...and what is hidden (names beginning with a dot)\n"
			+ "  ls -l       the long view: permissions, owner, size\n"
			+ "  ls cellar   look into another room without entering it\n"
			+ "A trailing / marks a directory and a trailing * a program you may run."
		),
	],
	"cd":
	[
		"change directory: walk into another room",
		"cd [DIR]",
		(
			"  cd cellar   enter the room called cellar\n"
			+ "  cd ..       go back to the room that holds this one\n"
			+ "  cd          go home (the same as cd ~)\n"
			+ "  cd -        return to the room you just left\n"
			+ "  cd /keep/library   a full path takes you anywhere in one step\n"
			+ "A sealed door opens the first time you cd through it. After that you\n"
			+ "may simply walk."
		),
	],
	"cat":
	[
		"print the text of a file",
		"cat FILE...",
		(
			"Scrolls are text files. cat scroll reads the one in this room.\n"
			+ "cat -n numbers the lines."
		),
	],
	"head":
	[
		"print the first lines of a file",
		"head [-n N] [FILE]",
		"  head tome        the first 10 lines\n" + "  head -n 3 tome   the first 3",
	],
	"tail":
	[
		"print the last lines of a file",
		"tail [-n N] [FILE]",
		"  tail tome        the last 10 lines\n" + "  tail -n 3 tome   the last 3",
	],
	"file":
	[
		"say what kind of thing a name is",
		"file NAME...",
		"Tells a directory from a text file from a program without opening it.",
	],
	"tree":
	[
		"draw a directory and everything beneath it",
		"tree [-a] [DIR]",
		(
			"A map of the rooms below you. tree -a draws the hidden ones too.\n"
			+ "It cannot see into rooms you are not permitted to read."
		),
	],
	"grep":
	[
		"print the lines of a file that match a pattern",
		"grep [-i] [-n] [-c] [-v] [-r] PATTERN [FILE...]",
		(
			"  grep key tome      every line of tome containing key\n"
			+ "  grep -i key tome   the same, ignoring upper and lower case\n"
			+ "  grep -n key tome   with line numbers\n"
			+ "  grep -c key tome   just count the matching lines\n"
			+ "  grep -v key tome   the lines that do NOT match\n"
			+ "  grep -r key .      search every file below this room"
		),
	],
	"find":
	[
		"search a directory tree for names",
		"find [DIR] [-name PATTERN] [-type f|d]",
		(
			"  find . -name sigil      anything called sigil, however deep\n"
			+ '  find . -name "*.key"    names ending in .key (quote the star)\n'
			+ "  find /keep -type d      every directory in the keep\n"
			+ "find sees hidden names too. It walks every room so you need not."
		),
	],
	"wc":
	[
		"count lines, words and characters",
		"wc [-l] [-w] [-c] [FILE]",
		(
			"  wc -l roster          how many lines in roster\n"
			+ "  grep gold ledger | wc -l   how many lines mention gold"
		),
	],
	"sort":
	[
		"sort lines",
		"sort [-r] [-n] [-u] [FILE]",
		(
			"  sort roster      alphabetical order\n"
			+ "  sort -r roster   reversed\n"
			+ "  sort -n tally    numeric order\n"
			+ "  sort -u roster   sorted, each line once"
		),
	],
	"uniq":
	[
		"collapse repeated lines that sit next to each other",
		"uniq [-c] [FILE]",
		(
			"uniq only notices repeats that are adjacent, so sort first:\n"
			+ "  sort roster | uniq        each name once\n"
			+ "  sort roster | uniq -c     each name with how often it appears"
		),
	],
	"echo":
	[
		"print its arguments",
		"echo [TEXT...]",
		(
			"  echo hello          prints hello\n"
			+ "  echo $HOME          prints the value of a variable\n"
			+ "  echo hi > note      writes hi into a file called note\n"
			+ "  echo more >> note   adds a line to it"
		),
	],
	"touch":
	[
		"create an empty file",
		"touch FILE...",
		"You may only create things in a directory you can write to. Your home\n" + "(~) is yours.",
	],
	"mkdir":
	[
		"make a directory: build a room",
		"mkdir [-p] DIR...",
		(
			"  mkdir vault        a new room here\n"
			+ "  mkdir -p a/b/c     a room and every room on the way to it"
		),
	],
	"cp":
	[
		"copy a file or directory",
		"cp [-r] SOURCE... DEST",
		(
			"  cp sigil ~         a copy of sigil in your home\n"
			+ "  cp -r maps ~       a whole directory needs -r"
		),
	],
	"mv":
	[
		"move or rename a file or directory",
		"mv SOURCE... DEST",
		"  mv sigil ~         carry sigil home\n" + "  mv old new         rename old to new",
	],
	"rm":
	[
		"remove files. There is no undo",
		"rm [-r] [-f] FILE...",
		(
			"  rm web             delete the file called web\n"
			+ "  rm -r rubble       delete a directory and everything in it\n"
			+ "The shell has no wastebasket. What rm removes is gone."
		),
	],
	"rmdir":
	[
		"remove an empty directory",
		"rmdir DIR...",
		"Refuses a directory that still holds anything; rm -r does not.",
	],
	"chmod":
	[
		"change who may read, write or run something",
		"chmod MODE FILE...",
		(
			"ls -l shows nine letters: rwx for the owner, the group, everyone else.\n"
			+ "  r read    w write    x run a file, or enter a directory\n"
			+ "  chmod +x potion    let it be run\n"
			+ "  chmod -w note      forbid changes\n"
			+ "  chmod u+x,o-r f    owner may run, others may not read\n"
			+ "  chmod 755 gate     the same idea as three digits (4=r 2=w 1=x)\n"
			+ "Only the owner of a thing, or root, may change its mode."
		),
	],
	"ps":
	[
		"list running processes",
		"ps [-e]",
		(
			"Every monster in the keep is a process with a number, its PID.\n"
			+ "  ps      what stalks the room you stand in\n"
			+ "  ps -e   every process in the keep, and where it lurks\n"
			+ "(A real ps lists your own processes wherever you are.)"
		),
	],
	"kill":
	[
		"send a signal to a process",
		"kill [-9] PID...",
		(
			"  kill 1207      ask process 1207 to stop (SIGTERM)\n"
			+ "  kill -9 1207   end it without asking (SIGKILL)\n"
			+ "Some things ignore a polite request. Nothing ignores -9.\n"
			+ "You may only signal your own processes, unless you are root."
		),
	],
	"sudo":
	[
		"run one command as root",
		"sudo COMMAND",
		(
			"root owns the keep and is refused nothing. sudo asks for a password,\n"
			+ "then runs a single command with root's power.\n"
			+ "  sudo chmod +x crypt\n"
			+ "cd is part of the shell itself, so sudo cd does nothing useful."
		),
	],
	"whoami":
	[
		"print your user name",
		"whoami",
		"Files and processes have owners. This is the name you own things under.",
	],
	"env":
	[
		"print the environment variables",
		"env",
		"Variables the shell carries with you: HOME, USER, PWD and any you export.",
	],
	"export":
	[
		"set an environment variable",
		"export NAME=VALUE",
		"  export TORCH=lit\n" + "  echo $TORCH",
	],
	"history":
	[
		"list the commands you have typed",
		"history",
		"The Up and Down arrows walk the same list at the prompt.",
	],
	"clear":
	[
		"wipe the terminal",
		"clear",
		"Clears the scrollback. Nothing in the keep changes.",
	],
	"hint":
	[
		"ask the keep what to do next",
		"hint",
		"Not a real command: the dungeon's own nudge toward the current quest.",
	],
	"man":
	[
		"read the manual page for a command",
		"man COMMAND",
		"  man ls\n" + "help lists every command the keep understands.",
	],
	"help":
	[
		"list the commands the keep understands",
		"help",
		"Then man COMMAND explains one.",
	],
}


## True when [param command] has a manual page.
static func has(command: String) -> bool:
	return PAGES.has(command)


## The one-line description of [param command], or an empty string.
static func summary(command: String) -> String:
	return String(PAGES[command][0]) if PAGES.has(command) else ""


## The full page for [param command], or an empty string when there is none.
static func page(command: String) -> String:
	if not PAGES.has(command):
		return ""
	var entry: Array = PAGES[command]
	return "%s - %s\n\n  %s\n\n%s" % [command.to_upper(), entry[0], entry[1], entry[2]]


## Every documented command name, in the order of [constant GROUPS].
static func commands() -> PackedStringArray:
	var names := PackedStringArray()
	for group in GROUPS:
		names.append_array(PackedStringArray(group[1]))
	return names


## The text [code]help[/code] prints.
static func overview() -> String:
	var lines: PackedStringArray = [
		"Words of power the keep understands (man WORD explains one):", ""
	]
	for group in GROUPS:
		lines.append("  %s %s" % [String(group[0]).rpad(7), "  ".join(PackedStringArray(group[1]))])
	lines.append("")
	lines.append("Join commands with a pipe:      sort roster | uniq | wc -l")
	lines.append("Run a program in this room:     ./name")
	lines.append("Tab completes a name. Up and Down recall what you typed.")
	return "\n".join(lines)
