#!/bin/sh
# Builds and runs the Core unit tests (no XCTest needed).
# swiftc only allows top-level code in a file named main.swift, so the test file is copied into build/ under that name.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p build/tests
cp Tests/CoreTests.swift build/tests/main.swift
swiftc -swift-version 5 Sources/Core/*.swift build/tests/main.swift -o build/coretests
build/coretests
