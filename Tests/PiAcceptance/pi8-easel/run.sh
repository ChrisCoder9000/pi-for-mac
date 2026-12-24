#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
p=Tests/PiAcceptance/pi8-easel
source Tests/PiAcceptance/pi7-easel/compile.sh
python3 -I -S "$p/fixtures.py" "$temp/check"
