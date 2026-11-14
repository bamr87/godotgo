# ADR 0003 — A pinned retro studio toolkit installed into the workspace

- **Status**: proposed
- **Date**: 2026-11-13
- **Deciders**: maintainer (on merge); proposed by Claude Code
- **Related**: [docs/retro-studio.md](../retro-studio.md), [amendment 0003](../amendments/0003-authored-and-ai-assets.md), PRD FR6, FR7

## Context

The pilot is a retro, pixelated top-down action RPG. Godot covers the engine, but a game like that also needs a pixel editor, a tile or level editor, a chiptune tracker and a sound-effect generator, plus importers that bring maps into Godot. The workstation runs SteamOS, whose root filesystem is read-only and replaced on every update, and Claude Code runs there inside the VS Code Flatpak. Tools installed by hand drift between machines and versions, and nothing would prove they still start.

## Decision

- Pin every tool in one manifest, `tools/studio-tools.tsv`: version, URL, SHA-256, licence, kind and entry point.
- `tools/install_studio.sh` fetches each into the gitignored `.studio-bin/` (apps) or `vendor/` (Godot addons), refuses any download whose checksum does not match, extracts AppImages so they need no FUSE, and writes a launcher per tool. Nothing is written outside the workspace.
- `tools/studio.sh` launches tools (on the host when called from a Flatpak sandbox), runs a headless start check (`doctor`), writes opt-in menu entries for Steam, and copies a pinned Godot importer into a game.
- Importers are **copied** into a game, with a provenance note, rather than linked: a game whose maps need an importer cannot be verified or exported without it.
- A second scaffold template, `templates/pixel`, carries the pixel-perfect project settings and pins them with a test.
- The kit holds three prototyping engines (LÖVE, TIC-80, Pyxel). They are installed and launchable, but the gate (`tools/verify.sh`) remains Godot-only until an engine adapter is designed.

## Consequences

**Positive**

- One command gives any Linux workstation the same toolkit, verified against upstream digests, and one more removes it.
- The SteamOS root stays untouched, and everything survives OS updates because it lives in `$HOME`.
- Bumping a tool is a reviewed one-line diff.

**Negative**

- About 1.2 GB per checkout, and Linux x86_64 only.
- Three pins (LDtk, LÖVE, the LDtk importer) are trust-on-first-use, because those releases publish no digest.
- Launchers hold absolute paths, so a moved checkout needs `tools/install_studio.sh --force`.
- Upstream releases do not track the workspace's engine pin; the LDtk importer dates from Godot 4.3 and is only known to load on 4.7.

## Alternatives considered

- **Flatpaks from Flathub** — no pinning or checksums under the workspace's control, several tools are missing or unofficial there, and the Flatpak Godot editor would not match the engine pin.
- **A distrobox with distribution packages** — versions follow the distribution, not the manifest, and it adds a container to start before every tool.
- **Docker images per tool** — GUI tools in containers need display, GPU and audio passthrough for little gain.
- **Linking importers into games like `godot_ai`** — that works for an optional editor aid, but importers are build inputs, and a link to a gitignored tree breaks CI.

## Supersedes / Superseded by

None.
