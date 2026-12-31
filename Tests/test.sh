#!/bin/sh
set -eu
export MACOSX_DEPLOYMENT_TARGET=14.0
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 6 SteamHourTracker/Clock.swift SteamHourTracker/SteamData.swift SteamHourTracker/SteamWire.swift Tests/WireChecks.swift Tests/Checks.swift Tests/main.swift -o .build/checks
.build/checks
swiftc -swift-version 6 -D NATIVE_IOS SteamHourTracker/Clock.swift SteamHourTracker/SteamData.swift SteamHourTracker/SteamWire.swift SteamHourTracker/SteamEngine.swift Tests/FakeConnection.swift Tests/EngineMain.swift -o .build/engine-checks
.build/engine-checks
