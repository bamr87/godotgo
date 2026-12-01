extends GodotGoTest
## The file commands: ls, tree, find, file, mkdir, touch, rm, rmdir, mv, cp and
## chmod, with the permission rules that decide who may do what.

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


func test_ls_marks_directories_and_programs_and_hides_dotfiles() -> void:
	assert_eq(_out("ls"), "armoury/  cellar/  crypt/  library/  scroll  yard/")
	assert_eq(_out("ls cellar"), "barrel")
	assert_eq(_out("ls -a cellar"), "./  ../  .alcove/  barrel")
	assert_eq(_out("ls -A cellar"), ".alcove/  barrel")
	assert_eq(_out("ls cellar/.alcove"), "coins*")
	assert_eq(_out("ls -1 library"), "roster\ntome")
	assert_eq(_out("ls scroll"), "scroll")


func test_ls_lights_the_room_it_lists() -> void:
	var cellar := _sh.vfs.lookup("/keep/cellar")
	assert_false(cellar.listed)
	var event: Dictionary = _sh.run("ls cellar").events[0]
	assert_true(cellar.listed)
	assert_false(cellar.listed_hidden)
	assert_false(event["all"])
	assert_eq(event["dirs"], ["/keep/cellar"])
	assert_true(_sh.run("ls -a cellar").events[0]["all"])
	assert_true(cellar.listed_hidden)
	_sh.run("ls cellar")
	assert_true(cellar.listed_hidden, "a plain ls does not hide what was already found")


func test_ls_long_shows_mode_owner_and_size() -> void:
	var lines := _out("ls -l library").split("\n")
	assert_eq(lines[0], "total 2")
	assert_eq(lines[1], "-rw-r--r-- 1 root  root     42 roster")
	assert_true(_out("ls -l").contains("d--------- 1 root  root   4096 crypt/"))
	assert_true(_out("ls -la cellar").contains("drwxr-xr-x 1 root  root   4096 ./"))
	assert_true(_out("ls -l cellar/.alcove").contains("-rwxr-xr-x 1 root  root      0 coins*"))


func test_ls_reports_what_it_cannot_list() -> void:
	assert_eq(_err("ls dungeon"), "ls: cannot access 'dungeon': No such file or directory")
	assert_eq(_err("ls crypt"), "ls: cannot open directory 'crypt': Permission denied")
	assert_eq(_sh.run("ls -z").err, "ls: invalid option -- 'z'")
	assert_false(_sh.vfs.lookup("/keep/crypt").listed)
	var both := _sh.run("ls cellar library")
	assert_eq(both.out, "cellar:\nbarrel\nlibrary:\nroster  tome")


func test_tree_draws_what_may_be_read() -> void:
	var drawn := _out("tree cellar")
	assert_eq(drawn, "cellar\n`-- barrel\n\n0 directories, 1 files")
	var hidden := _out("tree -a cellar")
	assert_true(hidden.contains("|-- .alcove\n|   `-- coins\n`-- barrel"))
	assert_true(hidden.ends_with("1 directories, 2 files"))
	assert_true(_out("tree").contains("|-- crypt\n|   `-- [error opening dir]"))


func test_find_walks_the_tree_and_sees_hidden_names() -> void:
	assert_eq(_out("find cellar"), "cellar\ncellar/.alcove\ncellar/.alcove/coins\ncellar/barrel")
	assert_eq(_out("find . -name coins"), "./cellar/.alcove/coins")
	assert_eq(_out("find /keep/library -name 't*'"), "/keep/library/tome")
	assert_eq(_out("find . -iname 'TOME'"), "./library/tome")
	assert_eq(_out("find cellar -type d"), "cellar\ncellar/.alcove")
	assert_eq(_out("find cellar -type f -name 'b*'"), "cellar/barrel")


func test_find_reports_rooms_it_may_not_enter_and_carries_on() -> void:
	var result := _sh.run("find . -name lid")
	assert_eq(result.out, "./yard/crate/lid")
	assert_eq(result.err, "find: './crypt': Permission denied")
	assert_true(_err("find . -size 3").contains("unknown predicate"))
	assert_true(_err("find . -name").contains("missing argument"))
	assert_true(_err("find nowhere").contains("No such file or directory"))


