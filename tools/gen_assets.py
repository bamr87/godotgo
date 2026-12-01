#!/usr/bin/env python3
"""Generate every placeholder asset in the workspace, deterministically.

The sample games ship no hand-drawn art or recorded audio. Their sprites,
sound effects, meshes and material fixtures are produced here from code, so the
repository stays small, the files are byte-identical on every machine, and an
agent can regenerate or restyle them without a binary editor.

Usage:
    python3 tools/gen_assets.py            # every project
    python3 tools/gen_assets.py leap       # one project
    python3 tools/gen_assets.py --list     # what would be written

Only the Python standard library is used.
"""

from __future__ import annotations

import math
import os
import random
import struct
import sys
import wave
import zlib
from typing import Callable

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RATE = 22050

#: Files written by the current run, in call order.
WRITTEN: list[str] = []

# --------------------------------------------------------------------------- #
# encoders
# --------------------------------------------------------------------------- #


def write_wav(path: str, samples: list[float]) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    frames = b"".join(
        struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples
    )
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(frames)
    WRITTEN.append(path)


def _png_chunk(kind: bytes, data: bytes) -> bytes:
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    )


Pixel = tuple[int, int, int, int]


def write_png(path: str, width: int, height: int, shader: Callable[[int, int], Pixel]) -> None:
    """Writes an RGBA PNG whose pixels come from shader(x, y)."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    rows = []
    for y in range(height):
        row = bytearray([0])  # filter type 0
        for x in range(width):
            r, g, b, a = shader(x, y)
            row += bytes((r & 255, g & 255, b & 255, a & 255))
        rows.append(bytes(row))
    png = b"\x89PNG\r\n\x1a\n"
    png += _png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += _png_chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
    png += _png_chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)
    WRITTEN.append(path)


# --------------------------------------------------------------------------- #
# drawing helpers
# --------------------------------------------------------------------------- #


def solid(color: Pixel) -> Callable[[int, int], Pixel]:
    return lambda x, y: color


def disc(size: int, color: Pixel, edge: Pixel | None = None) -> Callable[[int, int], Pixel]:
    """A filled circle with a soft shaded edge, transparent outside."""
    c = (size - 1) / 2.0
    radius = size / 2.0 - 0.5
    edge = edge or tuple(max(0, v - 60) for v in color[:3]) + (color[3],)  # type: ignore[assignment]

    def shader(x: int, y: int) -> Pixel:
        d = math.hypot(x - c, y - c)
        if d > radius:
            return (0, 0, 0, 0)
        t = d / radius
        if t > 0.72:
            return edge  # type: ignore[return-value]
        # cheap top-left highlight
        lift = max(0.0, 1.0 - math.hypot(x - c * 0.6, y - c * 0.6) / radius) * 60
        return tuple(min(255, int(v + lift)) for v in color[:3]) + (color[3],)  # type: ignore[return-value]

    return shader


def rounded_box(size: int, color: Pixel, radius: int = 3, outline: Pixel | None = None):
    outline = outline or tuple(max(0, v - 70) for v in color[:3]) + (255,)  # type: ignore[assignment]

    def shader(x: int, y: int) -> Pixel:
        cx = min(x, size - 1 - x)
        cy = min(y, size - 1 - y)
        if cx < radius and cy < radius:
            if math.hypot(radius - cx, radius - cy) > radius + 0.5:
                return (0, 0, 0, 0)
        if cx == 0 or cy == 0:
            return outline  # type: ignore[return-value]
        return color

    return shader


def triangle_up(size: int, color: Pixel) -> Callable[[int, int], Pixel]:
    def shader(x: int, y: int) -> Pixel:
        half = (y + 1) / 2.0
        return color if abs(x - (size - 1) / 2.0) <= half else (0, 0, 0, 0)

    return shader


def brick(size: int, base: Pixel, mortar: Pixel) -> Callable[[int, int], Pixel]:
    def shader(x: int, y: int) -> Pixel:
        row = y // (size // 2)
        offset = (size // 2) * (row % 2)
        if y % (size // 2) == 0 or (x + offset) % size == 0:
            return mortar
        shade = -8 if (x + y) % 7 == 0 else 0
        return tuple(max(0, v + shade) for v in base[:3]) + (base[3],)  # type: ignore[return-value]

    return shader


def flagstone(size: int, base: Pixel, mortar: Pixel) -> Callable[[int, int], Pixel]:
    """Square paving slabs `size` pixels across, each a slightly different shade."""

    def shader(x: int, y: int) -> Pixel:
        if x % size == 0 or y % size == 0:
            return mortar
        tile = (x // size) * 7 + (y // size) * 13
        shade = (tile * 37) % 23 - 11
        if (x * 5 + y * 11) % 17 == 0:
            shade -= 9
        return tuple(max(0, min(255, v + shade)) for v in base[:3]) + (base[3],)  # type: ignore[return-value]

    return shader


def ring(size: int, color: Pixel, thickness: float = 2.5) -> Callable[[int, int], Pixel]:
    c = (size - 1) / 2.0
    outer = size / 2.0 - 0.5

    def shader(x: int, y: int) -> Pixel:
        d = math.hypot(x - c, y - c)
        return color if outer - thickness <= d <= outer else (0, 0, 0, 0)

    return shader


TRANSPARENT: Pixel = (0, 0, 0, 0)


def over(top: Pixel, bottom: Pixel) -> Pixel:
    """`top` alpha-blended onto `bottom`."""
    ta = top[3] / 255.0
    if ta >= 1.0:
        return top
    if ta <= 0.0:
        return bottom
    ba = bottom[3] / 255.0
    out = ta + ba * (1.0 - ta)
    if out <= 0.0:
        return TRANSPARENT
    mixed = tuple(
        int(round((top[i] * ta + bottom[i] * ba * (1.0 - ta)) / out)) for i in range(3)
    )
    return mixed + (int(round(out * 255)),)  # type: ignore[return-value]


def layer(*shaders: Callable[[int, int], Pixel]) -> Callable[[int, int], Pixel]:
    """Stacks shaders, the first at the bottom, blending each over the ones below."""

    def shader(x: int, y: int) -> Pixel:
        pixel = TRANSPARENT
        for s in shaders:
            pixel = over(s(x, y), pixel)
        return pixel

    return shader


def shift(shader: Callable[[int, int], Pixel], dx: int, dy: int) -> Callable[[int, int], Pixel]:
    """Moves a shader's picture by (dx, dy) pixels."""
    return lambda x, y: shader(x - dx, y - dy)


def scaled(shader: Callable[[int, int], Pixel], factor: int) -> Callable[[int, int], Pixel]:
    """Enlarges a shader's picture by a whole factor with hard pixel edges."""
    return lambda x, y: shader(x // factor, y // factor)


def clipped(shader: Callable[[int, int], Pixel], width: int, height: int):
    """Limits a shader to a width x height box; everything outside is transparent."""

    def clip(x: int, y: int) -> Pixel:
        return shader(x, y) if 0 <= x < width and 0 <= y < height else TRANSPARENT

    return clip


def shade(color: Pixel, amount: int) -> Pixel:
    """A colour made lighter (positive) or darker (negative), alpha untouched."""
    return tuple(max(0, min(255, v + amount)) for v in color[:3]) + (color[3],)  # type: ignore[return-value]


def glow(size: int, color: Pixel, falloff: float = 2.0) -> Callable[[int, int], Pixel]:
    """A soft radial light: full alpha in the middle, fading to nothing at the
    rim. Bullets, lamps, particles and anything else that should look lit."""
    c = (size - 1) / 2.0
    radius = size / 2.0

    def shader(x: int, y: int) -> Pixel:
        t = math.hypot(x - c, y - c) / radius
        if t >= 1.0:
            return TRANSPARENT
        return color[:3] + (int(color[3] * (1.0 - t) ** falloff),)  # type: ignore[return-value]

    return shader


def polygon(points: list[tuple[float, float]], color: Pixel) -> Callable[[int, int], Pixel]:
    """A filled polygon from corner coordinates in pixels (even-odd rule)."""

    def shader(x: int, y: int) -> Pixel:
        px, py = x + 0.5, y + 0.5
        inside = False
        j = len(points) - 1
        for i in range(len(points)):
            xi, yi = points[i]
            xj, yj = points[j]
            if (yi > py) != (yj > py) and px < (xj - xi) * (py - yi) / (yj - yi) + xi:
                inside = not inside
            j = i
        return color if inside else TRANSPARENT

    return shader


def diamond(size: int, color: Pixel, outline: Pixel | None = None) -> Callable[[int, int], Pixel]:
    c = (size - 1) / 2.0
    edge = outline or shade(color, -70)

    def shader(x: int, y: int) -> Pixel:
        d = abs(x - c) + abs(y - c)
        if d > c + 0.5:
            return TRANSPARENT
        if d > c - 1.0:
            return edge
        return shade(color, 45) if x - c + y - c < -c * 0.35 else color

    return shader


def star(size: int, color: Pixel, points: int = 5, inner: float = 0.45) -> Callable[[int, int], Pixel]:
    c = size / 2.0
    corners = []
    for i in range(points * 2):
        radius = c - 0.5 if i % 2 == 0 else (c - 0.5) * inner
        angle = -math.pi / 2 + math.pi * i / points
        corners.append((c + radius * math.cos(angle), c + radius * math.sin(angle)))
    return polygon(corners, color)


def heart(size: int, color: Pixel) -> Callable[[int, int], Pixel]:
    def shader(x: int, y: int) -> Pixel:
        nx = (x + 0.5) / size * 2.6 - 1.3
        ny = 1.25 - (y + 0.5) / size * 2.5
        value = (nx * nx + ny * ny - 1.0) ** 3 - nx * nx * ny * ny * ny
        if value > 0.0:
            return TRANSPARENT
        return shade(color, 50) if nx < -0.25 and ny > 0.35 else color

    return shader


def arrow(size: int, color: Pixel, direction: str = "right") -> Callable[[int, int], Pixel]:
    """A chunky arrow pointing right, left, up or down."""
    s = float(size)
    right = [
        (s * 0.1, s * 0.36),
        (s * 0.52, s * 0.36),
        (s * 0.52, s * 0.14),
        (s * 0.94, s * 0.5),
        (s * 0.52, s * 0.86),
        (s * 0.52, s * 0.64),
        (s * 0.1, s * 0.64),
    ]
    turn = {
        "right": lambda px, py: (px, py),
        "left": lambda px, py: (s - px, py),
        "down": lambda px, py: (py, px),
        "up": lambda px, py: (py, s - px),
    }[direction]
    return polygon([turn(px, py) for px, py in right], color)


def gradient_v(height: int, top: Pixel, bottom: Pixel) -> Callable[[int, int], Pixel]:
    """A vertical blend from `top` to `bottom`: skies and backdrops."""

    def shader(x: int, y: int) -> Pixel:
        t = max(0.0, min(1.0, y / max(1, height - 1)))
        return tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(4))  # type: ignore[return-value]

    return shader


