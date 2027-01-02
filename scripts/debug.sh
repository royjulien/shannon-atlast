#!/usr/bin/env bash
# Has a copy of Shannon started with SHANNON_DEBUG=1 do something: scripts/debug.sh <command> [its words...]
# The commands are in Sources/Shannon/App/DebugChannel.swift. SHANNON_DEBUG_ID says which copy: "dev" (dev-run.sh) unless
# told otherwise, "test" for test-run.sh's.
set -euo pipefail
exec swift - "com.julienroy.shannon.debug.${SHANNON_DEBUG_ID:-dev}" "$@" <<'SWIFT'
import Foundation
let words = CommandLine.arguments.dropFirst()
// In one text, as that's all a notification between apps carries, with a character nobody types in between.
DistributedNotificationCenter.default().postNotificationName(.init(words.first!), object: words.dropFirst().joined(separator: "\u{1F}"), deliverImmediately: true)
SWIFT
