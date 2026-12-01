---
name: run-godotgo
description: Build, run, drive and screenshot the GodotGo games (leap, orb-run, shift, swarm, cascade, shellkeep). Use when asked to start a game, play it, interact with it, see what it looks like, take a screenshot, or check that a change actually looks right on screen.
---

Six Godot 4 games live in this workspace. Drive any of them with `.claude/skills/run-godotgo/drive.sh`, which runs the real game with a real renderer, sends scripted input (actions, the pointer, clicks), and writes PNG screenshots you can open. It runs in the toolchain container under Xvfb with software Vulkan (no GPU, no display, nothing installed but Docker), or on the host in a real window when `GODOTGO_DRIVE_HOST=1`.

All paths are relative to the repository root.

**This is not `tools/smoke.sh`.** Smoke boots each game with `--headless`, which selects the dummy renderer: it proves a scene loads, but it cannot produce a pixel or read a score. Use smoke as the gate; use this when the question is *what does the game do when the player presses this*.

## Prerequisites

Either of:

- **Docker**, and the toolchain image (`tools/docker.sh build`). The engine, Xvfb and Mesa's lavapipe software Vulkan (`/usr/share/vulkan/icd.d/lvp_icd.json`) are baked in. Confirm with `docker run --rm godotgo-tools:local bash -lc 'command -v Xvfb; godot --version'`.
- **A desktop session and the host engine** (`tools/install_godot.sh`), for `GODOTGO_DRIVE_HOST=1`. This is the only path where there is no Docker, such as inside a Flatpak sandbox. It opens a real window on whoever's screen it is for the length of the run, so keep runs short and batch several screenshots into one.

## Run (agent path)

```bash
.claude/skills/run-godotgo/drive.sh <game> [steps] [out-dir]
GODOTGO_DRIVE_HOST=1 .claude/skills/run-godotgo/drive.sh <game> [steps] [out-dir]
```

`<game>` is `leap`, `orb-run`, `shift`, `swarm`, `cascade` or `shellkeep`. Screenshots default to `build/shots/` (gitignored). Steps default to `wait:60,shot:boot,state`.

Real runs, each taking a game from its boot screen into play:

```bash
# Swarm: dismiss the title, aim with the pointer, fire, dash
.claude/skills/run-godotgo/drive.sh swarm 'wait:20,shot:swarm-title,tap:fire,wait:30,mouse:800:150,press:fire:60,press:move_left:50,tap:dash,wait:120,shot:swarm-fight,state'

# Leap: enter level 1 from the level select, run and jump
.claude/skills/run-godotgo/drive.sh leap 'wait:20,shot:leap-select,tap:ui_accept,wait:40,press:move_right:45,tap:jump,press:move_right:30,shot:leap-play,state'

# Orb Run: walk, jump, and turn the camera with the look actions
.claude/skills/run-godotgo/drive.sh orb-run 'wait:50,shot:orb-boot,press:move_forward:70,tap:jump,press:look_left:25,wait:10,shot:orb-moved,state'

# Shift: step, then ask the solver for a hint
.claude/skills/run-godotgo/drive.sh shift 'wait:20,tap:move_right,wait:15,tap:hint,wait:40,shot:shift-hint,state'

# Cascade: title, level map, level 1; hover a group to preview it, then pop it
.claude/skills/run-godotgo/drive.sh cascade 'wait:20,tap:ui_accept,wait:15,shot:cascade-map,tap:ui_accept,wait:30,mouse:560:300,wait:10,shot:cascade-hover,click:560:300,wait:70,shot:cascade-popped,state'
```

### The step grammar

Comma separated, run in order. Passed straight through to `driver.gd`.

| Step | Does |
| --- | --- |
| `wait:N` | Advance N physics frames |
| `press:ACTION:N` | Hold an input action for N frames, then release |
| `tap:ACTION` | Press and release across one frame |
| `mouse:X:Y` | Move the pointer to X,Y in viewport pixels |
| `click:X:Y` | Move there, then press and release the left button |
| `shot:NAME` | Write `<out-dir>/NAME.png` |
| `state` | Print one JSON line of the session state |

**Frame counts are physics frames, so 60 is one second of game time**, whatever the renderer is doing. An unknown action name fails the run rather than being skipped silently, so a typo is an error and not a mysteriously inert step.

