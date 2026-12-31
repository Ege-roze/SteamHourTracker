#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 6 SteamHourTracker/Clock.swift SteamHourTracker/SteamData.swift Tests/Checks.swift Tests/main.swift -o .build/checks
.build/checks