func test_file_tells_kinds_apart() -> void:
	assert_eq(_out("file scroll"), "scroll: ASCII text")
	assert_eq(_out("file cellar"), "cellar: directory")
	assert_eq(_out("file cellar/.alcove/coins"), "cellar/.alcove/coins: executable program")
	assert_eq(_out("file armoury/potion"), "armoury/potion: program, not executable")
	assert_true(_out("file nope").contains("cannot open"))


func test_the_hero_may_build_at_home_but_not_in_the_keep() -> void:
	assert_eq(_err("mkdir shed"), "mkdir: cannot create directory 'shed': Permission denied")
	assert_eq(_err("touch flag"), "touch: cannot touch 'flag': Permission denied")
	_sh.run("cd ~")
	assert_eq(_sh.run("mkdir pack").code, 0)
	assert_eq(_sh.run("touch pack/map").code, 0)
	assert_eq(_sh.vfs.lookup("/home/hero/pack").owner, "hero")
	assert_eq(_out("ls pack"), "map")
	assert_eq(_err("mkdir pack"), "mkdir: cannot create directory 'pack': File exists")
	assert_eq(
		_err("mkdir a/b/c"), "mkdir: cannot create directory 'a/b/c': No such file or directory"
	)
	assert_eq(_sh.run("mkdir -p a/b/c").code, 0)
	assert_eq(_sh.run("mkdir -p a/b/c").code, 0, "-p does not mind that it exists")
	assert_true(_sh.vfs.lookup("/home/hero/a/b/c").is_dir)


func test_touch_leaves_an_existing_file_alone() -> void:
	_sh.run("cd yard")
	assert_eq(_sh.run("touch rubble").err, "touch: cannot touch 'rubble': Permission denied")
	_sh.run("touch mine")
	_sh.run("echo words > mine")
	assert_eq(_sh.run("touch mine").code, 0)
	assert_eq(_out("cat mine"), "words")


func test_rm_removes_files_where_the_directory_allows_it() -> void:
	assert_eq(_err("rm scroll"), "rm: cannot remove 'scroll': Permission denied")
	_sh.run("cd yard")
	var result := _sh.run("rm rubble")
	assert_eq(result.code, 0)
	assert_eq(result.events[0]["removed"], ["/keep/yard/rubble"])
	assert_false(_sh.vfs.exists("/keep/yard/rubble"))
	assert_eq(_err("rm rubble"), "rm: cannot remove 'rubble': No such file or directory")
	assert_eq(_sh.run("rm -f rubble").code, 0, "-f forgives a missing file")


func test_rm_needs_r_for_a_directory() -> void:
	_sh.run("cd yard")
	assert_eq(_err("rm crate"), "rm: cannot remove 'crate': Is a directory")
	assert_eq(
		_err("rm -r crate"),
		"rm: cannot remove 'crate': Permission denied",
		"its contents belong to root",
	)
	_sh.run("mkdir heap && touch heap/stone")
	assert_eq(_sh.run("rm -r heap").code, 0)
	assert_false(_sh.vfs.exists("/keep/yard/heap"))


func test_rm_refuses_the_root_the_dots_and_the_ground_underfoot() -> void:
	assert_true(_err("rm -rf /").contains("dangerous to operate recursively on '/'"))
	assert_true(_err("rm -rf --no-preserve-root /").contains("wards hold"))
	assert_true(_sh.vfs.exists("/keep"))
	assert_true(_err("rm -r .").contains("refusing to remove '.' or '..'"))
	assert_true(_err("rm -r ..").contains("refusing to remove '.' or '..'"))
	_sh.run("cd ~")
	_sh.run("mkdir -p camp/tent && cd camp/tent")
	assert_eq(_err("rm -r ~/camp"), "rm: cannot remove '/home/hero/camp': Device or resource busy")
	assert_eq(_err("rm -r ~"), "rm: cannot remove '/home/hero': Device or resource busy")
	assert_eq(_err("rm"), "rm: missing operand")


func test_rmdir_only_takes_empty_directories() -> void:
	_sh.run("cd ~")
	_sh.run("mkdir -p box/inner")
	assert_eq(_err("rmdir box"), "rmdir: failed to remove 'box': Directory not empty")
	assert_eq(_sh.run("rmdir box/inner").code, 0)
	assert_eq(_sh.run("rmdir box").code, 0)
	_sh.run("touch note")
	assert_eq(_err("rmdir note"), "rmdir: failed to remove 'note': Not a directory")


