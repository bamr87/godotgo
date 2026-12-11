<!-- kit: sdlc v0.1.0 · AGENTS.md is the CANONICAL agent instructions file (decision D4, UPS-AGENT-07/08). -->

# godotgo

> GodotGo's direction is to become the ultimate open home for all things Godot game-making: data, tools, resources and transparency, with one reusable framework, identical tooling for every game, and an agent-ready build-and-test loop for everyone ([constitution](docs/constitution.md) §1).

## What this repo is

GodotGo is a workspace, not a single game, and **the repository root is not a Godot project**. A project is any directory containing `project.godot`: `framework/` (the addon plus its own test suite) and each game under `games/`. Every game symlinks `addons/godotgo` to `framework/addons/godotgo`, so there is exactly one copy of the framework and a change to it is felt everywhere at once. It serves people (and agents) building small Godot games on a shared, tested core. A change is done when `tools/verify.sh` (or `tools/verify.sh <project>` while iterating) passes, and so do the tooling tests in `tests/`.

## Stack & commands

Godot 4.7.2 (GDScript), bash tooling, a stdlib-only Python asset and docs generator, and a Docker toolchain image. Quick start (the same block as the README):

```bash
tools/install_godot.sh       # fetch Godot 4.7.2 into .godot-bin (first run only)
tools/install_godot_ai.sh    # optional: the live-editor MCP addon
tools/verify.sh              # check, test and smoke-boot every project
tools/run.sh leap            # play a game
tools/new_game.sh dodge --title "Dodge"   # scaffold a new one, verified before it returns
```

Every tool takes a **project name** — the directory under `games/`, or `framework` — and omitting it means every project:

```bash
tools/verify.sh [project ...]        # pins + check + test + smoke; the gate CI runs
tools/check.sh [project] [file ...]  # import, load every .gd/.tscn/.tres in a live SceneTree, then gdlint + gdformat --check
tools/test.sh [project] [filter]     # headless suites in each project's tests/unit/
tools/smoke.sh [project]             # windowless boot of each game's main scene; fails on any error or warning
tools/run.sh <project> [scene]       # play with a window
tools/export.sh <project> [preset]   # release build (needs export templates: use tools/docker.sh export)
tools/new_game.sh <slug> --title T [--template pixel]   # scaffold from templates/blank (or pixel) and verify it
python3 tools/gen_assets.py [project]       # regenerate every placeholder sprite, sound and mesh
python3 tools/gen_framework_api.py [--check] # regenerate docs/reference/framework-api.md
python3 tools/docs_index.py --write         # regenerate the docs index in docs/README.md
python3 -m unittest discover -s tests -v    # the tests of the three generators above; no Godot needed
tools/mm.sh <file.ptex> [out]        # Material Maker export via Docker
tools/godot_ai.sh doctor|status|edit <project>   # the live-editor MCP bridge
tools/install_studio.sh [--list|--force|--uninstall] [tool ...]   # the pinned retro toolkit (tools/studio-tools.tsv)
tools/studio.sh <tool>|doctor|godot <project>|addon <importer> <project>|desktop   # run and wire it
tools/godot.sh --headless --path <project> --script res://addons/godotgo/tools/new_uid.gd   # a real uid://
tools/<script>.sh --help             # any script's usage, without running anything (godot.sh passes it to Godot)
tests/test_cli.sh                    # the scripts' command-line contract, no Godot needed; verify.sh runs it
```

