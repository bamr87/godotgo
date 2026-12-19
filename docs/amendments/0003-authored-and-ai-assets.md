# 0003 — Allow authored and AI-generated art in games

- **Status:** proposed
- **Date:** 2026-11-13
- **Proposed by:** Claude Code, at the maintainer's request to turn the workspace into a retro game studio
- **Ratified by:**
- **Affects:** constitution §2 (the generated-assets invariant); PRD non-goals, FR4; GODOTGO-004, GODOTGO-007
- **Supersedes:** none
- **Related:** [ADR 0003](../adr/0003-retro-studio-toolkit.md), [docs/retro-studio.md](../retro-studio.md)

## Context

The invariant "placeholder art is generated, never drawn" keeps the sample games reproducible and keeps CI's byte-for-byte asset check meaningful. A shipped retro RPG, though, is mostly hand-made pixel art, music and sound, and the planned PerfectPixel import (FR4) brings in AI-generated sprite sheets that are not byte-reproducible. As written, the invariant forbids both, so the pilot game cannot be committed.

## Amendment

Replace the invariant in §2 with:

> - Placeholder art is generated, never drawn: `tools/gen_assets.py` writes every placeholder sprite, sound effect and mesh, byte-identically on every machine, and CI fails if the committed files differ from a fresh run. A game may also carry **authored** assets (drawn, composed, recorded or AI-generated); they are committed like any other file, are never written by `tools/gen_assets.py`, and are not part of its byte-for-byte check. _(AGENTS.md)_

## Consequences

- The sample games and the templates are unchanged and still fully generated, so CI's byte-for-byte check keeps its meaning for them.
- Any game can commit hand-made or AI-generated sprites, tiles, music and sound with no extra ceremony.
- No record of who made each authored asset or how is required. Keeping editable sources (`.pxo`, `.ase`, `.ldtk`, `.fur`) next to the exports and crediting an asset whose licence asks for it are good practice, not rules; a later amendment can tighten this before a commercial release if store disclosure or licensing needs it.
- Made in the same change: AGENTS.md's "Placeholder art is generated, never drawn" bullet and the PRD non-goal "Hand-drawn art" now say the same thing.