def checker(cell: int, a: Pixel, b: Pixel) -> Callable[[int, int], Pixel]:
    return lambda x, y: a if (x // cell + y // cell) % 2 == 0 else b


def speckle(base: Pixel, variance: int, seed: int) -> Callable[[int, int], Pixel]:
    """A flat colour broken up by per-pixel noise: dirt, stone, metal plate.
    The noise is a hash of the position, so the tile is the same every run."""

    def shader(x: int, y: int) -> Pixel:
        n = (x * 374761393 + y * 668265263 + seed * 2246822519) & 0xFFFFFFFF
        n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
        n ^= n >> 16
        return shade(base, n % (2 * variance + 1) - variance)

    return shader


def outlined(shader: Callable[[int, int], Pixel], color: Pixel) -> Callable[[int, int], Pixel]:
    """Draws `color` on every transparent pixel that touches an opaque one,
    which is what makes a small sprite readable against any background."""

    def out(x: int, y: int) -> Pixel:
        here = shader(x, y)
        if here[3] > 0:
            return here
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            if shader(x + dx, y + dy)[3] > 0:
                return color
        return TRANSPARENT

    return out


def sprite(rows: list[str], palette: dict[str, Pixel]) -> Callable[[int, int], Pixel]:
    """Pixel art written as text: one character per pixel, looked up in
    `palette`. A dot, a space or any character missing from the palette is
    transparent.

        sprite(["..XX..", ".XooX.", "XooooX"], {"X": DARK, "o": LIGHT})
    """
    height = len(rows)

    def shader(x: int, y: int) -> Pixel:
        if y < 0 or y >= height or x < 0 or x >= len(rows[y]):
            return TRANSPARENT
        return palette.get(rows[y][x], TRANSPARENT)

    return shader


def write_sprite(
    path: str,
    rows: list[str],
    palette: dict[str, Pixel],
    scale: int = 1,
    outline: Pixel | None = None,
) -> None:
    """Writes one text sprite. An `outline` colour adds a one-pixel border all
    round, so the image is two pixels wider and taller than the rows."""
    write_sheet(path, [rows], palette, scale, outline)


def write_sheet(
    path: str,
    frames: list[list[str]],
    palette: dict[str, Pixel],
    scale: int = 1,
    outline: Pixel | None = None,
) -> None:
    """Writes text sprites side by side as one horizontal strip, one cell per
    frame, for `Sprite2D.hframes` or an `AtlasTexture`. Every frame is padded
    to the size of the largest."""
    cell_w = max(len(row) for rows in frames for row in rows)
    cell_h = max(len(rows) for rows in frames)
    pad = 1 if outline else 0
    cell_w += 2 * pad
    cell_h += 2 * pad
    cells = []
    for rows in frames:
        art = shift(sprite(rows, palette), pad, pad)
        if outline:
            art = outlined(art, outline)
        cells.append(clipped(art, cell_w, cell_h))
    write_strip(path, cell_w * scale, cell_h * scale, [scaled(cell, scale) for cell in cells])


def write_strip(path: str, cell_w: int, cell_h: int, shaders: list[Callable[[int, int], Pixel]]) -> None:
    """Writes shaders side by side, each in its own cell_w x cell_h cell."""

    def shader(x: int, y: int) -> Pixel:
        return shaders[x // cell_w](x % cell_w, y)

    write_png(path, cell_w * len(shaders), cell_h, shader)


# --------------------------------------------------------------------------- #
# audio helpers
# --------------------------------------------------------------------------- #


def sweep(duration: float, f0: float, f1: float, decay: float, gain: float = 0.6) -> list[float]:
    n = int(RATE * duration)
    out, phase = [], 0.0
    for i in range(n):
        t = i / RATE
        phase += 2 * math.pi * (f0 + (f1 - f0) * (t / duration)) / RATE
        out.append(gain * math.exp(-t * decay) * math.sin(phase))
    return out


def thud(duration: float, freq: float, seed: int, gain: float = 0.7) -> list[float]:
    rng = random.Random(seed)
    n = int(RATE * duration)
    out = []
    for i in range(n):
        t = i / RATE
        env = math.exp(-t * 18.0)
        tone = math.sin(2 * math.pi * freq * t) * gain
        noise = (rng.random() * 2 - 1) * 0.3 * math.exp(-t * 40.0)
        out.append(env * (tone + noise))
    return out


def blip(duration: float, freq: float, decay: float, square: bool = False, gain: float = 0.5):
    n = int(RATE * duration)
    out = []
    for i in range(n):
        t = i / RATE
        wave_value = math.sin(2 * math.pi * freq * t)
        if square:
            wave_value = 1.0 if wave_value >= 0 else -1.0
        out.append(gain * math.exp(-t * decay) * wave_value)
    return out


def noise_burst(duration: float, decay: float, seed: int, gain: float = 0.5) -> list[float]:
    rng = random.Random(seed)
    n = int(RATE * duration)
    return [gain * math.exp(-(i / RATE) * decay) * (rng.random() * 2 - 1) for i in range(n)]


_NOTE_STEPS = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def note(name: str) -> float:
    """The frequency of a note written like "A4", "C#5" or "Bb3"."""
    step = _NOTE_STEPS[name[0].upper()]
    rest = name[1:]
    if rest.startswith("#"):
        step, rest = step + 1, rest[1:]
    elif rest.startswith("b"):
        step, rest = step - 1, rest[1:]
    return 440.0 * 2.0 ** ((step - 9 + (int(rest) - 4) * 12) / 12.0)


def tone(
    duration: float,
    freq: float,
    shape: str = "square",
    decay: float = 8.0,
    gain: float = 0.35,
    attack: float = 0.004,
    vibrato: float = 0.0,
    duty: float = 0.5,
) -> list[float]:
    """One pitched note. `shape` is sine, square, triangle or saw; `duty` thins
    a square wave; `vibrato` is a pitch wobble in semitones."""
    n = int(RATE * duration)
    out, phase = [], 0.0
    for i in range(n):
        t = i / RATE
        bend = 2.0 ** (vibrato * math.sin(2 * math.pi * 6.0 * t) / 12.0) if vibrato else 1.0
        phase = (phase + freq * bend / RATE) % 1.0
        if shape == "sine":
            value = math.sin(2 * math.pi * phase)
        elif shape == "triangle":
            value = 4.0 * abs(phase - 0.5) - 1.0
        elif shape == "saw":
            value = 2.0 * phase - 1.0
        else:
            value = 1.0 if phase < duty else -1.0
        envelope = min(1.0, t / attack) if attack > 0 else 1.0
        # A short linear release, so a note cut off by its duration cannot click.
        envelope *= math.exp(-t * decay) * min(1.0, (duration - t) / 0.01)
        out.append(gain * envelope * value)
    return out


def silence(duration: float) -> list[float]:
    return [0.0] * int(RATE * duration)


def seq(*tracks: list[float]) -> list[float]:
    """Tracks played one after another."""
    out: list[float] = []
    for track in tracks:
        out += track
    return out


def mix(*tracks: list[float]) -> list[float]:
    """Tracks played together. The result is as long as the longest."""
    out = [0.0] * max((len(track) for track in tracks), default=0)
    for track in tracks:
        for i, value in enumerate(track):
            out[i] += value
    return out


def delayed(track: list[float], seconds: float) -> list[float]:
    """A track that starts `seconds` late, for layering with `mix`."""
    return silence(seconds) + track


def arp(
    notes: list[str],
    step: float,
    shape: str = "square",
    decay: float = 9.0,
    gain: float = 0.3,
    ring: float = 2.0,
) -> list[float]:
    """A run of notes, each `step` seconds after the last and left ringing for
    `ring` steps: pickups, level-ups, fanfares.

        arp(["C5", "E5", "G5", "C6"], 0.07)
    """
    return mix(
        *[
            delayed(tone(step * ring, note(name), shape, decay, gain), i * step)
            for i, name in enumerate(notes)
        ]
    )


def chord(notes: list[str], duration: float, shape: str = "triangle", decay: float = 4.0, gain: float = 0.22):
    """Several notes at once."""
    return mix(*[tone(duration, note(name), shape, decay, gain) for name in notes])


def zap(duration: float, f0: float, f1: float, decay: float = 10.0, gain: float = 0.3) -> list[float]:
    """A square-wave pitch slide: lasers going down, power-ups going up."""
    n = int(RATE * duration)
    out, phase = [], 0.0
    for i in range(n):
        t = i / RATE
        phase = (phase + (f0 + (f1 - f0) * (t / duration)) / RATE) % 1.0
        release = min(1.0, (duration - t) / 0.01)
        out.append(gain * math.exp(-t * decay) * release * (1.0 if phase < 0.5 else -1.0))
    return out


def explosion(duration: float, seed: int, gain: float = 0.6) -> list[float]:
    """Noise that starts bright and closes down to a rumble, over a falling
    thump. The low-pass is a one-pole filter whose cutoff drops with time."""
    rng = random.Random(seed)
    n = int(RATE * duration)
    out, low = [], 0.0
    for i in range(n):
        t = i / RATE
        progress = t / duration
        alpha = 0.55 * (1.0 - progress) ** 2 + 0.02
        low += alpha * ((rng.random() * 2 - 1) - low)
        thump = math.sin(2 * math.pi * (95.0 - 55.0 * progress) * t) * math.exp(-t * 9.0)
        out.append((low * math.exp(-t * 4.5) * 1.6 + thump * 0.7) * min(1.0, (duration - t) / 0.02))
    # Filtered noise has no fixed ceiling, so scale the loudest sample to `gain`
    # rather than let the encoder clip it.
    peak = max((abs(v) for v in out), default=0.0) or 1.0
    return [v * gain / peak for v in out]


# --------------------------------------------------------------------------- #
# meshes
# --------------------------------------------------------------------------- #


def write_octahedron_obj(path: str, radius: float = 0.4) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    r = radius
    verts = [(0, r, 0), (r, 0, 0), (0, 0, r), (-r, 0, 0), (0, 0, -r), (0, -r, 0)]
    faces = [(1, 3, 2), (1, 4, 3), (1, 5, 4), (1, 2, 5), (6, 2, 3), (6, 3, 4), (6, 4, 5), (6, 5, 2)]
    lines = ["# GodotGo orb: octahedron generated by tools/gen_assets.py", "o Orb"]
    lines += ["v %.4f %.4f %.4f" % v for v in verts]
    for a, b, c in faces:
        va, vb, vc = (verts[i - 1] for i in (a, b, c))
        ux, uy, uz = (vb[i] - va[i] for i in range(3))
        wx, wy, wz = (vc[i] - va[i] for i in range(3))
        nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
        length = math.sqrt(nx * nx + ny * ny + nz * nz) or 1.0
        lines.append("vn %.4f %.4f %.4f" % (nx / length, ny / length, nz / length))
    for i, (a, b, c) in enumerate(faces, start=1):
        lines.append("f %d//%d %d//%d %d//%d" % (a, i, b, i, c, i))
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    WRITTEN.append(path)


def crosshair(size: int = 32) -> Callable[[int, int], Pixel]:
    c = size // 2

    def shader(x: int, y: int) -> Pixel:
        dx, dy = abs(x - c + 0.5), abs(y - c + 0.5)
        on_arm = (dx <= 1.5 and 3 <= dy <= 12) or (dy <= 1.5 and 3 <= dx <= 12)
        outline = (dx <= 2.5 and 2 <= dy <= 13) or (dy <= 2.5 and 2 <= dx <= 13)
        if on_arm:
            return (255, 255, 255, 230)
        if outline:
            return (0, 0, 0, 160)
        return (0, 0, 0, 0)

    return shader


# --------------------------------------------------------------------------- #
# per-project asset tables
# --------------------------------------------------------------------------- #

PROJECTS: dict[str, Callable[[str], None]] = {}


def project(name: str):
    def wrap(fn):
        PROJECTS[name] = fn
        return fn

    return wrap


@project("framework")
def _framework(base: str) -> None:
    """Tiny PBR maps so the material loader can be tested without a real export."""
    mm = os.path.join(base, "tests/fixtures/materials/demo")
    write_png(os.path.join(mm, "demo_albedo.png"), 4, 4, solid((180, 120, 90, 255)))
    write_png(os.path.join(mm, "demo_orm.png"), 4, 4, solid((255, 160, 40, 255)))
    write_png(os.path.join(mm, "demo_normal.png"), 4, 4, solid((128, 128, 255, 255)))
    write_png(os.path.join(mm, "demo_emission.png"), 4, 4, solid((10, 200, 220, 255)))


def _orb_run_vignette(width: int, height: int, color: Pixel) -> Callable[[int, int], Pixel]:
    """A screen-shaped frame that is clear in the middle and `color` at the
    edges: the HUD fades it in when the player is hit and holds it faintly
    through the escape."""

    def shader(x: int, y: int) -> Pixel:
        nx = (x + 0.5) / width * 2.0 - 1.0
        ny = (y + 0.5) / height * 2.0 - 1.0
        edge = max(0.0, min(1.0, (math.hypot(nx, ny) - 0.62) / 0.7))
        return color[:3] + (int(color[3] * edge**1.5),)  # type: ignore[return-value]

    return shader


@project("games/orb-run")
def _orb_run(base: str) -> None:
    """Orb Run's world is boxes, shaders and two Material Maker exports, so its
    generated art is the HUD's: a crosshair and the hit vignette. The rest is
    sound, one effect per thing the player can do or have done to them."""
    audio = os.path.join(base, "assets/audio")
    write_wav(os.path.join(audio, "pickup.wav"), sweep(0.18, 600, 1500, 14))
    write_wav(os.path.join(audio, "land.wav"), thud(0.25, 80, 7))
    write_wav(os.path.join(audio, "jump.wav"), zap(0.12, 300, 560, 14, 0.2))
    write_wav(os.path.join(audio, "double_jump.wav"), zap(0.15, 460, 940, 12, 0.2))
    write_wav(
        os.path.join(audio, "dash.wav"),
        mix(noise_burst(0.18, 16, 5, 0.24), zap(0.16, 720, 240, 12, 0.14)),
    )
    write_wav(os.path.join(audio, "pad.wav"), zap(0.32, 200, 1150, 6, 0.26))
    write_wav(
        os.path.join(audio, "boost.wav"),
        mix(zap(0.24, 280, 900, 8, 0.18), noise_burst(0.2, 14, 13, 0.12)),
    )
    write_wav(
        os.path.join(audio, "hit.wav"), mix(explosion(0.36, 9, 0.5), zap(0.3, 420, 90, 9, 0.2))
    )
    write_wav(
        os.path.join(audio, "checkpoint.wav"),
        arp(["G4", "C5", "E5"], 0.07, "triangle", 8.0, 0.3),
    )
    alarm_high = tone(0.2, note("A4"), "square", 1.5, 0.18)
    alarm_low = tone(0.2, note("E4"), "square", 1.5, 0.18)
    write_wav(os.path.join(audio, "alarm.wav"), seq(alarm_high, alarm_low, alarm_high, alarm_low))
    write_wav(
        os.path.join(audio, "gate_open.wav"),
        mix(chord(["C4", "G4", "E5"], 0.7, "triangle", 3.0, 0.2), zap(0.5, 240, 720, 5, 0.1)),
    )
    write_wav(
        os.path.join(audio, "win.wav"),
        arp(["C5", "E5", "G5", "C6", "E6"], 0.09, "square", 6.0, 0.22, 3.0),
    )
    write_wav(
        os.path.join(audio, "lose.wav"),
        arp(["E4", "C4", "A3", "F3"], 0.14, "triangle", 5.0, 0.3),
    )
    lock_beep = tone(0.05, 1320.0, "square", 20.0, 0.13)
    write_wav(os.path.join(audio, "turret_lock.wav"), seq(lock_beep, silence(0.04), lock_beep))
    write_wav(os.path.join(audio, "turret_fire.wav"), zap(0.2, 760, 180, 10, 0.24))
    write_wav(os.path.join(audio, "tick.wav"), blip(0.05, 1000, 50, gain=0.2))
    tex = os.path.join(base, "assets/textures")
    write_png(os.path.join(tex, "crosshair.png"), 32, 32, crosshair())
    write_png(
        os.path.join(tex, "vignette.png"), 320, 180, _orb_run_vignette(320, 180, (255, 44, 28, 235))
    )
    write_octahedron_obj(os.path.join(base, "assets/models/orb.obj"))


_LEAP_INK: Pixel = (24, 22, 38, 255)
_LEAP_HERO = {
    "h": (84, 150, 236, 255),  # hood
    "H": (58, 110, 196, 255),  # hood in shade
    "f": (250, 226, 196, 255),  # face
    "w": (255, 255, 255, 255),
    "k": (30, 28, 48, 255),  # pupil
    "s": (236, 84, 96, 255),  # scarf
    "b": (58, 96, 176, 255),  # body
    "d": (48, 44, 72, 255),  # boots
}
_LEAP_HERO_HEAD = [
    "...hhhhhh...",
    "..hhhhhhhh..",
    ".hhhhhhhhhH.",
    ".hffffffffH.",
    ".hfwkffwkfH.",
    ".hfwkffwkfH.",
    ".hhffffffHH.",
]
# Seven bodies under the one head, in the order Hero.FRAMES names them: one row
# of scarf, then torso and boots.
_LEAP_HERO_BODIES = [
    ["..ssssssss..", "...bbbbbb...", "..bbbbbbbb..", "..bbbbbbbb..", "...bb..bb...", "...dd..dd..."],
    [".sssssssss..", "s..bbbbbb...", "..bbbbbbbb..", "..bbbbbbbb..", "..bb....bb..", ".dd......dd."],
    ["..ssssssss..", ".s.bbbbbb...", "..bbbbbbbb..", "..bbbbbbbb..", "....bbbb....", "....dddd...."],
    ["..ssssssss..", ".s.bbbbbb...", "s.bbbbbbbb..", "..bbbbbbbb..", "..bbd..dbb..", "............"],
    ["s.ssssssss..", ".s.bbbbbb...", "..bbbbbbbb..", ".bbbbbbbbbb.", ".bb......bb.", ".dd......dd."],
    ["..ssssssss..", "...bbbbbbbb.", "..bbbbbbbbd.", "..bbbbbbbb..", "...bbbbbbbb.", ".........dd."],
    ["sssssssssss.", "...bbbbbbbb.", ".bbbbbbbbbbb", ".ddbbbbbbbb.", "............", "............"],
]
_LEAP_GRUB = {
    "g": (150, 214, 96, 255),
    "G": (98, 166, 70, 255),
    "w": (255, 255, 255, 255),
    "k": (30, 28, 48, 255),
    "m": (60, 96, 50, 255),
    "t": (246, 240, 220, 255),  # spines
}
# Two strides and the flattened one a stomp leaves behind.
_LEAP_GRUB_FRAMES = [
    [
        "..t...t...t...",
        "..gt.gggt.gt..",
        ".gggggggggggg.",
        "ggwwkggggwwkgg",
        "ggwwkggggwwkgg",
        "gggggmmmmggggg",
        "GGGGGGGGGGGGGG",
        ".GG..GG..GG...",
    ],
    [
        "..t...t...t...",
        "..gt.gggt.gt..",
        ".gggggggggggg.",
        "ggwwkggggwwkgg",
        "ggwwkggggwwkgg",
        "gggggmmmmggggg",
        "GGGGGGGGGGGGGG",
        "...GG..GG..GG.",
    ],
    [
        "..............",
        "..............",
        "..............",
        "..............",
        "..t...t...t...",
        ".gggggggggggg.",
        "ggkkkggggkkkgg",
        "GGGGGGGGGGGGGG",
    ],
]
_LEAP_WISP = {
    "p": (188, 120, 236, 255),
    "P": (132, 80, 190, 255),
    "w": (255, 255, 255, 255),
    "k": (30, 28, 48, 255),
    "y": (250, 220, 110, 255),
}
# Wings up, wings down.
_LEAP_WISP_FRAMES = [
    [
        "PP..........PP",
        "PPP...pp...PPP",
        ".PPPppppppPPP.",
        "..PpwkppwkpP..",
        "...pwkppwkp...",
        "...pppppppp...",
        "....ppyypp....",
        ".....p..p.....",
    ],
    [
        "..............",
        "......pp......",
        "...pppppppp...",
        "PPPpwkppwkpPPP",
        "PPPpwkppwkpPPP",
        ".PPppppppppPP.",
        "....ppyypp....",
        ".....p..p.....",
    ],
]


def _leap_cap(x: int, y: int) -> Pixel:
    """The top of a ground tile: a bright band with ragged tufts hanging off it.
    Drawn white so each theme can tint it; below the tufts it is clear."""
    hang = (3, 4, 5, 4, 3, 5, 6, 4, 3, 4, 5, 3, 4, 6, 5, 4)[x % 16]
    if y < 2:
        return (255, 255, 255, 255)
    if y < hang:
        return (226, 226, 226, 255)
    if y == hang:
        return (0, 0, 0, 70)
    return TRANSPARENT


def _leap_fill(x: int, y: int) -> Pixel:
    """Ground under the cap: pale speckled stone with a few darker pebbles,
    kept near white so a theme's colour multiplies cleanly onto it."""
    stone = speckle((214, 214, 214, 255), 9, 17)(x, y)
    if (x * 7 + y * 13) % 29 == 0 or (x * 3 + y * 5) % 37 == 0:
        return shade(stone, -34)
    return stone


def _leap_crumble(x: int, y: int) -> Pixel:
    if x in (0, 15) or y in (0, 15):
        return (120, 96, 66, 255)
    if (x + y in (11, 12) and 3 < y < 12) or (x - y == 4 and y > 8) or (x == 5 and y < 5):
        return (104, 80, 56, 255)
    return speckle((226, 198, 150, 255), 8, 5)(x, y)


def _leap_plank(x: int, y: int) -> Pixel:
    """A one-way platform: a wooden board across the top third of the cell."""
    if y > 5:
        return TRANSPARENT
    if y == 0:
        return (236, 196, 132, 255)
    if y == 5 or x % 8 == 0:
        return (112, 76, 48, 255)
    return (192, 144, 88, 255)


def _leap_girder(x: int, y: int) -> Pixel:
    """One tile of a moving platform: a metal beam with rivets."""
    if y > 7:
        return TRANSPARENT
    if y in (0, 7) or x in (0, 15):
        return (70, 84, 110, 255)
    if y == 1:
        return (214, 226, 244, 255)
    if x in (3, 12) and y in (3, 4):
        return (84, 100, 130, 255)
    return (150, 168, 198, 255)


def _leap_spikes(x: int, y: int) -> Pixel:
    """Three steel teeth on a base, pointing up."""
    if y >= 14:
        return (92, 96, 112, 255)
    if x >= 15 or y < 3:
        return TRANSPARENT
    tooth = x % 5
    if abs(tooth - 2) > (y - 3) / 4.5:
        return TRANSPARENT
    return (236, 240, 248, 255) if tooth <= 2 else (176, 184, 204, 255)


def _leap_spring(extended: bool) -> Callable[[int, int], Pixel]:
    top = 4 if extended else 9

    def shader(x: int, y: int) -> Pixel:
        if y >= 14:
            return (96, 100, 116, 255) if 1 <= x <= 14 else TRANSPARENT
        if top <= y <= top + 2:
            return (244, 110, 96, 255) if 1 <= x <= 14 else TRANSPARENT
        if top + 2 < y < 14 and 4 <= x <= 11:
            return (222, 226, 236, 255) if (y - top) % 2 == 0 else (128, 134, 152, 255)
        return TRANSPARENT

    return shader


def _leap_door(x: int, y: int) -> Pixel:
    if x in (0, 15):
        return (62, 46, 40, 255)
    if x % 5 == 0:
        return (96, 68, 52, 255)
    if 6 <= x <= 9 and 5 <= y <= 10:
        hole = x in (7, 8) and 6 <= y <= 9
        return (40, 32, 30, 255) if hole else (246, 206, 92, 255)
    return (150, 104, 70, 255)


def _leap_key(x: int, y: int) -> Pixel:
    ring = 2.0 <= math.hypot(x - 3.5, y - 3.5) <= 3.9
    shaft = y in (3, 4) and 7 <= x <= 12
    teeth = x in (10, 12) and y in (5, 6)
    return (250, 212, 88, 255) if ring or shaft or teeth else TRANSPARENT


def _leap_coin(width: int) -> Callable[[int, int], Pixel]:
    """One frame of a spinning coin, `width` pixels across out of ten."""
    half = width / 2.0

    def shader(x: int, y: int) -> Pixel:
        cx, cy = x - 4.5, y - 4.5
        if (cx / half) ** 2 + (cy / 4.9) ** 2 > 1.0:
            return TRANSPARENT
        if (cx / max(0.5, half - 1.3)) ** 2 + (cy / 3.6) ** 2 > 1.0:
            return (198, 140, 40, 255)
        return (255, 240, 150, 255) if cx < 0 and cy < 0 else (250, 208, 76, 255)

    return shader


def _leap_flag(raised: bool, cloth: Pixel) -> Callable[[int, int], Pixel]:
    """A pole on a base with a pennant, hanging low or flying at the top."""
    top = 1 if raised else 12

    def shader(x: int, y: int) -> Pixel:
        if y >= 22:
            return (96, 100, 116, 255) if 2 <= x <= 9 else TRANSPARENT
        if x in (5, 6):
            return (226, 230, 240, 255)
        if 7 <= x <= 14 and top <= y < top + 7 and x - 7 <= 7 - abs((y - top) - 3) * 2:
            return shade(cloth, 30) if y - top < 2 else cloth
        return TRANSPARENT

    return shader


def _leap_medal(metal: Pixel) -> Callable[[int, int], Pixel]:
    """A coin of the medal's metal with a darker star struck into it."""
    return layer(disc(14, metal), shift(star(9, shade(metal, -90)), 2, 3))


def _leap_lock(x: int, y: int) -> Pixel:
    if 2 <= x <= 9 and 5 <= y <= 11:
        return (40, 36, 52, 255) if x in (5, 6) and 7 <= y <= 9 else (178, 184, 204, 255)
    shackle = 1.9 <= math.hypot(x - 5.5, y - 5.0) <= 3.6 and y <= 5
    return (132, 138, 160, 255) if shackle else TRANSPARENT


def _leap_hills(period_a: int, period_b: int, level: float, swing: float, height: int):
    """A tiling skyline of rolling hills, white so a theme can tint it. Both
    wave periods divide the width, so the left edge meets the right."""

    def shader(x: int, y: int) -> Pixel:
        wave = 0.6 * math.sin(2 * math.pi * x / period_a)
        wave += 0.4 * math.sin(2 * math.pi * x / period_b + 1.3)
        top = height * (1.0 - level - swing * wave)
        if y < top:
            return TRANSPARENT
        return (255, 255, 255, 255) if y - top > 2 else (255, 255, 255, 150)

    return shader


def _leap_clouds(x: int, y: int) -> Pixel:
    for cx, cy, r in ((22, 22, 16), (40, 18, 13), (56, 24, 12), (98, 32, 14), (114, 28, 11)):
        if math.hypot((x - cx) * 0.8, (y - cy) * 1.5) < r and y <= cy + 4:
            return (255, 255, 255, 235)
    return TRANSPARENT


@project("games/leap")
def _leap(base: str) -> None:
    """Leap tints its world at runtime: ground, caps and backdrops are drawn
    near white, so one set of textures serves all six level themes."""
    tex = os.path.join(base, "assets/textures")
    hero = [_LEAP_HERO_HEAD + body for body in _LEAP_HERO_BODIES]
    write_sheet(os.path.join(tex, "hero.png"), hero, _LEAP_HERO, outline=_LEAP_INK)
    write_sheet(os.path.join(tex, "grub.png"), _LEAP_GRUB_FRAMES, _LEAP_GRUB, outline=_LEAP_INK)
    write_sheet(os.path.join(tex, "wisp.png"), _LEAP_WISP_FRAMES, _LEAP_WISP, outline=_LEAP_INK)
    write_png(os.path.join(tex, "tile_fill.png"), 16, 16, _leap_fill)
    write_png(os.path.join(tex, "tile_cap.png"), 16, 16, _leap_cap)
    write_png(os.path.join(tex, "crumble.png"), 16, 16, _leap_crumble)
    write_png(os.path.join(tex, "plank.png"), 16, 16, _leap_plank)
    write_png(os.path.join(tex, "girder.png"), 16, 16, _leap_girder)
    write_png(os.path.join(tex, "spikes.png"), 16, 16, _leap_spikes)
    write_strip(os.path.join(tex, "spring.png"), 16, 16, [_leap_spring(False), _leap_spring(True)])
    write_png(os.path.join(tex, "door.png"), 16, 16, _leap_door)
    write_png(os.path.join(tex, "key.png"), 14, 9, outlined(shift(_leap_key, 1, 1), _LEAP_INK))
    write_strip(os.path.join(tex, "coin.png"), 10, 10, [_leap_coin(w) for w in (10, 7, 3, 7)])
    gem = shift(diamond(14, (244, 110, 200, 255)), 1, 1)
    write_png(os.path.join(tex, "gem.png"), 16, 16, outlined(gem, _LEAP_INK))
    write_png(os.path.join(tex, "gem_empty.png"), 16, 16, shift(diamond(14, (70, 70, 96, 200)), 1, 1))
    facet = outlined(shift(diamond(14, (120, 250, 190, 255), (40, 150, 120, 255)), 5, 5), _LEAP_INK)
    crystal = layer(glow(24, (150, 255, 210, 200), 1.4), facet)
    write_png(os.path.join(tex, "crystal.png"), 24, 24, crystal)
    red_heart = shift(heart(12, (236, 78, 96, 255)), 1, 1)
    write_png(os.path.join(tex, "heart.png"), 14, 14, outlined(red_heart, _LEAP_INK))
    write_png(os.path.join(tex, "heart_empty.png"), 14, 14, shift(heart(12, (70, 70, 96, 220)), 1, 1))
    flags = [_leap_flag(False, (150, 156, 176, 255)), _leap_flag(True, (120, 230, 150, 255))]
    write_strip(os.path.join(tex, "checkpoint.png"), 16, 24, flags)
    write_png(os.path.join(tex, "goal.png"), 16, 24, _leap_flag(True, (252, 204, 72, 255)))
    metals = ((196, 128, 82, 255), (196, 204, 220, 255), (250, 204, 70, 255))
    write_strip(os.path.join(tex, "medals.png"), 14, 14, [_leap_medal(m) for m in metals])
    write_png(os.path.join(tex, "lock.png"), 12, 12, _leap_lock)
    write_png(os.path.join(tex, "bg_far.png"), 256, 96, _leap_hills(256, 64, 0.5, 0.22, 96))
    write_png(os.path.join(tex, "bg_near.png"), 256, 96, _leap_hills(128, 32, 0.36, 0.16, 96))
    write_png(os.path.join(tex, "bg_clouds.png"), 128, 48, _leap_clouds)
    audio = os.path.join(base, "assets/audio")
    write_wav(os.path.join(audio, "jump.wav"), sweep(0.12, 320, 720, 20, 0.4))
    write_wav(os.path.join(audio, "wall_jump.wav"), sweep(0.12, 420, 900, 20, 0.4))
    whoosh = mix(zap(0.16, 1100, 320, 12, 0.22), noise_burst(0.14, 22, 9, 0.2))
    write_wav(os.path.join(audio, "dash.wav"), whoosh)
    write_wav(os.path.join(audio, "land.wav"), thud(0.14, 90, 3, 0.45))
    write_wav(os.path.join(audio, "coin.wav"), arp(["B5", "E6"], 0.05, gain=0.22))
    sparkle = arp(["E5", "G5", "B5", "E6", "G6"], 0.06, "triangle", gain=0.34)
    write_wav(os.path.join(audio, "gem.wav"), sparkle)
    write_wav(os.path.join(audio, "key.wav"), arp(["A5", "C#6", "E6"], 0.07, gain=0.24))
    creak = mix(thud(0.3, 70, 5, 0.6), delayed(tone(0.2, note("E4"), "triangle"), 0.1))
    write_wav(os.path.join(audio, "door.wav"), creak)
    write_wav(os.path.join(audio, "heart.wav"), arp(["C5", "E5", "G5"], 0.08, "triangle", gain=0.32))
    write_wav(os.path.join(audio, "hurt.wav"), sweep(0.24, 420, 110, 12, 0.5))
    write_wav(os.path.join(audio, "stomp.wav"), mix(thud(0.16, 130, 11, 0.5), zap(0.1, 300, 700, 16, 0.18)))
    write_wav(os.path.join(audio, "spring.wav"), sweep(0.22, 220, 980, 9, 0.42))
    chime = arp(["G4", "C5", "E5"], 0.09, "triangle", gain=0.3)
    write_wav(os.path.join(audio, "checkpoint.wav"), chime)
    write_wav(os.path.join(audio, "crumble.wav"), noise_burst(0.3, 12, 31, 0.3))
    write_wav(os.path.join(audio, "crystal.wav"), arp(["E6", "A6"], 0.05, "sine", gain=0.3))
    fanfare = ["C5", "E5", "G5", "C6", "E6", "G6", "C7"]
    write_wav(os.path.join(audio, "win.wav"), arp(fanfare, 0.09, decay=6.0, gain=0.24, ring=3.0))
    dirge = arp(["E4", "C4", "A3", "F3"], 0.16, "triangle", decay=5.0, gain=0.32)
    write_wav(os.path.join(audio, "lose.wav"), dirge)
    write_wav(os.path.join(audio, "select.wav"), blip(0.05, 660, 40, gain=0.2))


def _swarm_bar(width: int, height: int, color: Pixel) -> Callable[[int, int], Pixel]:
    """A filled width x height rectangle at the origin, for icon details."""
    return clipped(solid(color), width, height)


def _swarm_stars(size: int, seed: int, count: int, bright: int) -> Callable[[int, int], Pixel]:
    """A transparent tile sprinkled with stars, for Swarm's parallax layers. The
    stars are placed by a seeded generator, so the tile is the same every run."""
    rng = random.Random(seed)
    stars: dict[tuple[int, int], Pixel] = {}
    for _ in range(count):
        x, y = rng.randrange(size), rng.randrange(size)
        level = rng.randrange(bright // 2, bright)
        tint = rng.choice([(1.0, 1.0, 1.0), (0.75, 0.85, 1.0), (1.0, 0.85, 0.75)])
        color = tuple(int(level * c) for c in tint) + (255,)
        stars[(x, y)] = color  # type: ignore[assignment]
        if rng.random() < 0.18:
            dim = tuple(int(v * 0.55) for v in color[:3]) + (255,)
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                stars.setdefault(((x + dx) % size, (y + dy) % size), dim)  # type: ignore[arg-type]
    return lambda x, y: stars.get((x, y), TRANSPARENT)


def _swarm_floor(size: int) -> Callable[[int, int], Pixel]:
    """Swarm's arena floor: a dark plate with a faint grid and brighter crossings."""

    def shader(x: int, y: int) -> Pixel:
        on_x, on_y = x % size == 0, y % size == 0
        if on_x and on_y:
            return (74, 96, 150, 255)
        if on_x or on_y:
            return (34, 42, 70, 255)
        return shade((17, 20, 34, 255), -2 if (x * 7 + y * 13) % 11 == 0 else 0)

    return shader


def _swarm_icon(*parts: Callable[[int, int], Pixel]) -> Callable[[int, int], Pixel]:
    """An upgrade icon: shapes stacked on a 24 px canvas with a dark outline."""
    return outlined(clipped(layer(*parts), 24, 24), (14, 14, 26, 255))


@project("games/swarm")
def _swarm(base: str) -> None:
    """Swarm's ship and seven enemy kinds are text sprites, two frames each; the
    two bosses, the projectiles and the upgrade icons are stacked shapes."""
    tex = os.path.join(base, "assets/textures")
    ink = (16, 14, 28, 255)
    white, pupil = (250, 250, 255, 255), (36, 22, 48, 255)

    ship = {
        "W": (232, 240, 255, 255),
        "H": (112, 164, 232, 255),
        "C": (86, 230, 255, 255),
        "T": (96, 104, 136, 255),
        "F": (255, 196, 84, 255),
        "f": (255, 112, 60, 255),
    }
    hull = [
        "..HH........",
        "..HWH.......",
        "...HWWH.....",
        "TT.HWWWHH...",
        "{a}HWCCWWHH.",
        "{b}WWCCCWWWH",
        "{a}HWCCWWHH.",
        "TT.HWWWHH...",
        "...HWWH.....",
        "..HWH.......",
        "..HH........",
    ]
    frames = [
        [row.format(a=a, b=b) for row in hull]
        for a, b in (("FTT", "FFT"), (".TT", "fFT"))
    ]
    write_sheet(os.path.join(tex, "ship.png"), frames, ship, 3, ink)

    drone = {"R": (236, 96, 124, 255), "r": (168, 52, 92, 255), "W": white, "P": pupil}
    drone_body = [
        "..RRRRRR..",
        ".RRRRRRRR.",
        "RRWWRRWWRR",
        "RRWPRRWPRR",
        "RRRRRRRRRR",
        "RrRRrrRRrR",
        ".rRRRRRRr.",
    ]
    write_sheet(
        os.path.join(tex, "drone.png"),
        [drone_body + ["..r.rr.r..", ".r..rr..r."], drone_body + [".r..rr..r.", "..r.rr.r.."]],
        drone,
        3,
        ink,
    )

    mite = {"L": (206, 232, 92, 255), "l": (132, 160, 48, 255), "P": pupil}
    mite_body = [".LLLL.", "LPLLPL", "LLLLLL", "LlLLlL"]
    write_sheet(
        os.path.join(tex, "mite.png"),
        [mite_body + [".l..l.", "l....l"], mite_body + ["l....l", ".l..l."]],
        mite,
        3,
        ink,
    )

    brute = {
        "V": (164, 100, 228, 255),
        "v": (104, 60, 160, 255),
        "A": (214, 194, 255, 255),
        "W": white,
        "P": pupil,
    }
    brute_top = [
        "..vvvvvvvvvv..",
        ".vVVVVVVVVVVv.",
        "vVAAVVVVVVAAVv",
        "vVAVVVVVVVVAVv",
        "vVVWWVVVVWWVVv",
        "vVVWPVVVVPWVVv",
        "vVVVVVVVVVVVVv",
        "vVVVvvvvvvVVVv",
    ]
    brute_low = [
        "vVVVvvvvvvVVVv",
        "vVAVVVVVVVVAVv",
        "vVAAVVVVVVAAVv",
        ".vVVVVVVVVVVv.",
    ]
    write_sheet(
        os.path.join(tex, "brute.png"),
        [
            brute_top + ["vVVvWvWvWvvVVv"] + brute_low + ["..vv.vv.vv.vv."],
            brute_top + ["vVVvvWvWvWvVVv"] + brute_low + [".vv.vv.vv.vv.."],
        ],
        brute,
        3,
        ink,
    )

    dart = {"O": (255, 164, 64, 255), "o": (204, 96, 32, 255), "Y": (255, 232, 144, 255), "P": pupil}
    dart_mid = [
        ".oOOOOoo....",
        "..oOOYYOOoo.",
        "...oOYPYOOOO",
        "..oOOYYOOoo.",
        ".oOOOOoo....",
    ]
    write_sheet(
        os.path.join(tex, "dart.png"),
        [
            ["oo..........", "oOOoo......."] + dart_mid + ["oOOoo.......", "oo.........."],
            ["o...........", ".OOoo......."] + dart_mid + [".OOoo.......", "o..........."],
        ],
        dart,
        3,
        ink,
    )

    spitter = {
        "T": (64, 204, 192, 255),
        "t": (32, 132, 132, 255),
        "M": (18, 40, 52, 255),
        "G": (176, 255, 204, 255),
        "W": white,
        "P": pupil,
    }
    spitter_top = [
        "....tttt....",
        "..ttTTTTtt..",
        ".tTTTTTTTTt.",
        ".tTWWTTWWTt.",
        "tTTWPTTPWTTt",
        "tTTTTTTTTTTt",
        "tTTTMMMMTTTt",
    ]
    spitter_low = [".tTTMMMMTTt.", ".tTTTTTTTTt.", "..ttTTTTtt..", "....tttt...."]
    write_sheet(
        os.path.join(tex, "spitter.png"),
        [
            spitter_top + ["tTTMGGGGMTTt"] + spitter_low,
            spitter_top + ["tTTMWWWWMTTt"] + spitter_low,
        ],
        spitter,
        3,
        ink,
    )

    splitter = {
        "G": (116, 214, 116, 255),
        "g": (60, 144, 72, 255),
        "D": (30, 84, 44, 255),
        "W": white,
        "P": pupil,
    }
    splitter_top = [
        "...gggggg...",
        "..gGGGGGGg..",
        ".gGGGDDGGGg.",
        "gGWWGDDGWWGg",
        "gGWPGDDGPWGg",
        "gGGGGDDGGGGg",
    ]
    splitter_low = [
        "gGGGGDDGGGGg",
        "gGGGGDDGGGGg",
        ".gGGGDDGGGg.",
        "..gGGGGGGg..",
        "...gggggg...",
    ]
    write_sheet(
        os.path.join(tex, "splitter.png"),
        [
            splitter_top + ["gDDDDDDDDDDg"] + splitter_low,
            splitter_top + ["gDDDGGGGDDDg"] + splitter_low,
        ],
        splitter,
        3,
        ink,
    )

    bomber = {
        "B": (84, 84, 108, 255),
        "b": (46, 46, 68, 255),
        "R": (255, 84, 84, 255),
        "S": (255, 232, 124, 255),
        "W": white,
    }
    bomber_body = [
        "....bb....",
        "..bbBBbb..",
        ".bBBBBBBb.",
        "bBBWBBWBBb",
        "bBBBRRBBBb",
        "bBBRRRRBBb",
        "bBBBRRBBBb",
        ".bBBBBBBb.",
        "..bbBBbb..",
        "....bb....",
    ]
    write_sheet(
        os.path.join(tex, "bomber.png"),
        [["....S....."] + bomber_body, [".....S...."] + bomber_body],
        bomber,
        3,
        ink,
    )

    # The bosses are too big to type out pixel by pixel, so they are stacked
    # shapes: a spiked shell, a body, and eyes that sell which way is up.
    brood = layer(
        star(84, (120, 40, 92, 255), 10, 0.76),
        shift(disc(64, (198, 74, 134, 255)), 10, 10),
        shift(disc(40, (228, 110, 160, 255)), 22, 16),
        shift(disc(16, white), 22, 30),
        shift(disc(16, white), 46, 30),
        shift(disc(8, pupil, pupil), 27, 36),
        shift(disc(8, pupil, pupil), 51, 36),
        shift(disc(22, (56, 14, 44, 255), (56, 14, 44, 255)), 31, 50),
        shift(disc(10, (255, 150, 120, 255)), 37, 56),
    )
    # Drawn at half size and doubled, so their pixels are as chunky as the rest.
    brood_art = scaled(outlined(clipped(brood, 84, 84), ink), 2)
    write_png(os.path.join(tex, "brood.png"), 168, 168, brood_art)
    core = layer(
        star(96, (52, 62, 110, 255), 16, 0.8),
        shift(disc(76, (86, 104, 168, 255)), 10, 10),
        shift(ring(64, (30, 34, 66, 255), 4.0), 16, 16),
        shift(disc(48, (36, 30, 62, 255), (36, 30, 62, 255)), 24, 24),
        shift(glow(44, (255, 96, 72, 255), 0.7), 26, 26),
        shift(disc(22, (255, 214, 120, 255)), 37, 37),
        shift(disc(10, pupil, pupil), 43, 43),
    )
    core_art = scaled(outlined(clipped(core, 96, 96), ink), 2)
    write_png(os.path.join(tex, "core.png"), 192, 192, core_art)

    write_png(
        os.path.join(tex, "bullet.png"),
        14,
        14,
        layer(glow(14, (255, 214, 96, 255), 1.3), shift(disc(6, (255, 250, 210, 255)), 4, 4)),
    )
    write_png(
        os.path.join(tex, "enemy_bullet.png"),
        16,
        16,
        layer(glow(16, (255, 70, 130, 255), 1.1), shift(disc(8, (255, 214, 232, 255)), 4, 4)),
    )
    write_png(os.path.join(tex, "shard.png"), 10, 10, diamond(10, (96, 255, 190, 255)))
    write_png(os.path.join(tex, "spawn_ring.png"), 32, 32, ring(32, (255, 128, 128, 220), 3.0))
    write_png(
        os.path.join(tex, "blade.png"),
        20,
        20,
        outlined(clipped(star(20, (150, 240, 255, 255), 4, 0.34), 20, 20), (20, 60, 90, 255)),
    )
    write_png(os.path.join(tex, "nova.png"), 128, 128, ring(128, (150, 220, 255, 255), 5.0))
    write_png(os.path.join(tex, "flash.png"), 24, 24, glow(24, (255, 240, 190, 255), 1.6))
    write_png(os.path.join(tex, "blast.png"), 96, 96, glow(96, (255, 170, 90, 255), 0.9))
    write_png(os.path.join(tex, "pip_full.png"), 14, 14, rounded_box(14, (96, 220, 255, 255), 3))
    write_png(os.path.join(tex, "pip_empty.png"), 14, 14, rounded_box(14, (40, 48, 76, 255), 3))
    write_png(os.path.join(tex, "floor.png"), 64, 64, _swarm_floor(64))
    write_png(os.path.join(tex, "stars_far.png"), 256, 256, _swarm_stars(256, 11, 70, 150))
    write_png(os.path.join(tex, "stars_near.png"), 256, 256, _swarm_stars(256, 29, 26, 256))

    # One icon per upgrade, named after its id in scripts/upgrades.gd.
    gold, sky, mint = (255, 208, 84, 255), (120, 210, 255, 255), (110, 240, 170, 255)
    ember, rose, steel = (255, 130, 70, 255), (240, 90, 120, 255), (150, 170, 210, 255)
    icons = {
        "rapid": [arrow(24, gold, "right"), shift(arrow(14, white, "right"), 0, 5)],
        "power": [shift(disc(20, ember), 2, 2), shift(disc(8, gold), 8, 8)],
        "split": [shift(disc(8, gold), 14, 1), shift(disc(8, gold), 15, 8), shift(disc(8, gold), 14, 15), shift(disc(8, sky), 1, 8)],
        "pierce": [shift(ring(16, sky, 3.0), 2, 4), arrow(24, gold, "right")],
        "blast": [star(24, ember, 8, 0.5), shift(disc(8, gold), 8, 8)],
        "crit": [star(24, white, 4, 0.3), shift(diamond(10, rose), 7, 7)],
        "velocity": [shift(arrow(22, sky, "right"), 2, 1), shift(_swarm_bar(10, 2, white), 0, 5), shift(_swarm_bar(8, 2, white), 0, 17)],
        "blades": [shift(star(16, sky, 4, 0.34), 0, 0), shift(star(12, mint, 4, 0.34), 12, 12)],
        "rear": [arrow(24, rose, "left"), shift(disc(6, gold), 17, 9)],
        "nova": [ring(24, sky, 3.0), shift(ring(12, white, 2.0), 6, 6)],
        "magnet": [shift(ring(20, rose, 4.0), 2, 2), shift(diamond(8, mint), 8, 8)],
        "thrusters": [arrow(24, mint, "up"), shift(_swarm_bar(4, 5, ember), 10, 19)],
        "plating": [polygon([(3, 3), (21, 3), (21, 13), (12, 22), (3, 13)], steel), polygon([(7, 6), (17, 6), (17, 12), (12, 17), (7, 12)], sky)],
        "dash": [shift(arrow(18, white, "right"), 6, 3), shift(arrow(18, sky, "right"), 0, 3)],
        "repair": [heart(24, rose)],
    }
    for name, parts in icons.items():
        write_png(os.path.join(tex, "icons", f"{name}.png"), 24, 24, _swarm_icon(*parts))

    audio = os.path.join(base, "assets/audio")
    write_wav(os.path.join(audio, "shoot.wav"), zap(0.07, 980, 520, 26, 0.22))
    write_wav(os.path.join(audio, "hit.wav"), noise_burst(0.07, 46, 11, 0.3))
    write_wav(os.path.join(audio, "kill.wav"), explosion(0.22, 5, 0.42))
    write_wav(os.path.join(audio, "hurt.wav"), mix(zap(0.3, 420, 90, 9, 0.4), noise_burst(0.2, 16, 3, 0.3)))
    write_wav(os.path.join(audio, "dash.wav"), zap(0.16, 240, 880, 12, 0.26))
    write_wav(os.path.join(audio, "xp.wav"), tone(0.06, note("E6"), "square", 30, 0.16))
    write_wav(os.path.join(audio, "level.wav"), arp(["C5", "E5", "G5", "C6", "E6"], 0.06, "square", 8, 0.26))
    write_wav(os.path.join(audio, "pick.wav"), arp(["G5", "C6"], 0.07, "triangle", 10, 0.34))
    write_wav(os.path.join(audio, "wave.wav"), arp(["A3", "E4", "A4"], 0.1, "saw", 6, 0.24))
    write_wav(os.path.join(audio, "warn.wav"), seq(chord(["C3", "F#3"], 0.22, "saw", 5, 0.2), silence(0.06), chord(["C3", "F#3"], 0.3, "saw", 4, 0.2)))
    write_wav(os.path.join(audio, "spit.wav"), zap(0.12, 320, 180, 16, 0.2))
    write_wav(os.path.join(audio, "boom.wav"), explosion(0.5, 17, 0.6))
    write_wav(os.path.join(audio, "nova.wav"), mix(zap(0.3, 160, 720, 7, 0.22), noise_burst(0.25, 12, 9, 0.16)))
    write_wav(os.path.join(audio, "win.wav"), arp(["C5", "G5", "C6", "E6", "G6", "C7"], 0.1, "square", 5, 0.26))
    write_wav(os.path.join(audio, "lose.wav"), arp(["A4", "F4", "D4", "A3"], 0.16, "triangle", 5, 0.34))


#: Shift's three crate colours, by colour number. Each also has a shape (circle,
#: diamond, triangle) drawn by _shift_glyph, so nothing relies on hue alone.
_SHIFT_CRATE_COLOURS: dict[int, Pixel] = {
    0: (200, 150, 86, 255),
    1: (226, 92, 84, 255),
    2: (86, 150, 240, 255),
    3: (96, 196, 116, 255),
}
#: Plate and gate colours, by colour number. Each also carries that many pips.
_SHIFT_SWITCH_COLOURS: dict[int, Pixel] = {
    1: (240, 180, 60, 255),
    2: (190, 120, 240, 255),
    3: (80, 210, 200, 255),
}
#: Teleporter pair colours, by pair number. Pair n is drawn as n rings.
_SHIFT_PAD_COLOURS: dict[int, Pixel] = {
    1: (90, 220, 250, 255),
    2: (240, 110, 220, 255),
    3: (250, 220, 90, 255),
}
_SHIFT_SEAM: Pixel = (46, 50, 68, 255)


def _shift_glyph(kind: int, x: int, y: int, radius: float) -> bool:
    """Whether a pixel of a 16 x 16 tile is inside colour `kind`'s shape:
    1 a circle, 2 a diamond, 3 a triangle, 0 a small diamond for "any"."""
    dx, dy = x + 0.5 - 8.0, y + 0.5 - 8.0
    if kind == 1:
        return dx * dx + dy * dy <= radius * radius
    if kind == 3:
        return -radius <= dy <= radius and abs(dx) <= (dy + radius) * 0.6
    return abs(dx) + abs(dy) <= radius * (1.25 if kind == 2 else 0.9)


def _shift_floor(x: int, y: int) -> Pixel:
    if x == 0 or y == 0:
        return _SHIFT_SEAM
    return speckle((60, 65, 86, 255), 3, 11)(x, y)


def _shift_wall(front: bool) -> Callable[[int, int], Pixel]:
    """A raised block seen from above. With `front` its lower rows show the
    face, for a wall that has open floor below it."""
    top = speckle((118, 124, 148, 255), 4, 5)

    def shader(x: int, y: int) -> Pixel:
        if front and y >= 12:
            if y == 12:
                return (52, 55, 72, 255)
            return (40, 42, 56, 255) if y == 15 else (72, 76, 98, 255)
        if x == 0 or y == 0:
            return (158, 164, 188, 255)
        if x == 15 or (not front and y == 15):
            return (78, 82, 104, 255)
        return top(x, y)

    return shader


def _shift_ice(x: int, y: int) -> Pixel:
    if x == 0 or y == 0:
        return (186, 228, 246, 255)
    if (x + 2 * y) % 11 == 0 and (x * 7 + y * 3) % 5 < 2:
        return (228, 246, 255, 255)
    return speckle((150, 208, 238, 255), 3, 23)(x, y)


def _shift_pit(filled: bool) -> Callable[[int, int], Pixel]:
    def shader(x: int, y: int) -> Pixel:
        edge = min(x, y, 15 - x, 15 - y)
        if edge == 0:
            return _shift_floor(x, y)
        if edge == 1:
            return (26, 28, 38, 255)
        if not filled:
            return (44, 48, 64, 255) if y <= 5 else (12, 12, 20, 255)
        # A crate's lid, sunk level with the floor and darker for it.
        if y == 2 or (y - 2) % 4 == 3:
            return (88, 66, 40, 255)
        return (126, 96, 60, 255)

    return shader


def _shift_crate(colour: int) -> Callable[[int, int], Pixel]:
    body = _SHIFT_CRATE_COLOURS[colour]

    def shader(x: int, y: int) -> Pixel:
        edge = min(x, y, 15 - x, 15 - y)
        if edge == 0:
            return shade(body, -110)
        if edge <= 2:
            if x <= 2 or y <= 2:
                return shade(body, 38)
            return shade(body, -52)
        if colour == 0:
            braced = abs(x - y) <= 1 or abs(x + y - 15) <= 1
            return shade(body, -46) if braced else body
        return (252, 246, 232, 255) if _shift_glyph(colour, x, y, 3.3) else body

    return shader


def _shift_target(colour: int) -> Callable[[int, int], Pixel]:
    """An overlay for the floor: corner brackets and the outline of the shape
    the crate that belongs here carries."""
    ink = _SHIFT_CRATE_COLOURS[colour] if colour else (240, 212, 112, 255)
    ink = shade(ink, 30)

    def shader(x: int, y: int) -> Pixel:
        ex, ey = min(x, 15 - x), min(y, 15 - y)
        if (ex == 1 and 1 <= ey <= 4) or (ey == 1 and 1 <= ex <= 4):
            return ink
        if _shift_glyph(colour, x, y, 4.6) and not _shift_glyph(colour, x, y, 3.0):
            return ink
        return TRANSPARENT

    return shader


def _shift_home(x: int, y: int) -> Pixel:
    """Bright corner ticks laid over a crate that is on a target it satisfies."""
    ex, ey = min(x, 15 - x), min(y, 15 - y)
    if (ex <= 1 and ey <= 4) or (ey <= 1 and ex <= 4):
        return (255, 246, 176, 255)
    return TRANSPARENT


def _shift_pips(count: int, x: int, y: int) -> bool:
    """`count` dots in a row across the middle of a 16 x 16 tile."""
    if y not in (7, 8):
        return False
    start = 8 - (count * 3 - 1) // 2
    return any(start + i * 3 <= x <= start + i * 3 + 1 for i in range(count))


def _shift_plate(colour: int, pressed: bool) -> Callable[[int, int], Pixel]:
    face = _SHIFT_SWITCH_COLOURS[colour]

    def shader(x: int, y: int) -> Pixel:
        inset = 4 if pressed else 3
        if not (inset <= x <= 15 - inset and inset <= y <= 15 - inset):
            # The raised plate throws a shadow along its lower edge.
            if not pressed and y == 13 and 4 <= x <= 12:
                return (20, 22, 32, 200)
            return TRANSPARENT
        if _shift_pips(colour, x, y):
            return shade(face, -150)
        if x in (inset, 15 - inset) or y in (inset, 15 - inset):
            return shade(face, -90)
        return shade(face, -55) if pressed else face

    return shader


def _shift_gate(colour: int, is_open: bool) -> Callable[[int, int], Pixel]:
    """A grate filling the cell when closed; four posts and a faint outline
    once it has dropped. The same both ways up, so it suits any doorway."""
    bar = _SHIFT_SWITCH_COLOURS[colour]

    def shader(x: int, y: int) -> Pixel:
        ex, ey = min(x, 15 - x), min(y, 15 - y)
        if ex <= 2 and ey <= 2:
            return shade(bar, -120) if ex == 0 or ey == 0 else shade(bar, -40)
        if is_open:
            return bar[:3] + (90,) if ex == 0 or ey == 0 else TRANSPARENT
        if 6 <= x <= 9 and 6 <= y <= 9:
            return shade(bar, -150) if _shift_pips(colour, x, y) else shade(bar, 30)
        if x % 4 in (1, 2) or y % 4 in (1, 2):
            return bar if (x % 4 == 1 or y % 4 == 1) else shade(bar, -70)
        return (22, 24, 34, 235)

    return shader


def _shift_one_way(x: int, y: int) -> Pixel:
    """Two chevrons pointing up, on a dark plate. The view rotates it."""
    edge = min(x, y, 15 - x, 15 - y)
    if edge == 0:
        return TRANSPARENT
    across = int(abs(x + 0.5 - 8.0))
    if across <= 4 and any(0 <= y - apex - across <= 1 for apex in (3, 8)):
        return (150, 244, 176, 255)
    return (30, 52, 50, 255) if edge > 1 else (22, 36, 38, 255)


def _shift_pad(pair: int) -> Callable[[int, int], Pixel]:
    """A teleporter: pair 1 is a ring round a dot, pair 2 two rings, pair 3 a
    ring round a cross, so the pairs differ in shape as well as colour."""
    ink = _SHIFT_PAD_COLOURS[pair]
    radii = (6.0, 3.2) if pair == 2 else (6.0,)

    def shader(x: int, y: int) -> Pixel:
        dx, dy = x + 0.5 - 8.0, y + 0.5 - 8.0
        d = math.hypot(dx, dy)
        if d > 7.4:
            return TRANSPARENT
        if any(abs(d - radius) <= 0.75 for radius in radii) or d <= 0.9:
            return ink
        if pair == 3 and d <= 3.6 and (abs(dx) <= 0.6 or abs(dy) <= 0.6):
            return ink
        return (18, 22, 40, 255)

    return shader


def _shift_mover_frames() -> list[list[str]]:
    """The mover facing down, up, left and right."""
    front = [
        "....hhhhhh....",
        "..hhHHHHHHhh..",
        ".hHHHHHHHHHHh.",
        ".hHwwHHHHwwHh.",
        ".hHwpHHHHwpHh.",
        ".hHHHHHHHHHHh.",
        "..hHHmmmmHHh..",
        "...hhhhhhhh...",
        "..bBBBBBBBBb..",
        ".bBBBccccBBBb.",
        ".bBBBccccBBBb.",
        "..bBBBBBBBBb..",
        "..tTt....tTt..",
        "..ttt....ttt..",
    ]
    back = [
        "....hhhhhh....",
        "..hhHHHHHHhh..",
        ".hHHHHHHHHHHh.",
        ".hHHHHHHHHHHh.",
        ".hHHhhhhhhHHh.",
        ".hHHHHHHHHHHh.",
        "..hHHHHHHHHh..",
        "...hhhhhhhh...",
        "..bBBBBBBBBb..",
        ".bBBbBBBBbBBb.",
        ".bBBbBBBBbBBb.",
        "..bBBBBBBBBb..",
        "..tTt....tTt..",
        "..ttt....ttt..",
    ]
    right = [
        "....hhhhhh....",
        "..hhHHHHHHhh..",
        ".hHHHHHHHHHHh.",
        ".hHHHHHwwHwwh.",
        ".hHHHHHwpHwph.",
        ".hHHHHHHHHHHh.",
        "..hHHHHHmmmh..",
        "...hhhhhhhh...",
        "..bBBBBBBBBb..",
        ".bBBBBBcccBBb.",
        ".bBBBBBcccBBb.",
        "..bBBBBBBBBb..",
        "..tTt....tTt..",
        "..ttt....ttt..",
    ]
    return [front, back, [row[::-1] for row in right], right]


@project("games/shift")
def _shift(base: str) -> None:
    """Shift's board is 16 x 16 tiles drawn three times their size. Whatever
    comes in colours also comes in shapes or counts: crates and their targets
    share a glyph, plates and gates share a number of pips, and each teleporter
    pair has its own number of rings."""
    tex = os.path.join(base, "assets/textures")
    write_png(os.path.join(tex, "floor.png"), 16, 16, _shift_floor)
    write_png(os.path.join(tex, "wall.png"), 16, 16, _shift_wall(False))
    write_png(os.path.join(tex, "wall_front.png"), 16, 16, _shift_wall(True))
    write_png(os.path.join(tex, "ice.png"), 16, 16, _shift_ice)
    write_strip(os.path.join(tex, "pit.png"), 16, 16, [_shift_pit(False), _shift_pit(True)])
    write_strip(os.path.join(tex, "crates.png"), 16, 16, [_shift_crate(c) for c in range(4)])
    write_strip(os.path.join(tex, "targets.png"), 16, 16, [_shift_target(c) for c in range(4)])
    write_png(os.path.join(tex, "home.png"), 16, 16, _shift_home)
    write_strip(
        os.path.join(tex, "plates.png"),
        16,
        16,
        [_shift_plate(c, pressed) for c in (1, 2, 3) for pressed in (False, True)],
    )
    write_strip(
        os.path.join(tex, "gates.png"),
        16,
        16,
        [_shift_gate(c, is_open) for c in (1, 2, 3) for is_open in (False, True)],
    )
    write_png(os.path.join(tex, "one_way.png"), 16, 16, _shift_one_way)
    write_strip(os.path.join(tex, "pads.png"), 16, 16, [_shift_pad(p) for p in (1, 2, 3)])
    write_sheet(
        os.path.join(tex, "mover.png"),
        _shift_mover_frames(),
        {
            "h": (44, 76, 120, 255),
            "H": (118, 190, 248, 255),
            "w": (255, 255, 255, 255),
            "p": (18, 26, 46, 255),
            "m": (36, 60, 100, 255),
            "b": (176, 118, 34, 255),
            "B": (248, 196, 82, 255),
            "c": (255, 232, 150, 255),
            "t": (40, 44, 60, 255),
            "T": (92, 98, 122, 255),
        },
        outline=(14, 16, 26, 255),
    )
    ink = (14, 16, 26, 255)
    write_png(
        os.path.join(tex, "hint.png"),
        16,
        16,
        outlined(shift(arrow(14, (255, 226, 92, 255), "right"), 1, 1), ink),
    )
    write_png(
        os.path.join(tex, "star_full.png"),
        16,
        16,
        outlined(shift(star(14, (255, 214, 84, 255)), 1, 1), ink),
    )
    write_png(
        os.path.join(tex, "star_empty.png"),
        16,
        16,
        outlined(shift(star(14, (62, 66, 90, 255)), 1, 1), ink),
    )
    write_sprite(
        os.path.join(tex, "lock.png"),
        [
            "....ssssss....",
            "...ss....ss...",
            "...ss....ss...",
            "...ss....ss...",
            "..bbbbbbbbbb..",
            "..bBBBBBBBBb..",
            "..bBBBkkBBBb..",
            "..bBBBkkBBBb..",
            "..bBBBBkBBBb..",
            "..bBBBBkBBBb..",
            "..bBBBBBBBBb..",
            "..bbbbbbbbbb..",
        ],
        {
            "s": (170, 176, 196, 255),
            "b": (120, 92, 36, 255),
            "B": (214, 170, 70, 255),
            "k": (40, 36, 30, 255),
        },
        outline=ink,
    )
    write_png(
        os.path.join(tex, "backdrop.png"),
        32,
        32,
        lambda x, y: (27, 30, 42, 255) if (x + y) % 8 == 0 else (21, 23, 33, 255),
    )
    audio = os.path.join(base, "assets/audio")
    write_wav(os.path.join(audio, "step.wav"), blip(0.05, 300, 50, gain=0.2))
    write_wav(
        os.path.join(audio, "push.wav"),
        mix(noise_burst(0.09, 38, 3, 0.26), tone(0.09, 92, "triangle", 26, 0.3)),
    )
    write_wav(os.path.join(audio, "slide.wav"), zap(0.22, 980, 520, 7, 0.14))
    write_wav(os.path.join(audio, "bump.wav"), tone(0.07, 104, "square", 30, 0.2))
    write_wav(
        os.path.join(audio, "fall.wav"),
        mix(thud(0.32, 68, 5, 0.6), zap(0.2, 320, 70, 9, 0.16)),
    )
    write_wav(os.path.join(audio, "home.wav"), arp(["E5", "A5"], 0.06, "triangle", 10, 0.3))
    write_wav(os.path.join(audio, "plate.wav"), tone(0.05, note("E5"), "square", 40, 0.16))
    write_wav(
        os.path.join(audio, "gate.wav"),
        seq(tone(0.06, note("C4"), "saw", 18, 0.2), tone(0.1, note("G4"), "saw", 14, 0.2)),
    )
    write_wav(os.path.join(audio, "warp.wav"), zap(0.26, 300, 1400, 5, 0.2))
    write_wav(os.path.join(audio, "undo.wav"), zap(0.08, 520, 330, 20, 0.15))
    write_wav(os.path.join(audio, "hint.wav"), arp(["A5", "E6"], 0.07, "sine", 8, 0.3))
    write_wav(os.path.join(audio, "stuck.wav"), arp(["E4", "C4", "A3"], 0.1, "triangle", 7, 0.3))
    write_wav(os.path.join(audio, "star.wav"), tone(0.2, note("E6"), "triangle", 12, 0.3))
    write_wav(
        os.path.join(audio, "solved.wav"),
        mix(
            arp(["C5", "E5", "G5", "C6", "E6"], 0.08, "square", 8, 0.22, 3.0),
            delayed(chord(["C4", "G4"], 0.5, "triangle", 5, 0.16), 0.32),
        ),
    )
    write_wav(os.path.join(audio, "select.wav"), blip(0.04, 520, 60, gain=0.18))
    write_wav(os.path.join(audio, "deny.wav"), tone(0.12, 140, "square", 16, 0.2))


#: Cascade's five tile colours, by colour index: red, blue, green, gold, violet.
_CASCADE_COLOURS: list[Pixel] = [
    (232, 92, 98, 255),
    (92, 152, 246, 255),
    (98, 200, 120, 255),
    (246, 202, 80, 255),
    (174, 116, 232, 255),
]
_CASCADE_TILE = 20


def _cascade_inset(x: int, y: int, size: int, radius: float) -> float:
    """How many pixels inside a rounded square's outline a pixel sits; zero or
    less is outside it."""
    cx = min(x, size - 1 - x) + 0.5
    cy = min(y, size - 1 - y) + 0.5
    if cx < radius and cy < radius:
        return radius - math.hypot(radius - cx, radius - cy)
    return min(cx, cy)


def _cascade_body(base: Pixel, size: int = _CASCADE_TILE) -> Callable[[int, int], Pixel]:
    """A raised rounded tile: dark outline, a bevel lit from the top left, and a
    face that darkens slightly towards the bottom."""
    light, dark, edge = shade(base, 62), shade(base, -58), shade(base, -112)

    def shader(x: int, y: int) -> Pixel:
        depth = _cascade_inset(x, y, size, 4.0)
        if depth <= 0.0:
            return TRANSPARENT
        if depth <= 1.0:
            return edge
        if depth <= 2.2:
            return light if x + y < size - 1 else dark
        return shade(base, 12 - (24 * y) // size)

    return shader


def _cascade_glyph(index: int, size: int = _CASCADE_TILE) -> Callable[[int, int], bool]:
    """The shape stamped on each colour, so a tile is told apart by silhouette
    as well as hue: disc, diamond, triangle, star, plus."""
    c = (size - 1) / 2.0
    points = star(11, (255, 255, 255, 255))
    offset = (size - 11) // 2

    def disc_(x: int, y: int) -> bool:
        return math.hypot(x - c, y - c) <= 4.3

    def diamond_(x: int, y: int) -> bool:
        return abs(x - c) + abs(y - c) <= 5.0

    def triangle_(x: int, y: int) -> bool:
        rise = y - (c - 4.5)
        return 0.0 <= rise <= 8.6 and abs(x - c) <= rise * 0.6 + 0.5

    def star_(x: int, y: int) -> bool:
        return points(x - offset, y - offset)[3] > 0

    def plus_(x: int, y: int) -> bool:
        return (abs(x - c) <= 1.5 and abs(y - c) <= 4.6) or (abs(y - c) <= 1.5 and abs(x - c) <= 4.6)

    return [disc_, diamond_, triangle_, star_, plus_][index]


def _cascade_tile(index: int) -> Callable[[int, int], Pixel]:
    """A plain tile: the body with its glyph embossed, shadow one pixel below."""
    base = _CASCADE_COLOURS[index]
    body, inside = _cascade_body(base), _cascade_glyph(index)
    light, dark = shade(base, 96), shade(base, -78)

    def shader(x: int, y: int) -> Pixel:
        pixel = body(x, y)
        if pixel[3] == 0:
            return pixel
        if inside(x, y):
            return light
        return dark if inside(x, y - 1) else pixel

    return shader


def _cascade_bomb(index: int) -> Callable[[int, int], Pixel]:
    """A bomb: a black ball on the tile, still carrying the colour's glyph on
    its face, with a lit fuse at the top right."""
    base = _CASCADE_COLOURS[index]
    body, inside = _cascade_body(shade(base, -30)), _cascade_glyph(index)
    c = (_CASCADE_TILE - 1) / 2.0
    spark = sprite(
        ["..y..", ".yWy.", "yWWWy", ".yWy.", "..y.."],
        {"y": (255, 196, 64, 255), "W": (255, 250, 220, 255)},
    )

    def ball(x: int, y: int) -> Pixel:
        pixel = body(x, y)
        if pixel[3] == 0:
            return pixel
        reach = math.hypot(x - c, y - c - 0.5)
        if reach > 7.3:
            return pixel
        if inside(x, y):
            return shade(base, 70)
        if reach > 6.2:
            return (8, 8, 12, 255)
        if math.hypot(x - 6.0, y - 6.5) <= 1.5:
            return (132, 132, 150, 255)
        return (36, 34, 46, 255)

    return layer(ball, shift(spark, 14, 1))


def _cascade_line(index: int) -> Callable[[int, int], Pixel]:
    """A line clearer: the plain tile with a white arrowhead on each edge,
    pointing along the row and the column it will take."""
    arrows = sprite(
        [
            "....................",
            ".........WW.........",
            "........WWWW........",
            ".......WWWWWW.......",
            "....................",
            "....................",
            "....................",
            "...W............W...",
            "..WW............WW..",
            ".WWW............WWW.",
            ".WWW............WWW.",
            "..WW............WW..",
            "...W............W...",
            "....................",
            "....................",
            "....................",
            ".......WWWWWW.......",
            "........WWWW........",
            ".........WW.........",
            "....................",
        ],
        {"W": (255, 255, 255, 255)},
    )
    base = _CASCADE_COLOURS[index]
    return layer(_cascade_tile(index), outlined(arrows, shade(base, -120)))


def _cascade_ice(index: int) -> Callable[[int, int], Pixel]:
    """The plain tile under a sheet of ice: washed out, frosted round the rim,
    with two glints across it. The glyph still shows through."""
    tile = _cascade_tile(index)

    def shader(x: int, y: int) -> Pixel:
        pixel = tile(x, y)
        if pixel[3] == 0:
            return pixel
        depth = _cascade_inset(x, y, _CASCADE_TILE, 4.0)
        if depth <= 1.0:
            return (96, 150, 200, 255)
        if depth <= 2.2:
            return (232, 246, 255, 255)
        if (x - y) in (-6, -5, 3) and 3 <= x + y <= 30:
            return (250, 253, 255, 255)
        return over((196, 230, 255, 104), pixel)

    return shader


def _cascade_stone() -> Callable[[int, int], Pixel]:
    """A block of stone: speckled grey, bevelled like a tile, cracked."""
    body = _cascade_body((122, 126, 138, 255))
    grain = speckle((122, 126, 138, 255), 14, 5)
    cracks = sprite(
        [
            "....................",
            "....................",
            "....................",
            ".......k............",
            "......k.............",
            "......kk............",
            ".......k....k.......",
            "......k....k........",
            ".....k.....kk.......",
            "............k.......",
            "...........k........",
            "....k......k........",
            "....kk......k.......",
            ".....k..............",
            "......k.....k.......",
            "...........k........",
            "....................",
        ],
        {"k": (66, 68, 80, 255)},
    )

    def shader(x: int, y: int) -> Pixel:
        pixel = body(x, y)
        if pixel[3] == 0 or _cascade_inset(x, y, _CASCADE_TILE, 4.0) <= 2.2:
            return pixel
        crack = cracks(x, y)
        return crack if crack[3] else grain(x, y)

    return shader


def _cascade_prism() -> Callable[[int, int], Pixel]:
    """A prism: a white-edged gem on a dark tile, each facet a different colour,
    because it belongs to none of them."""
    body = _cascade_body((58, 52, 88, 255))
    c = (_CASCADE_TILE - 1) / 2.0
    facets = [(255, 122, 132, 255), (255, 218, 104, 255), (118, 222, 142, 255), (112, 172, 255, 255)]

    def shader(x: int, y: int) -> Pixel:
        pixel = body(x, y)
        if pixel[3] == 0:
            return pixel
        reach = abs(x - c) + abs(y - c)
        if reach > 7.0:
            return pixel
        if reach > 5.8 or reach <= 1.6:
            return (255, 255, 255, 255)
        return facets[(0 if x < c else 1) + (0 if y < c else 2)]

    return shader


def _cascade_cursor(size: int = 22) -> Callable[[int, int], Pixel]:
    """Four corner brackets round a cell: the keyboard and gamepad cursor."""

    def brackets(x: int, y: int) -> Pixel:
        ex, ey = min(x, size - 1 - x), min(y, size - 1 - y)
        on = (1 <= ex <= 2 and 1 <= ey <= 6) or (1 <= ey <= 2 and 1 <= ex <= 6)
        return (255, 255, 255, 255) if on else TRANSPARENT

    return clipped(outlined(clipped(brackets, size, size), (16, 16, 28, 255)), size, size)


def _cascade_backdrop(width: int, height: int) -> Callable[[int, int], Pixel]:
    """The table the board sits on: a dusk gradient crossed by faint diagonal
    bands, darkening towards the edges."""
    blend = gradient_v(height, (30, 34, 66, 255), (12, 12, 26, 255))

    def shader(x: int, y: int) -> Pixel:
        pixel = blend(x, y)
        lift = 5 if ((x + y) // 14) % 2 == 0 else 0
        edge = math.hypot((x - width / 2) / (width / 2), (y - height / 2) / (height / 2))
        return shade(pixel, lift - int(max(0.0, edge - 0.55) * 26))

    return shader


@project("games/cascade")
def _cascade(base: str) -> None:
    """Cascade's tiles differ in shape as well as hue, so a board stays readable
    without relying on colour alone, and every special keeps its colour's glyph.
    One texture per thing a cell can hold, so a tile is a single sprite."""
    tex = os.path.join(base, "assets/textures")
    size = _CASCADE_TILE
    for index, letter in enumerate("abcde"):
        write_png(os.path.join(tex, f"tile_{letter}.png"), size, size, _cascade_tile(index))
        write_png(os.path.join(tex, f"bomb_{letter}.png"), size, size, _cascade_bomb(index))
        write_png(os.path.join(tex, f"line_{letter}.png"), size, size, _cascade_line(index))
        write_png(os.path.join(tex, f"ice_{letter}.png"), size, size, _cascade_ice(index))
    write_png(os.path.join(tex, "stone.png"), size, size, _cascade_stone())
    write_png(os.path.join(tex, "prism.png"), size, size, _cascade_prism())
    write_png(os.path.join(tex, "cursor.png"), 22, 22, _cascade_cursor())
    gold, dim = (250, 208, 84, 255), (58, 62, 84, 255)
    write_png(
        os.path.join(tex, "star_full.png"),
        16,
        16,
        outlined(shift(star(14, gold), 1, 1), (120, 78, 20, 255)),
    )
    write_png(
        os.path.join(tex, "star_empty.png"),
        16,
        16,
        outlined(shift(star(14, dim), 1, 1), (96, 102, 128, 255)),
    )
    write_sprite(
        os.path.join(tex, "lock.png"),
        [
            "...kkkk...",
            "..k....k..",
            "..k....k..",
            "..k....k..",
            ".gggggggg.",
            ".gggkkggg.",
            ".gggkkggg.",
            ".ggggkggg.",
            ".gggggggg.",
        ],
        {"k": (150, 156, 178, 255), "g": (104, 110, 134, 255)},
        outline=(26, 28, 40, 255),
    )
    write_png(os.path.join(tex, "backdrop.png"), 240, 135, _cascade_backdrop(240, 135))

    audio = os.path.join(base, "assets/audio")
    write_wav(os.path.join(audio, "pop.wav"), blip(0.08, 660, 34, gain=0.3))
    write_wav(
        os.path.join(audio, "pop_big.wav"),
        mix(blip(0.12, 440, 22, gain=0.3), thud(0.16, 110, 2, 0.4)),
    )
    # One note for every link of a chain. The game plays it at a pitch that
    # climbs a pentatonic scale with each link, so a long chain is heard rising
    # rather than repeating, and it takes one file rather than one per step.
    write_wav(
        os.path.join(audio, "chain.wav"),
        mix(tone(0.22, note("C5"), "square", 9.0, 0.22), tone(0.22, note("C6"), "sine", 12.0, 0.12)),
    )
    write_wav(os.path.join(audio, "bomb.wav"), explosion(0.42, 9, 0.6))
    write_wav(os.path.join(audio, "line.wav"), zap(0.26, 1400, 260, 8.0, 0.28))
    write_wav(os.path.join(audio, "prism.wav"), arp(["E5", "G5", "B5", "E6", "G6", "B6"], 0.045, "sine", 7.0, 0.24, 3.0))
    write_wav(os.path.join(audio, "stone.wav"), mix(noise_burst(0.14, 26, 17, 0.4), thud(0.16, 70, 4, 0.5)))
    write_wav(os.path.join(audio, "ice.wav"), arp(["B6", "E7"], 0.03, "sine", 30.0, 0.22, 2.0))
    write_wav(os.path.join(audio, "special.wav"), mix(zap(0.18, 320, 980, 6.0, 0.2), delayed(tone(0.12, note("E6"), "sine", 14.0, 0.2), 0.1)))
    write_wav(os.path.join(audio, "fall.wav"), noise_burst(0.14, 30, 5, 0.28))
    write_wav(os.path.join(audio, "move.wav"), blip(0.03, 520, 70, gain=0.14))
    write_wav(os.path.join(audio, "select.wav"), arp(["G5", "C6"], 0.04, "square", 18.0, 0.18))
    write_wav(os.path.join(audio, "deny.wav"), blip(0.12, 150, 20, square=True, gain=0.2))
    write_wav(os.path.join(audio, "target.wav"), arp(["C5", "G5", "C6"], 0.06, "triangle", 8.0, 0.3))
    for step, name in enumerate(["E5", "A5", "E6"], start=1):
        write_wav(os.path.join(audio, f"star_{step}.wav"), tone(0.3, note(name), "sine", 8.0, 0.32))
    write_wav(
        os.path.join(audio, "win.wav"),
        mix(arp(["C5", "E5", "G5", "C6", "E6"], 0.08, "square", 6.0, 0.22), delayed(chord(["C4", "G4", "E5"], 0.5), 0.32)),
    )
    write_wav(os.path.join(audio, "lose.wav"), arp(["E4", "C4", "A3", "F3"], 0.13, "triangle", 5.0, 0.3))
    write_wav(os.path.join(audio, "row.wav"), thud(0.2, 62, 12, 0.6))
    write_wav(os.path.join(audio, "warn.wav"), seq(tone(0.08, note("A5"), "square", 4.0, 0.18), silence(0.04), tone(0.08, note("A5"), "square", 4.0, 0.18)))
    write_wav(os.path.join(audio, "freeze.wav"), arp(["E6", "B5", "G5", "E5"], 0.05, "sine", 6.0, 0.24, 3.0))
    write_wav(os.path.join(audio, "clear.wav"), sweep(0.5, 480, 1180, 5, 0.45))


@project("games/shellkeep")
def _shellkeep(base: str) -> None:
    """Shellkeep's rooms are built in code from boxes, so its art is two tiling
    greys that each room tints, a crosshair and the health pips."""
    tex = os.path.join(base, "assets/textures")
    write_png(os.path.join(tex, "wall.png"), 64, 64, brick(32, (196, 190, 182, 255), (92, 88, 84, 255)))
    write_png(
        os.path.join(tex, "floor.png"), 64, 64, flagstone(32, (176, 172, 166, 255), (84, 80, 76, 255))
    )
    write_png(os.path.join(tex, "crosshair.png"), 32, 32, crosshair())
    write_png(os.path.join(tex, "pip_full.png"), 14, 14, disc(14, (226, 82, 88, 255)))
    write_png(os.path.join(tex, "pip_empty.png"), 14, 14, ring(14, (120, 118, 128, 220), 2.0))
    audio = os.path.join(base, "assets/audio")
    write_wav(os.path.join(audio, "type.wav"), blip(0.04, 520, 60, gain=0.18))
    write_wav(os.path.join(audio, "error.wav"), blip(0.14, 150, 18, square=True, gain=0.22))
    write_wav(os.path.join(audio, "door.wav"), thud(0.3, 70, 5, 0.6))
    write_wav(os.path.join(audio, "torch.wav"), noise_burst(0.35, 9, 21, 0.3))
    write_wav(os.path.join(audio, "quest.wav"), sweep(0.4, 520, 1040, 6, 0.4))
    write_wav(os.path.join(audio, "hurt.wav"), sweep(0.22, 380, 110, 12, 0.5))
    write_wav(os.path.join(audio, "slay.wav"), noise_burst(0.25, 16, 8, 0.4))
    write_wav(os.path.join(audio, "win.wav"), sweep(0.9, 392, 1568, 3, 0.45))


# --------------------------------------------------------------------------- #


def main(argv: list[str]) -> int:
    names = [a for a in argv if not a.startswith("-")]
    listing = "--list" in argv
    targets = names or list(PROJECTS)
    unknown = [n for n in targets if n not in PROJECTS and f"games/{n}" not in PROJECTS]
    if unknown:
        print("unknown project(s): %s" % ", ".join(unknown), file=sys.stderr)
        print("known: %s" % ", ".join(PROJECTS), file=sys.stderr)
        return 2
    for name in targets:
        key = name if name in PROJECTS else f"games/{name}"
        base = os.path.join(ROOT, key)
        if not os.path.isdir(base):
            print("skip %s (no such directory)" % key)
            continue
        if listing:
            print(key)
            continue
        WRITTEN.clear()
        PROJECTS[key](base)
        print("%s: %d asset(s)" % (key, len(WRITTEN)))
        for p in sorted(WRITTEN):
            print("    %-52s %7d bytes" % (os.path.relpath(p, ROOT), os.path.getsize(p)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