Actions per game, from each `project.godot`. Menus in every game also answer the built-in `ui_up`, `ui_down`, `ui_left`, `ui_right`, `ui_accept` and `ui_cancel`.

| Game | Actions |
| --- | --- |
| leap | `move_left move_right jump dash pause restart` |
| orb-run | `move_forward move_back move_left move_right jump sprint dash look_left look_right look_up look_down pause restart next_sector` |
| shift | `move_up move_down move_left move_right undo redo restart hint menu next_level mute` |
| swarm | `move_up move_down move_left move_right aim_up aim_down aim_left aim_right fire dash pause restart` |
| cascade | `move_up move_down move_left move_right pop hint raise pause restart next_level` |
| shellkeep | `move_forward move_back move_left move_right turn_left turn_right sprint terminal restart` |

How each game boots, which decides the first step of a drive:

| Game | Boots into | To start playing |
| --- | --- | --- |
| swarm | The title, over a **paused** session | `tap:fire` |
| leap | The level select, over a **paused** session | `tap:ui_accept` plays the highlighted level |
| cascade | The title, over a **paused** session | `tap:ui_accept` (Journey), then `tap:ui_accept` again on the level map |
| orb-run | The next unbeaten sector, already playing | nothing |
| shift | The next unsolved level, already playing | nothing (`tap:menu` opens the level select) |
| shellkeep | The prompt, with the world held still | nothing a step can do: it is played by typing (see the gotcha below) |

### Reading the result

`state` prints a line you can parse instead of squinting at a screenshot. The first seven keys come from the framework session; the rest are whatever the game's `Game.debug_state()` adds, in its own vocabulary:

```
[driver] state {"checkpoint":-1,"deaths":0,"elapsed":2.0,"gems":0,"goal":19,"hearts":3,"keys":0,"level":"level_1","progress":3,"score":150,"state":1,"state_name":"PLAYING","time_left":0.0}
```

That one is the proof the drive worked: running right in Leap took `progress` from 0 to 3 coins and `score` to 150. **Look at the PNG as well** — a game that renders a black frame still reports a healthy session.

Exit code is 0 only if every step ran and every screenshot was written.

## Run (human path)

```bash
tools/run.sh leap                  # a real window, close it to stop
tools/godot_ai.sh edit leap        # the editor, with the MCP bridge live
```

Both are useless without a display. `HEADLESS=1 tools/run.sh leap` boots for 120 frames with no renderer, which is what `tools/smoke.sh` wraps.

The driver's host mode is the same thing with a script at the controls:

```bash
GODOTGO_DRIVE_HOST=1 .claude/skills/run-godotgo/drive.sh shift 'tap:move_right,wait:15,shot:host-shift,state'
```

It picks the Wayland display driver by itself when the session offers no X11, never leaves the pointer captured (a first-person game would otherwise take the pointer of whoever is at the machine), and is killed after `GODOTGO_DRIVE_TIMEOUT` seconds (60 by default, 0 for never). `GODOTGO_DRIVE_SCENE=res://scenes/x.tscn` drives a scene other than the main one, on either path.

## Test

The gate, unchanged by any of this:

```bash
tools/verify.sh            # pins, check, test, smoke - every project
tools/verify.sh leap       # one project
tools/docker.sh verify     # the same, in the container CI uses
```

## Gotchas

