#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$d/../../../scripts/harness-cracore.sh" ]]; then
    cd "$d/../../.."
else
    cd "$d/../../pi"
fi
export HOME="$(mktemp -d "$d/mock.XXXXXX")"
trap 'rm -rf "$HOME"' EXIT
export CFFIXED_USER_HOME="$HOME" CRA_DATA_DIR="$HOME" PI_DATA_DIR="$HOME" TMPDIR="$HOME/"
source scripts/harness-cracore.sh
python3 -IS - "$HOME/image.png" <<'PY'
import sys, zlib, struct, random
def n(x): return struct.pack('>I',x)
def chunk(t,data): return n(len(data))+t+data+n(zlib.crc32(t+data))
r=random.Random(6323)
data=b''.join(b'\0'+bytes(r.getrandbits(8) for _ in range(512*3)) for _ in range(512))
open(sys.argv[1],'wb').write(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',n(512)+n(512)+bytes([8,2,0,0,0]))+chunk(b'IDAT',zlib.compress(data))+chunk(b'IEND',b''))
PY
sed '/^import CloudKit$/d' Sources/Cra/Services/PiSharedCloud.swift > "$HOME/Adapter.swift"
cat "$d/Panel.swift.in" > "$HOME/Panel.swift"
sed -n '/^    func accept() {/,/^    }$/p; /^    @MainActor struct OriginalReview {/,/^    }$/p; /^    func export(/,/^    }$/p' Sources/Cra/UI/Settings/PiSharedDocuments.swift >> "$HOME/Panel.swift"
echo '}' >> "$HOME/Panel.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
 Sources/Cra/Services/{PiDocumentArchive,PiSharedDocument}.swift Sources/Cra/UI/Notes/PiNoteStore.swift \
 "$HOME/Adapter.swift" "$HOME/Panel.swift" "$d/CloudMock.swift" "$d/ShareTest.swift" -o "$HOME/t"
"$HOME/t" "$HOME"
