#!/usr/bin/env python3
"""Decode a Spark Imagine I-zone image from a disk image to PPM.

The disk image is the full card image (LBA 0 is the MBR).  The raw store starts
at LBA 0x20400.  This tool only serializes the image chosen by Spark; it does
not choose pixels or alter the store.
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

SUPER_LBA = 0x20400
RAW_HEADER = 20
ZONE_A_COLOR = 1
ZONE_I = 9
ROOT_MAGIC = b"IMAG"
TILE_MAGIC = b"TILE"


def u32(data: bytes, off: int) -> int:
    return struct.unpack_from("<I", data, off)[0]


def read_disk(image: Path) -> bytes:
    with image.open("rb") as f:
        f.seek(SUPER_LBA * 512)
        sb = f.read(512)
        if len(sb) != 512:
            raise ValueError("cannot read raw-store superblock")
        if sb[:8] != b"SPKARD1\0":
            raise ValueError("not a Spark raw-store superblock")
        raw_lba, _, raw_count = struct.unpack_from("<III", sb, 68)
        if raw_count == 0:
            return b""
        records = bytearray(raw_count * 1024)
        start = raw_lba * 512
        f.seek(start)
        records[:] = f.read(len(records))
        return bytes(records)


def load_records(image: Path) -> tuple[list[dict], int]:
    records: list[dict] = []
    with image.open("rb") as f:
        f.seek(SUPER_LBA * 512)
        sb = f.read(512)
        if sb[:8] != b"SPKARD1\0":
            raise ValueError("not a Spark raw-store superblock")
        raw_lba, raw_slots, raw_count = struct.unpack_from("<III", sb, 68)
        for rid in range(1, raw_count + 1):
            f.seek((raw_lba + (rid - 1) * 2) * 512)
            rec = f.read(1024)
            if len(rec) != 1024:
                raise ValueError(f"short raw record {rid}")
            zone = rec[4]
            plen = struct.unpack_from("<H", rec, 6)[0]
            records.append(
                {
                    "id": rid,
                    "zone": zone,
                    "flags": rec[5],
                    "len": plen,
                    "t": struct.unpack_from("<I", rec, 8)[0],
                    "payload": rec[RAW_HEADER : RAW_HEADER + plen],
                }
            )
    return records, raw_count


def find_root(records: list[dict]) -> dict:
    for rec in records:
        if rec["zone"] == ZONE_I and rec["len"] == 104 and rec["payload"][:4] == ROOT_MAGIC:
            return rec
    raise ValueError("I image root not found")


def decode(image: Path, output: Path) -> dict:
    records, raw_count = load_records(image)
    by_id = {r["id"]: r for r in records}
    root = find_root(records)
    p = root["payload"]
    version = u32(p, 4)
    width, height = u32(p, 8), u32(p, 12)
    tile = u32(p, 16)
    tile_count = u32(p, 20)
    c_id, w_id = u32(p, 24), u32(p, 28)
    palette_count = u32(p, 32)
    tile_ids = [u32(p, 40 + 4 * i) for i in range(tile_count)]

    if version != 1 or tile == 0 or width % tile or height % tile:
        raise ValueError("unsupported I image root")

    cols = width // tile
    rgb = bytearray(width * height * 3)
    for tile_id in tile_ids:
        rec = by_id.get(tile_id)
        if rec is None or rec["zone"] != ZONE_I or rec["len"] != 268 or rec["payload"][:4] != TILE_MAGIC:
            raise ValueError(f"bad I tile {tile_id}")
        tp = rec["payload"]
        if u32(tp, 4) != tile:
            raise ValueError(f"tile size mismatch {tile_id}")
        tile_index = u32(tp, 8)
        if tile_index >= tile_count:
            raise ValueError(f"tile index out of range {tile_index}")
        tx = (tile_index % cols) * tile
        ty = (tile_index // cols) * tile
        for i in range(tile * tile):
            color_id = u32(tp, 12 + 4 * i)
            color = by_id.get(color_id)
            if color is None or len(color["payload"]) != 3:
                raise ValueError(f"bad A color {color_id}")
            px = tx + (i % tile)
            py = ty + (i // tile)
            o = (py * width + px) * 3
            rgb[o : o + 3] = color["payload"]

    # Count the IS/ISNT multi-target indexes that point into this I image,
    # and the explicit reason-edge records in zone 10.
    is_n = isnt_n = edges = 0
    for rec in records:
        if rec["zone"] == 8 and rec["len"] >= 16:
            kind = rec["payload"][0]
            if kind == 0:
                is_n += 1
            elif kind == 1:
                isnt_n += 1
        elif rec["zone"] == 10 and rec["len"] == 12:
            edges += 1

    with output.open("wb") as f:
        f.write(f"P6\n{width} {height}\n255\n".encode("ascii"))
        f.write(rgb)
    return {
        "root": root["id"],
        "width": width,
        "height": height,
        "tile": tile,
        "tiles": tile_count,
        "c": c_id,
        "w": w_id,
        "palette": palette_count,
        "is": is_n,
        "isnt": isnt_n,
        "edges": edges,
        "raw_count": raw_count,
    }


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("image", type=Path)
    ap.add_argument("ppm", type=Path)
    args = ap.parse_args(argv[1:])
    info = decode(args.image, args.ppm)
    print("V2 IMAGINE EXPORT " + " ".join(f"{k}={v}" for k, v in info.items()))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv))
    except Exception as e:
        print(f"imagine_export: {e}", file=sys.stderr)
        raise SystemExit(1)