func test_mv_carries_and_renames() -> void:
	_sh.run("cd yard")
	_sh.run("touch gem")
	var result := _sh.run("mv gem ~")
	assert_eq(result.events[0]["placed"], ["/home/hero/gem"])
	assert_false(_sh.vfs.exists("/keep/yard/gem"))
	assert_true(_sh.vfs.exists("/home/hero/gem"))
	_sh.run("cd ~")
	_sh.run("mv gem jewel")
	assert_eq(_out("ls"), "jewel")
	_sh.run("mkdir pack && touch a b")
	assert_eq(_sh.run("mv a b pack").code, 0)
	assert_eq(_out("ls pack"), "a  b")
	assert_eq(_err("mv jewel pack nowhere"), "mv: target 'nowhere' is not a directory")


func test_mv_needs_to_write_both_ends() -> void:
	assert_eq(_err("mv scroll ~"), "mv: cannot move 'scroll': Permission denied")
	_sh.run("cd ~ && touch note")
	assert_eq(_err("mv note /keep"), "mv: cannot move 'note': Permission denied")
	assert_eq(_err("mv ghost elsewhere"), "mv: cannot stat 'ghost': No such file or directory")
	assert_eq(_err("mv note note"), "mv: 'note' and 'note' are the same file")
	_sh.run("mkdir outer")
	assert_true(_err("mv outer outer/inner").contains("subdirectory of itself"))
	assert_eq(_err("mv note"), "mv: missing destination file operand after 'note'")


func test_cp_copies_and_the_copy_is_yours() -> void:
	_sh.vfs.lookup("/keep/scroll").meta["kind"] = "scroll"
	assert_eq(_sh.run("cp scroll ~").code, 0)
	var copy := _sh.vfs.lookup("/home/hero/scroll")
	assert_eq(copy.owner, "hero")
	assert_eq(copy.kind(), "scroll", "game attributes travel with a copy")
	assert_true(_sh.vfs.exists("/keep/scroll"), "the original stays")
	_sh.run("cp scroll ~/renamed")
	assert_eq(_out("cat ~/renamed"), "Welcome to the keep.\nRead on.")
	assert_eq(_err("cp scroll cellar"), "cp: cannot copy 'scroll': Permission denied")


func test_cp_needs_r_for_a_directory() -> void:
	assert_eq(_err("cp yard ~"), "cp: -r not specified; omitting directory 'yard'")
	assert_eq(_sh.run("cp -r yard ~").code, 0)
	assert_eq(_out("cat ~/yard/crate/lid"), "a lid")
	assert_eq(_sh.vfs.lookup("/home/hero/yard/crate").owner, "hero")
	_sh.run("cd ~/yard")
	assert_eq(_sh.run("rm -r crate").code, 0, "a copy is yours to delete")


func test_chmod_symbolic_modes() -> void:
	_sh.run("cd armoury")
	var result := _sh.run("chmod +x potion")
	assert_eq(result.events[0]["changed"], ["/keep/armoury/potion"])
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-rwxr-xr-x")
	_sh.run("chmod go-rx potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-rwx------")
	_sh.run("chmod u-w,o+r potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-r-x---r--")
	_sh.run("chmod a=r potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-r--r--r--")


func test_chmod_octal_modes() -> void:
	_sh.run("cd armoury")
	_sh.run("chmod 755 potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-rwxr-xr-x")
	_sh.run("chmod 600 potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-rw-------")
	assert_eq(ShellFiles.parse_mode("0644", 0), 420)


func test_chmod_refuses_bad_modes_and_other_peoples_files() -> void:
	assert_eq(
		_err("chmod +x crypt"), "chmod: changing permissions of 'crypt': Operation not permitted"
	)
	assert_eq(_sh.vfs.lookup("/keep/crypt").mode, 0)
	assert_eq(_err("chmod +q armoury/potion"), "chmod: invalid mode: '+q'")
	assert_eq(_err("chmod 999 armoury/potion"), "chmod: invalid mode: '999'")
	assert_eq(_err("chmod +x"), "chmod: missing operand after '+x'")
	assert_eq(_err("chmod +x ghost"), "chmod: cannot access 'ghost': No such file or directory")
	for bad: String in ["x", "u+", "+", "z+x", "7777777"]:
		assert_true(ShellFiles.parse_mode(bad, 420) < 0 or bad in ["u+", "+"], bad)


