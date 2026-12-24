#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/..
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_DATA_DIR="$home/app" PI_DATA_DIR="$home/app"
# Compile exactly the manager's body against the isolated AppKit substitutes.
{
  cat Tests/PiPasswordManagerTests.swift
  sed '/^import /d' Sources/Cra/UI/Onboarding/PiPasswordManager.swift
} >"$home/Manager.swift"
xcrun swiftc -swift-version 5 -parse-as-library "$home/Manager.swift" -o "$home/check"
"$home/check"
