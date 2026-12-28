#!/bin/bash
# B06 integration against installed Apple models. Never open a pack download prompt.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
unset GOOGLE_API_KEY
work=$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi-translate.XXXXXX")
echo "Translation evidence in $work"
mkdir -p "$work"/{home,tmp,Tests/Scenarios}
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cp Tests/Scenarios/{translate,translate-with-google,pi-translation-consent}.scenario "$work/Tests/Scenarios/"
cp Tests/PiAcceptance/pi18-translation/{fixture.py,Models.swift} "$work/"
cd "$work"
# Actual installed models depend on the machine. Query status before running Pi.
xcrun swift Models.swift | tee models.txt
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/tmp/"
python3 -IS fixture.py
bash test-local.sh pi-translation-consent translate translate-with-google
for file in Tests/Scenarios/local-*.scenario; do
    [[ -e "$file" ]] || continue
    bash test-local.sh "$(basename "$file" .scenario)"
done
