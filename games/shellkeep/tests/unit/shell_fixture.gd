extends RefCounted
## A small hand-built keep for the shell suites, so they exercise the commands
## without depending on the shipped dungeon.
##
## Layout:
## [codeblock]
## /home/hero/            the hero's own directory
## /keep/scroll           two lines of text
## /keep/cellar/barrel    one line
## /keep/cellar/.alcove/coins    an executable program
## /keep/armoury/potion   a program that is not yet executable, owned by hero
## /keep/library/tome     five lines, one holding the word "secret"
## /keep/library/roster   names, with repeats
## /keep/yard/            world-writable: rubble, crate/lid
## /keep/crypt/crown      a directory nobody may enter
## [/codeblock]
## The rat (PID 1207) belongs to the hero; the lich (PID 666) is root's and
## ignores SIGTERM.

const PASSWORD := "xyzzy"
const TOME := (
	"The first line speaks of dust.\nA secret lies beneath the stair.\nNothing here.\n"
	+ "The Secret is twice told.\nThe last line."
)
const ROSTER := "Brenna\nAldous\nBrenna\nCorwin\nAldous\nBrenna"


## A shell standing in /keep on the fixture filesystem.
static func build() -> Shell:
	var vfs := Vfs.new()
	vfs.make_dir("/home/hero", "hero")
	vfs.lookup("/home").owner = "root"
	vfs.write("/keep/scroll", "Welcome to the keep.\nRead on.")
	vfs.write("/keep/cellar/barrel", "An empty barrel.")
	var coins := vfs.write("/keep/cellar/.alcove/coins", "", "root", 493)
	coins.meta["program"] = "coins"
	vfs.make_dir("/keep/armoury")
	var potion := vfs.write("/keep/armoury/potion", "", "hero")
	potion.meta["program"] = "potion"
	vfs.write("/keep/library/tome", TOME)
	vfs.write("/keep/library/roster", ROSTER)
	vfs.make_dir("/keep/yard").mode = 511
	vfs.write("/keep/yard/rubble", "stones")
	vfs.write("/keep/yard/crate/lid", "a lid")
	vfs.write("/keep/crypt/crown", "")
	vfs.lookup("/keep/crypt").mode = 0
	var procs := ProcTable.new()
	procs.spawn("rat", "/keep/cellar", "hero", 1207)
	procs.spawn("lich", "/keep/crypt", "root", 666, true)
	var shell := Shell.new(vfs, procs)
	shell.sudo_password = PASSWORD
	shell.protected = PackedStringArray(["/", "/home", "/home/hero", "/keep"])
	shell.teleport("/keep")
	return shell