func test_a_directory_without_x_cannot_be_entered_until_chmod() -> void:
	_sh.run("cd ~ && mkdir vault && touch vault/gold")
	_sh.run("chmod -x vault")
	assert_eq(_err("cd vault"), "bash: cd: vault: Permission denied")
	assert_eq(_err("cat vault/gold"), "cat: vault/gold: Permission denied")
	_sh.run("chmod +x vault")
	assert_eq(_sh.run("cd vault").code, 0)


func test_octal_modes_may_be_short_as_in_real_chmod() -> void:
	_sh.run("cd armoury")
	assert_eq(_sh.run("chmod 75 potion").code, 0)
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "----rwxr-x")
	_sh.run("chmod 0 potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode, 0)


func test_a_bare_plus_w_obeys_the_umask() -> void:
	_sh.run("cd armoury")
	_sh.run("chmod 444 potion")
	_sh.run("chmod +w potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-rw-r--r--", "owner only")
	_sh.run("chmod a+w potion")
	assert_eq(_sh.vfs.lookup("/keep/armoury/potion").mode_string(), "-rw-rw-rw-", "a+w means it")


func test_an_unknown_flag_is_refused_not_ignored() -> void:
	_sh.run("cd yard")
	var asked := _sh.run("rm -i rubble")
	assert_true(asked.err.begins_with("rm: invalid option -- 'i'"))
	assert_true(_sh.vfs.exists("/keep/yard/rubble"), "rm -i must never delete without asking")
	assert_true(_err("cp -n rubble copy").begins_with("cp: invalid option -- 'n'"))
	assert_false(_sh.vfs.exists("/keep/yard/copy"))
	assert_true(_err("mv -n rubble moved").begins_with("mv: invalid option -- 'n'"))
	assert_true(_err("mkdir -z shed").begins_with("mkdir: invalid option -- 'z'"))
	assert_true(_err("tree -L 2").begins_with("tree: invalid option -- 'L'"))


func test_cp_r_leaves_behind_what_the_hero_may_not_read() -> void:
	var locked := _sh.run("cp -r crypt ~")
	assert_eq(locked.err, "cp: cannot access 'crypt': Permission denied")
	assert_eq(locked.events[0]["placed"], [])
	assert_false(_sh.vfs.exists("/home/hero/crypt"))
	var whole := _sh.run("cp -r /keep ~/copy")
	assert_eq(whole.err, "cp: cannot access '/keep/crypt': Permission denied")
	assert_true(_sh.vfs.exists("/home/hero/copy/library/tome"), "the rest came across")
	assert_false(_sh.vfs.exists("/home/hero/copy/crypt"), "the locked room did not")
	_sh.run("cd ~ && mkdir box && touch box/open box/shut && chmod 000 box/shut")
	var partial := _sh.run("cp -r box box2")
	assert_eq(partial.err, "cp: cannot open 'box/shut' for reading: Permission denied")
	assert_eq(_out("ls box2"), "open")


func test_cp_over_an_existing_file_needs_that_files_write_bit() -> void:
	_sh.run("cd ~")
	_sh.run("echo mine > kept && chmod 400 kept")
	assert_eq(
		_err("cp /keep/scroll kept"), "cp: cannot create regular file 'kept': Permission denied"
	)
	assert_eq(_out("cat kept"), "mine")
	_sh.run("echo old > look && chmod 755 look")
	assert_eq(_sh.run("cp /keep/scroll look").code, 0)
	var look := _sh.vfs.lookup("/home/hero/look")
	assert_eq(look.mode_string(), "-rwxr-xr-x", "the file there keeps its mode")
	assert_eq(look.owner, "hero")
	assert_true(look.content.begins_with("Welcome"))
	assert_eq(
		_sh.run("cp look /keep/armoury/potion").code, 0, "the hero owns the potion, if not the room"
	)


func test_mkdir_does_not_say_what_is_inside_a_locked_room() -> void:
	var real := _err("mkdir crypt/crown")
	var made_up := _err("mkdir crypt/zzz")
	assert_eq(real, "mkdir: cannot create directory 'crypt/crown': Permission denied")
	assert_eq(made_up, "mkdir: cannot create directory 'crypt/zzz': Permission denied")


func test_moving_a_room_takes_its_processes_with_it() -> void:
	_sh.run("sudo mv cellar den")
	_sh.run(Fixture.PASSWORD)
	assert_eq(_sh.procs.find(1207)["cwd"], "/keep/den")
	_sh.run("cd den")
	assert_true(_out("ps").contains("rat"))
