#!/bin/bash
# Exercise the real folder sync service on an isolated synthetic data root.
# Any private marker in an attachment or the sidebar fails this test.
set -euo pipefail
cd "$(dirname "$0")/.."
home="$(mktemp -d "${TMPDIR:-/tmp}/pi-manifest-XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_DATA_DIR="$home/app" PI_DATA_DIR="$home/app"
export CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
mkdir -p "$home/app"
# A one-pixel PNG with a named, non-visual text field. The marker is neither
# part of the rendered pixel nor in any user file.
python3 -IS - "$home/fixture.png" <<'PY'
import struct,sys,zlib
def chunk(name,data):
    return struct.pack(">I",len(data))+name+data+struct.pack(">I",zlib.crc32(name+data))
header=struct.pack(">2I5B",1,1,8,2,0,0,0)
with open(sys.argv[1],"wb") as out:
    out.write(b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",header)+chunk(b"tEXt",b"Comment\x00PI_MARK_IMAGE_METADATA")+
              chunk(b"IDAT",zlib.compress(b"\0\x12\x34\x56"))+chunk(b"IEND",b""))
PY
(
  sed -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Tests/PiSyncManifestTests.swift@' scripts/test-store.sh >"$home/compile.sh"
  source "$home/compile.sh"
  "$TEST_DIR/store-tests" "$home"
)