- **`Input.action_press()` does not reach `_unhandled_input`.** It only moves
the polled state that `is_action_pressed()` reads. A game that takes its moves as events sat at "Moves 0" through a whole run of taps while reporting success. `driver.gd` sends an `InputEventAction` through `Input.parse_input_event()` *and* sets the polled state, which covers both styles.
- **A paused session is not a broken one.** Swarm, Leap and Cascade start their
session at boot and pause it behind a menu, so `state` reports `PAUSED` and nothing moves until the first step dismisses the menu (see the boot table).
- **Pointer steps are viewport pixels, and need a game that listens for them.**
`mouse:` and `click:` send the events a real mouse would, mapped through the window's stretch so the same numbers work in a window, under Xvfb and headless. A game that follows the pointer from `InputEventMouseMotion` (Swarm's aim, Cascade's hover, every menu) sees them everywhere. A game that polls `get_global_mouse_position()` instead only sees them where a program may move the real cursor: X11 and Xvfb allow it, Wayland does not.
- **A screenshot must wait for the frame it means to photograph.** Capturing
from inside a process frame gets the *previous* frame, or nothing at all. `driver.gd` awaits `RenderingServer.frame_post_draw` before reading the viewport.
- **Do not photograph the first frames.** The window is still being sized and
the game's `_ready` work has not run, so you get a black rectangle that looks exactly like a crash. `--settle=30` (the default) is enough.
- **Frames are not wall-clock.** Under Xvfb with no vsync the engine free-runs
at roughly 150 fps, so counting *rendered* frames made `press:move_right:90` last 0.6 s rather than 1.5 s. The driver counts physics frames instead.
- **`driver.gd` lives outside every Godot project**, so `res://` cannot address
it. It is passed to `--script` as an absolute filesystem path, which Godot accepts. Do not move it into a project to "fix" this — it is shared by every game, and this is why `drive.sh` builds `/workspace/...` paths for the container.
- **Screenshot size is the project's viewport, not the Xvfb screen.** Xvfb runs
at 1280x720; leap, shift, swarm and cascade produce 960x540 because that is their configured viewport. Only orb-run and shellkeep are 1280x720.
- **Orb Run's camera turns with actions.** `look_left`, `look_right`, `look_up`
and `look_down` are bound to the arrow keys and the right stick, so `press:look_left:25` turns the view; the driver sends no relative mouse motion.
- **Shellkeep is played by typing, and the driver has no verb for text.** It
boots at its prompt with the world held still, so `press:move_forward` does nothing until the prompt is left, and no step can type a command. `shot` and `state` work. To see more than the first room, play it from a script instead: everything goes through `Game.run_line("ls")`, and `games/shellkeep/port/transcript.json` lists whole sessions.
- **Shift refuses illegal moves, correctly.** `tap:move_down` into a wall
registers no move, and a tap that lands while a slide is still animating is buffered or dropped, so "3 taps, Moves 2" is the game working, not the driver failing. Leave `wait:15` between moves.
- **A host run can stall with its window open.** Now and then a window is never
presented, the engine's frame loop waits for it for ever, and the window sits on the desktop. It is not the game: the identical run works the next time. This is what the 60 second limit is for; a hand-rolled windowed run should be wrapped in `timeout` for the same reason.
- **A state the steps cannot reach needs a script.** A late level, a boss, a
panel that only appears on a win: write a `SceneTree` script that sets the situation up and saves `root.get_texture().get_image()`, and run it with `tools/godot.sh --path games/<slug> --audio-driver Dummy --script <absolute path>` (add `--display-driver wayland` where there is no X11). Such a script is compiled before the project's autoloads exist, so it must wait a frame and `load()` anything that names `Game` rather than mention it statically.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `viewport gave no image ...; is this running with --headless?` | Something added `--headless`. The dummy renderer has no pixels; drop the flag. |
| `Unable to open X display` | Xvfb had not finished creating its socket. `drive.sh` waits for `/tmp/.X11-unix/X99`; on a cold container that wait matters. On the host it means there is no X11: `drive.sh` asks for Wayland by itself, a bare `tools/godot.sh` needs `--display-driver wayland`. |
| A dozen `ALSA lib conf.c` lines and `init_output_device ... ERR_CANT_OPEN` | The image has no sound card. Harmless — Godot falls back to a dummy driver — but `--audio-driver Dummy`, which `drive.sh` passes, silences it. |
| `no such input action: X` | That action is not in this game's `project.godot`; see the table above. |
| `state` says `PAUSED` and nothing happens | The game is waiting behind its menu; see the boot table. |
| Screenshot is black | Photographed too early, or the scene really is broken. Raise `--settle`, and take a second shot later in the run to tell the two apart. |
| A host run prints `Terminated` | It hit `GODOTGO_DRIVE_TIMEOUT`. Either the steps really take longer than that, or the window stalled; run it again. |
| `framework has no main scene; drive a game instead` | `framework` is a library project. Drive `leap`, `orb-run`, `shift`, `swarm`, `cascade` or `shellkeep`. |

## The harness

- `.claude/skills/run-godotgo/drive.sh` — wraps the container, Xvfb, the lavapipe ICD and the audio flag, or the host window and its time limit. The thing you invoke.
- `.claude/skills/run-godotgo/driver.gd` — a `SceneTree` script: loads the
scene, runs the step machine, injects input, captures PNGs, prints state. Its header documents the argument and step grammar.
