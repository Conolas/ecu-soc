#!/usr/bin/env python3
"""Convert a raw little-endian binary into 32-bit word-per-line hex for rom_dp."""
import pathlib
import struct
import sys

if len(sys.argv) != 3:
    sys.exit("Usage: python3 sw/bin2hex.py <input.bin> <output.hex>")

data = pathlib.Path(sys.argv[1]).read_bytes()
data += b"\x00" * ((-len(data)) % 4)
words = (f"{w:08x}" for (w,) in struct.iter_unpack("<I", data))
pathlib.Path(sys.argv[2]).write_text("\n".join(words) + "\n")
print(f"Wrote {len(data) // 4} words to {sys.argv[2]}")
