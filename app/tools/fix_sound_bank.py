#!/usr/bin/env python3
"""Changes a SoundFont so that Apple's AUSampler doesn't crash on it.

    python3 fix_sound_bank.py original.sf2 fixed.sf2

AUSampler loses a loop's end in the two cases below. It then loops at the sample's end instead, and
reads just before the loop's own memory when it goes round, which now and then crashes the app.

- Loops that end where their sample ends (the grand piano, the strings). The SoundFont spec asks
  for 8 sample points after a loop, so they are added, in the silence the bank already has between
  samples. Each is what comes next in the loop, and only the sample's end moves.
- The string ensembles and the music box, which start up to 2000 points into their samples. They get sample entries
  of their own that begin that much later in the same audio, and no start offset.
"""
import struct
import sys

POINTS, RECORD = 8, 46
START_OFFSET, SAMPLE = 0, 53   # generator numbers of the SoundFont spec
LATE_STARTERS = ("Strings_1", "Strings_2", "Music Box")


def chunks(data, start, end):
    while start < end:
        name, size = bytes(data[start:start + 4]), struct.unpack_from("<I", data, start + 4)[0]
        if name in (b"RIFF", b"LIST"):
            yield bytes(data[start + 8:start + 12]), start + 8, size
            yield from chunks(data, start + 12, start + 8 + size)
        else:
            yield name, start + 8, size
        start += 8 + size + (size & 1)


def text(data, at):
    return bytes(data[at:at + 20]).split(b"\0")[0].decode("latin1")


def add_room_after_loops(data, where):
    original = bytes(data)
    audio, audio_size = where[b"smpl"]
    headers, size = where[b"shdr"]
    records = [headers + i for i in range(0, size - RECORD, RECORD)]   # the last one is a terminator
    starts = sorted({struct.unpack_from("<I", data, r + 20)[0] for r in records} | {audio_size // 2})
    changed = 0
    for r in records:
        start, end, loop, loop_end = struct.unpack_from("<IIII", data, r + 20)
        if loop_end - loop < POINTS or loop_end > end or end - loop_end >= POINTS:
            continue
        new_end = loop_end + POINTS
        if new_end > next(s for s in starts if s >= end):
            sys.exit(f"{text(data, r)}: no room after the sample")
        if any(original[audio + 2 * end:audio + 2 * new_end]):
            sys.exit(f"{text(data, r)}: there is sound after the sample")
        for i in range(end, new_end):
            data[audio + 2 * i:audio + 2 * i + 2] = original[audio + 2 * (loop + i - loop_end):][:2]
        struct.pack_into("<I", data, r + 24, new_end)
        changed += 1
    print(f"{changed} of {len(records)} samples got room after their loop")


def bake_start_offsets(data, where):
    instruments, instruments_size = where[b"inst"]
    zones, generators = where[b"ibag"][0], where[b"igen"][0]
    headers, headers_size = where[b"shdr"]
    terminator = headers + headers_size - RECORD
    added = {}   # (sample, offset) -> its new entry
    for at in range(instruments, instruments + instruments_size - 22, 22):
        if text(data, at) not in LATE_STARTERS:
            continue
        first, last = (struct.unpack_from("<H", data, at + i)[0] for i in (20, 42))
        shared = 0   # the first zone has no sample: its settings are for all of them
        for zone in range(first, last):
            begin, end = (struct.unpack_from("<H", data, zones + 4 * z)[0] for z in (zone, zone + 1))
            found = {struct.unpack_from("<H", data, generators + 4 * g)[0]: generators + 4 * g + 2
                     for g in range(begin, end)}
            offset = shared
            if START_OFFSET in found:
                offset = struct.unpack_from("<H", data, found[START_OFFSET])[0]
                struct.pack_into("<H", data, found[START_OFFSET], 0)
            if SAMPLE not in found:
                shared = offset
            elif offset:
                sample = struct.unpack_from("<H", data, found[SAMPLE])[0]
                number = added.setdefault((sample, offset), headers_size // RECORD - 1 + len(added))
                struct.pack_into("<H", data, found[SAMPLE], number)
    entries = bytearray()
    for sample, offset in added:
        entry = bytearray(data[headers + RECORD * sample:][:RECORD])
        struct.pack_into("<I", entry, 20, struct.unpack_from("<I", entry, 20)[0] + offset)
        entry[:20] = f"{text(entry, 0)[:14]}+{offset}".encode("latin1").ljust(20, b"\0")
        entries += entry
    if terminator + RECORD != len(data):
        sys.exit("The sample list is not the last thing in the bank")
    data[terminator:terminator] = entries
    for name in (b"sfbk", b"pdta", b"shdr"):   # the chunks that grew
        size = where[name][0] - 4
        struct.pack_into("<I", data, size, struct.unpack_from("<I", data, size)[0] + len(entries))
    print(f"{len(added)} sample entries added for {', '.join(LATE_STARTERS)}")


def main(source, target):
    data = bytearray(open(source, "rb").read())
    where = {name: (start, size) for name, start, size in chunks(data, 0, len(data))}
    add_room_after_loops(data, where)
    bake_start_offsets(data, where)
    open(target, "wb").write(data)


if __name__ == "__main__":
    main(*sys.argv[1:])
