#!/bin/sh
# Boots a new simulator once and shuts it down again. On iOS 27 a simulator
# mishandles notification permission until it has been restarted: the request
# takes minutes, and every reminder is refused even though it was allowed.
# https://developer.apple.com/forums/thread/849449
#
# Usage: ./scripts/first-boot.sh UDID
set -e
xcrun simctl bootstatus "$1" -b
xcrun simctl shutdown "$1"
