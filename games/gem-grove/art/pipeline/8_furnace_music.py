"""Step 8 (Furnace): compose the music as a 4-channel ProTracker module, then
let Furnace import it and render it to audio.

    python3 games/gem-grove/art/pipeline/8_furnace_music.py <out.mod>
    furnace -loglevel error -loops 0 -output <music.wav> <out.mod>

Furnace imports .mod files natively and plays them on its Amiga (Paula)
emulation, so the samples here are the raw 8-bit waves Paula would play: a
square lead, a triangle bass, a noise hi-hat and a pitch-dropping kick. The
song is C - Am - F - G, two 64-row patterns played in order 0 1, about 15
seconds, written to loop cleanly.
"""

import math
import random
import struct
import sys

# Amiga periods for octaves 1-3 (ProTracker's C-1 .. B-3).
NOTES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
PERIODS_O1 = [856, 808, 762, 720, 678, 640, 604, 570, 538, 508, 480, 453]


def period(note: str) -> int:
    name, octave = note[:-1], int(note[-1])
    return PERIODS_O1[NOTES.index(name)] >> (octave - 1)


def sample(name: str, data: bytes, volume: int = 64, loop: bool = True) -> tuple[bytes, bytes]:
    words = len(data) // 2
    header = name.encode()[:22].ljust(22, b"\0") + struct.pack(
        ">HBBHH", words, 0, volume, 0 if loop else 0, words if loop else 1)
    return header, data


def square(n: int = 32, amp: int = 64) -> bytes:
    return bytes((amp if i < n // 2 else -amp) & 0xFF for i in range(n))


def triangle(n: int = 32, amp: int = 100) -> bytes:
    vals = [int(amp * (1 - 4 * abs(i / n - 0.5))) for i in range(n)]
    return bytes(v & 0xFF for v in vals)


def noise(n: int = 1200, seed: int = 7) -> bytes:
    rng = random.Random(seed)
    return bytes(int(rng.uniform(-90, 90) * (1 - i / n) ** 3) & 0xFF for i in range(n))


def kick(n: int = 2400) -> bytes:
    out = []
    phase = 0.0
    for i in range(n):
        t = i / n
        phase += 0.09 * (1 - t) ** 2 + 0.01
        out.append(int(120 * math.sin(phase * 2 * math.pi) * (1 - t) ** 1.5))
    return bytes(v & 0xFF for v in out)


def cell(note: str | None, smp: int, effect: int = 0, param: int = 0) -> bytes:
    p = period(note) if note else 0
    return bytes([(smp & 0xF0) | (p >> 8), p & 0xFF, ((smp & 0x0F) << 4) | effect, param])


EMPTY = b"\0\0\0\0"
LEAD, BASS, HAT, KICK = 1, 2, 3, 4

# Chord roots and arpeggio tones, one chord per 16 rows.
CHORDS = [("C2", ["C3", "E3", "G3", "E3"]), ("A1", ["A2", "C3", "E3", "C3"]),
          ("F1", ["F2", "A2", "C3", "A2"]), ("G1", ["G2", "B2", "D3", "B2"])]
# The tune for pattern 1: one note every two rows, None holds.
MELODY = ["E3", None, "G3", None, "C3", None, "E3", "D3", "C3", None, "A2", None, "C3", None, "E3", None,
          "F3", None, "E3", None, "C3", None, "A2", "C3", "D3", None, "B2", None, "G2", None, None, None]


def pattern(index: int) -> bytes:
    rows = []
    for r in range(64):
        root, arp = CHORDS[r // 16]
        if index == 0:
            lead = cell(arp[(r // 2) % 4], LEAD, 0xC, 24) if r % 2 == 0 else EMPTY
        else:
            m = MELODY[r // 2] if r % 2 == 0 else None
            lead = cell(m, LEAD, 0xC, 36) if m else EMPTY
        bass = cell(root, BASS, 0xC, 48) if r % 4 == 0 else EMPTY
        hat = cell("C3", HAT, 0xC, 28) if r % 4 == 2 else EMPTY
        kck = cell("C2", KICK, 0xC, 64) if r % 8 == 0 else EMPTY
        if r == 0 and index == 0:
            kck = kck[:2] + bytes([kck[2] & 0xF0 | 0xF, 5])  # speed 5 ticks per row
        rows.append(lead + bass + hat + kck)
    return b"".join(rows)


def main() -> None:
    out = sys.argv[1] if len(sys.argv) > 1 else "song.mod"
    samples = [sample("square lead", square()), sample("triangle bass", triangle()),
               sample("noise hat", noise(), 40, loop=False), sample("kick", kick(), 64, loop=False)]
    headers = b"".join(h for h, _ in samples) + (b"\0" * 22 + struct.pack(">HBBHH", 0, 0, 0, 0, 1)) * (31 - len(samples))
    order = bytes([0, 1]) + bytes(126)
    mod = (b"Gem Grove".ljust(20, b"\0") + headers + bytes([2, 127]) + order + b"M.K."
           + pattern(0) + pattern(1) + b"".join(d for _, d in samples))
    with open(out, "wb") as fh:
        fh.write(mod)
    print(f"furnace: wrote {out} ({len(mod)} bytes, 2 patterns, 4 samples)")


if __name__ == "__main__":
    main()
