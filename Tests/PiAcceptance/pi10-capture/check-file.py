"""Check the real output in a retained, disposable Downloads directory."""
from pathlib import Path
import re
import struct
import sys
import zlib

folder = Path(sys.argv[1])
assert folder.parent.name.startswith('pi10-capture.')
downloads = folder / 'downloads'
assert len(list(downloads.iterdir())) == 1, 'Expected one output after Escape then Save'
target, = downloads.glob('*.png')
assert target.is_file() and not target.is_symlink()
blob = target.read_bytes()
assert blob.startswith(b'\x89PNG\r\n\x1a\n') and blob[12:16] == b'IHDR'
width, height = struct.unpack('>II', blob[16:24])
assert width > 0 and height > 0
offset = 8
chunks = []
while offset < len(blob):
    size, = struct.unpack('>I',blob[offset:offset+4])
    chunk = blob[offset+4:offset+8+size]
    crc, = struct.unpack('>I',blob[offset+8+size:offset+12+size])
    assert zlib.crc32(chunk) == crc
    chunks.append(chunk[:4])
    offset += size + 12
assert b'IDAT' in chunks and chunks[-1] == b'IEND'
log = Path(sys.argv[2]).read_text()
copied = re.search(r'pasteboard image copied: (\d+x\d+)', log)[1]
after = re.search(r'pasteboard image afterwrite: (\d+x\d+)', log)[1]
assert copied == after
print(f'PASS Saved one valid {width}x{height} PNG. The named test clipboard retained its {copied} image dimensions.')
