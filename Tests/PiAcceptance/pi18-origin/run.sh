#!/bin/bash
# CRA_APP=/path/to/Pi.app bash Tests/PiAcceptance/pi18-origin/run.sh [panes invalid]
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
app="$(cd "${CRA_APP:-build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
test -x "$app/Contents/MacOS/Pi"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
repo="$PWD"
core="${PI_CORE_DIR:-}"
sheet=()
if [[ "${CRA_TEST_SCREEN:-}" = "Cra Test Display" ]]; then sheet=(--sheet); fi
root="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
work="$(mktemp -d "$root/origin.XXXXXX")"
echo "Isolated test directory $work"
mkdir -p "$work/Tests/Scenarios" "$work/home"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures Tests/Snapshots "$work/Tests/"
cp Tests/PiAcceptance/pi18-origin/{tls.py,*.scenario} "$work/"
cd "$work"
# Record execution of the copied extension's existing 127.0.0.1-only script.
echo 'document.documentElement.dataset.piScope = location.hostname;' >> Tests/Fixtures/CommandsExtension/origin.js
while IFS= read -r name; do
    case "$name" in CRA_*|PI_*) unset "$name" ;; esac
done < <(compgen -e)
export CRA_APP="$app" TMPDIR="$work/" HOME="$work/home" CFFIXED_USER_HOME="$work/home"
if [[ $# == 0 ]]; then set -- panes invalid; fi
for mode in "$@"; do
    case "$mode" in panes|invalid) ;; *) exit 2 ;; esac
done
finish() {
    if [[ -n "${tls:-}" ]]; then kill "$tls" 2>/dev/null || true; wait "$tls" 2>/dev/null || true; fi
    rm -f private.pem certificate.pem
}
trap finish EXIT
if [[ " $* " == *" invalid "* ]]; then
    cat > local.cnf <<'CONFIG'
[req]
distinguished_name=subject
x509_extensions=ext
prompt=no
[subject]
CN=127.0.0.1
[ext]
subjectAltName=IP:127.0.0.1
basicConstraints=CA:FALSE
extendedKeyUsage=serverAuth
CONFIG
    /usr/bin/openssl req -new -x509 -nodes -newkey rsa:2048 -config local.cnf -days 1 -keyout private.pem -out certificate.pem 2>key.log
    python3 -IS tls.py >tls.log 2>&1 &
    tls=$!
    for _ in {1..100}; do if [[ -s tls.log ]]; then break; fi; sleep 0.05; done
    port="$(head -1 tls.log)"
    [[ "$port" =~ ^[0-9]+$ ]]
    /usr/bin/openssl x509 -in certificate.pem -outform DER -out certificate.der
    (
        cd "$repo"
        if [[ -n "$core" ]]; then
            CRACORE=(-I "$core" -L "$core" -lCraCore -Xlinker -rpath -Xlinker "$core")
        else
            source scripts/harness-cracore.sh
        fi
        xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" Sources/Cra/UI/Windows/CertificateWindow.swift Tests/PiAcceptance/pi18-origin/Certificate.swift -o "$work/check"
    )
    ./check "$port" ${sheet[@]+"${sheet[@]}"}
    sed "s/@TLS@/$port/g" invalid.scenario > Tests/Scenarios/pi18-origin-invalid.scenario
fi
cp panes.scenario Tests/Scenarios/pi18-origin-panes.scenario
cp prepare.scenario Tests/Scenarios/pi18-origin-prepare.scenario
status=0
export CRA_BUDGETS=report
run() {
    local name="pi18-origin-$1"
    if ! bash scripts/scenario.sh "$name" > "$name.log" 2>&1 || ! grep -Fq "$name: passed" "$name.log"; then
        tail -14 "$name.log"
        return 1
    fi
    echo "PASS $name"
}
for mode in "$@"; do
    export CRA_SCENARIO_DATA="$work/data-$mode"
    mkdir -p "$CRA_SCENARIO_DATA/home/Library/Logs/DiagnosticReports"
    # Relaunch through the harness to capture the new process's Peek logs.
    if [[ "$mode" == panes ]]; then run prepare; fi
    run "$mode" || status=1
done
if [[ -n "${tls:-}" ]]; then
    kill -0 "$tls"
    if [[ "$(cat tls.log)" != "$port" ]]; then echo "Unexpected request reached the TLS server"; exit 1; fi
    echo "PASS Untrusted TLS endpoint received no HTTP request"
fi
exit "$status"
