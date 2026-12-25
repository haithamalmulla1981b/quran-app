"""Prints a font file's size and table tags as a GitHub Actions notice."""
import struct
import sys

data = open(sys.argv[1], 'rb').read()
count = struct.unpack('>H', data[4:6])[0]
tags = [data[12 + 16 * i:16 + 16 * i].decode('latin1') for i in range(count)]
print(f'::notice::{sys.argv[1]}: {len(data)} bytes, tables: {" ".join(tags)}')