A usage error (an unknown option, an option missing its value) exits 2 with the reason and the usage on stderr; [tools/README.md](tools/README.md#command-line) has the whole contract.

The same scripts run in the container CI uses, which needs nothing but Docker:

```bash
tools/docker.sh build                # build the toolchain image
tools/docker.sh verify [project]     # the gate, in the container
tools/docker.sh export <project>     # needs WITH_EXPORT_TEMPLATES=1 at build time
tools/docker.sh mm-build             # rebuild the Material Maker image (it embeds the engine)
tools/docker.sh shell | mcp | mm
```

Optional lint and format: `python3 -m venv .venv && .venv/bin/pip install "gdtoolkit==4.*"`. `tools/check.sh` finds it there or on `PATH` and skips those stages when neither exists.

## Layout

| Path | What it is |
| --- | --- |
| `framework/` | The shared addon (`addons/godotgo`) plus its own test suite |
| `games/orb-run/` | 3D first-person collect-and-escape |
| `games/leap/` | 2D platformer, levels authored as ASCII text |
| `games/swarm/` | 2D arena shooter: pooled bullets, state-machine enemies, seeded waves |
| `games/shift/` | Grid puzzle: pure-logic core, undo, saved progress, no physics |
| `games/cascade/` | Collapse puzzle: pooled tile views, a board state machine, levels from ASCII or a seed |
| `games/shellkeep/` | 3D dungeon crawl that teaches the command line: a shell and filesystem as pure logic, rooms drawn from data, a port kit in `port/` |
| `templates/blank/` | What `tools/new_game.sh` copies to start a new game |
| `templates/pixel/` | The retro action-RPG template (`--template pixel`): pixel-perfect settings pinned by `test_pixel_contract.gd` |
| `tools/` | The project-aware scripts above ([tools/README.md](tools/README.md)) |
| `tests/` | The tooling's own tests, no Godot needed: `test_cli.sh` (the tools' command-line contract, run against stand-in engines in a scratch copy of `tools/`) and `test_tools.py` (stdlib `unittest`: the asset, docs-index and API generators, run by `ci.yml`'s `standard` job) |
| `docker/` | The toolchain image and the Material Maker image |
| `docs/` | Framework guide, generated API reference, game authoring, AI development, verification matrix ([docs/README.md](docs/README.md)) |
| `features/`, `verify/` | The fleet feature index and verification scenarios |
| `.claude/` | Settings, the edit hook, subagents and skills |
| `vendor/` | Third-party addons fetched by an installer (gitignored) |
| `.studio-bin/` | The retro toolkit's apps and launchers from `tools/install_studio.sh` (gitignored); see [docs/retro-studio.md](docs/retro-studio.md) |

What each sample game proves about the framework is in [docs/verification.md](docs/verification.md).

## Conventions

- **Backlog of record:** GitHub Issues with the fleet labels (`.github/sdlc.yml`, `backlog.mode: issues`). Pick up issues labelled `agent:ready`; never touch `agent:hold` or `human-review`.
- **Definition of Done:** `tools/verify.sh` green for every project you touched, `python3 -m unittest discover -s tests -v` green, docs updated, and the fleet default pull-request checklist (this repo has no `.github/pull_request_template.md`, so the owner's default applies).
- **Decisions:** ADRs in `docs/adr/NNNN-slug.md`, indexed in `docs/adr/README.md`. Add one for anything hard to reverse.
- **Commits:** Conventional Commits (`feat fix docs style refactor test chore perf ci build`). The PR title is the squash subject.
- **Branches:** `feature/`, `fix/`, `docs/`, `refactor/`, `test/` or `chore/` off `main`.
- **Changelog:** `CHANGELOG.md` is written by release-please (`release.yml`) from the PR titles. Never edit it, or a version number, by hand.
- **Markdown and commit hooks:** Markdown is one paragraph per line: `python3 tools/unwrap-prose.py --write` fixes it, and the `markdown-oneline` workflow pushes that fix to a pull request's branch itself. `pre-commit install` once per clone runs `.pre-commit-config.yaml` before each commit, and `pre-commit run --all-files` must pass. `tools/unwrap-prose.py`, like `tools/docs_index.py`, is vendored byte-identical from the hub and never edited here.
- **Never:** push to `main` directly, commit lockfiles or secrets, suppress type errors, leave empty exception handlers, or edit generated files by hand (`docs/reference/framework-api.md`, the docs-index span, the assets `tools/gen_assets.py` writes).

## Engine and toolchain rules

- **One engine pin.** The version lives once, as `GODOTGO_GODOT_VERSION` in `tools/lib.sh`. `tools/install_godot.sh` fetches it into `.godot-bin/` (gitignored), `tools/docker.sh` passes it to the image build, and the CI action reads it from the same variable. Bumping the engine means editing that one line, running the installer, and rebuilding both images (`tools/docker.sh build`, `tools/docker.sh mm-build`); every project declares the matching `config/features` level.
- `tools/godot.sh` resolves `$GODOT_BIN`, then `.godot-bin/godot`, then `godot` on `PATH` and the macOS app bundles.
- **Never use `godot --check-only`.** It cannot resolve autoload singletons, and on macOS it exits 0 even for parse errors. `framework/addons/godotgo/tools/check_scripts.gd` loads files inside a live `SceneTree` instead; `tools/check.sh` and the edit hook both call it.
- macOS ships bash 3.2 and no `timeout`; every script is written for that. `tests/test_cli.sh` passes under `/bin/bash` 3.2 and bounds each run with `perl -e 'alarm N; exec @ARGV'` instead.
- `tools/verify.sh` opens with a `pins` stage: every place that names the engine (both Dockerfiles, compose, each `config/features`) must agree with `GODOTGO_GODOT_VERSION`, the installed Godot AI addon must match `GODOTGO_GODOT_AI_VERSION`, no `project.godot` may reference an autoload or editor plugin that is not on disk, and `tests/test_cli.sh` must pass. It also warns (without failing) when `docs/reference/framework-api.md` is stale.

## Verification loop

- A `PostToolUse` hook (`.claude/hooks/gd-check.sh`) loads every `.gd`, `.tscn` and `.tres` you write in the project that owns it and blocks with Godot's own output on failure. It re-imports first when a file introduces a new `class_name`.
- Run `tools/verify.sh` before declaring work done. The `godot-qa` subagent runs exactly that; `gdscript-reviewer` gives a read-only review.
- `Could not find base class` or `Identifier not declared` for a framework class means that project has not been imported since the addon changed: run `tools/godot.sh --headless --path <project> --import` once, then re-check.
- `tools/smoke.sh` waits for the `[godotgo] session start` line that `Session.start()` prints; don't remove it. It filters Godot's dummy-renderer `RID allocations ... were leaked at exit` message and nothing else.
- Tests run headless: anything the dummy DisplayServer cannot do, such as mouse capture, must `skip(reason)` when `is_headless()`.

## Framework and game code

The framework's classes are `Session` (the round lifecycle; each game registers a subclass as the autoload **`Game`** and adds only its own vocabulary), `SaveSystem`, `ObjectPool`, `StateMachine`, `Rng`, `TextGrid`, `Shake`, `SoundBank`, `Fx`, `Parallax`, `MaterialMakerLoader`, `DebugOverlay` and the `GodotGoTest` runner. Why each exists is [docs/framework.md](docs/framework.md); every member is in the generated [docs/reference/framework-api.md](docs/reference/framework-api.md); the `framework` skill is the quick summary. How a game is shaped is [docs/authoring-games.md](docs/authoring-games.md).

- **Where code belongs:** in the framework if two games would otherwise write it and it can be tested without a scene; in the game otherwise. Changing the framework means updating `framework/tests/unit/` in the same edit, and `tools/verify.sh framework` is the gate. Do not weaken the framework to suit one game.
- **Doc comments are the API reference.** Public framework members carry `##` doc comments; after changing one, run `python3 tools/gen_framework_api.py` and commit the result.
- **Sidecars:** Godot 4.4+ writes a `.gd.uid` next to every script and `.import` files next to every asset. Commit them. Never commit `.godot/`.
- **Hand-written `.tscn`/`.tres`** need a real `uid://` from `new_uid.gd`. A generated one is 13 characters or fewer; longer invented values are silently accepted through 64-bit wraparound and then rewritten the first time the editor saves. `load_steps` equals the number of `ext_resource` plus `sub_resource` entries, plus one.
- **Placeholder art is generated, never drawn:** `tools/gen_assets.py` writes every placeholder sprite, sound effect and mesh, byte-identically on every machine, and CI fails if the committed files differ from a fresh run. Add a new game's placeholders as a `@project` function there. A game may also commit **authored** assets (drawn, composed, recorded or AI-generated) like any other file; `gen_assets.py` never writes them and its check ignores them ([amendment 0003](docs/amendments/0003-authored-and-ai-assets.md)). Keep each one's editable source beside its export where you can.
- **GDScript style:** tabs, static typing (`:=`, typed parameters and returns), `&"name"` for actions and signals, `^"Path"` for node paths, `@export_range` for tunables, `get_node_or_null` where absence is legal, `##` doc comments on public members.
- **Member order** (enforced by `gdlint`): signals, constants, exports, public vars, private vars, `@onready` vars, then methods. `StringName` arrays sort by hash rather than text, so sort on `String(a) < String(b)` when order matters.
- **Physics layers** are the same in every game: 1 `world`, 2 `player`, 3 `pickups`, 4 `triggers`, game-specific layers from 5 up. Declare them in `project.godot` `[layer_names]` before using them.
- **Studio tools are pinned like the engine.** Every one is a row in `tools/studio-tools.tsv` with its SHA-256; bump version, URL and checksum together. A Godot importer a game depends on is copied into that game with `tools/studio.sh addon` (committed, with `VENDORED.txt`), never linked, because CI must be able to import its maps.
- Values sampled after `move_and_slide()` have already been zeroed by the slide; read landing speed before the call, as both character controllers do.

## AI integration and the live-editor bridge

`tools/claude.sh fix|build|improve|review|new` drives Claude Code non-interactively against any project and always finishes with `tools/verify.sh`, re-feeding failures until the gate passes or the attempt budget runs out. It authenticates with `CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token` (falling back to an interactive login), restricts shell access to this workspace's own scripts, and `--dry-run` prints the prompt without spending anything. `.mcp.json` registers `godot` (host engine), `godot-docker` (inside the container under Xvfb; project paths are `/workspace/games/<slug>`) and `godot-ai` (a running editor). Setup, options and the workflows are in [docs/ai-development.md](docs/ai-development.md).

[Godot AI](https://github.com/hi-godot/godot-ai) (MIT, pinned as `GODOTGO_GODOT_AI_VERSION`) is the one non-headless piece. Its rules:

- **Optional, never a build input.** `tools/install_godot_ai.sh` fetches the release, verifies its SHA-256, unpacks one copy into `vendor/godot_ai` and symlinks it into every project. `vendor/` and the `addons/godot_ai` symlinks are gitignored, and the framework loads Godot AI's classes by path rather than by `class_name`, so every project parses, tests and verifies identically on a machine that has never installed it.
- **Launch the editor only through `tools/godot_ai.sh edit <project>`.** It needs `uv`, only one editor can serve the bridge at a time (Godot keeps EditorSettings per install, not per project), and the wrapper exports `GODOT_AI_DISABLE_TELEMETRY=1` because the editor plugin's telemetry setting defaults to on; telemetry stays off unless `GODOTGO_AI_TELEMETRY=1`. Launching the editor any other way on a wired project (a bare `tools/godot.sh --editor`) sends usage data.
- **Never commit the plugin lines.** Enabling the plugin edits the tracked `project.godot`, so the installer does not; `tools/godot_ai.sh edit` adds the enable line for the session and removes it afterwards, along with the `_mcp_game_helper` autoload Godot AI writes for itself. After an interrupted session `tools/verify.sh` fails on the dangling reference and `tools/install_godot_ai.sh --uninstall` clears it.
- **Never edit anything under `vendor/`.** The workspace extends the addon through its published `McpToolRegistry` API: `framework/addons/godotgo/mcp/` publishes `godotgo_verify`, `godotgo_test`, `godotgo_check`, `godotgo_projects` and `godotgo_framework_api`, and `framework/tests/unit/test_mcp_bridge.gd` runs their specs through Godot AI's own validator when it is installed and skips when it is not.

## Fleet context

Member of the bamr87 fleet, vendored as the submodule `projects/godotgo` of [bamr87/bamr87](https://github.com/bamr87/bamr87): commit and push here first; the hub bumps its pointer afterwards. The standards live in the hub's [specs/](https://github.com/bamr87/bamr87/tree/main/specs) (the Universal Project Standard); this repo's SDLC declaration is `.github/sdlc.yml`. What acts on it:

- `ci.yml` calls the hub's shared gate, `standard-ci.yml@v2` (its `standard` job runs the tooling tests in `tests/`), verifies every project in parallel in the container, and fails if regenerated assets differ from the committed ones; `conformance.yml` and `verify.yml` call the hub's shared checks; `release.yml` runs release-please.
- `claude.yml` answers `@claude` from an owner, member or collaborator, `claude-code-review.yml` reviews pull requests (kill switch: repository variable `CLAUDE_CODE_REVIEW_ENABLED=false`), and `claude-improve.yml` runs weekly or on demand, improves one project and opens a pull request (kill switch: repository variable `CLAUDE_IMPROVE_ENABLED=false`). All three are built to the hub's harness standard (`_data/fleet.yml` `harnesses.standard`): an exact model, a dollar cap, a timeout, and the credential the repository variable `CLAUDE_AUTH_ORDER` names first (`CLAUDE_CODE_OAUTH_TOKEN` only for now; `ANTHROPIC_API_KEY` is disabled). The review and the improvement run check for a credential in a `preflight` job first and, without one, skip green with a warning instead of failing.
- The hub's fleet loops (fleet-pulse doctor, issue pipeline, standardization fan-outs) open pull requests here; none of them merges.
- `markdown-oneline.yml`, seeded by the hub's prose kit, holds Markdown to one paragraph per line: on a pull request from this repository it unwraps wrapped prose and pushes the fix to the branch itself, and it fails only where it cannot push (a fork, or a push to `main`). Change it only through the hub kit (`tools/fanout.sh --kit prose --upgrade`).

## Standard deviations

none

## Governance

Read [`docs/constitution.md`](docs/constitution.md) before changing anything: it is the highest-precedence rule set here and wins over this file when they disagree. It changes only through a numbered record in [`docs/amendments/`](docs/amendments/), ratified by the maintainer merging the PR; agents propose, never merge. Every user-facing feature has a stable id in [`features/features.yml`](features/features.yml) with `status`, location and the PRD requirement ids it serves; the PRD's "Feature catalog" block is generated from it (`python3 <bamr87/bamr87>/tools/governance_lint.py prd-sync . --write`; check with `… check .`). Never hand-edit that block or `CHANGELOG.md`.
