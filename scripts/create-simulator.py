#!/usr/bin/env python3
"""
Creates a simulator for a device and iOS version, and prints its UDID.

Some devices have a runtime of their own beside the regular one with the same
version (iPhone Duo on iOS 27.2 does), so this tries every installed runtime of
that version until one accepts the device.

Usage: ./scripts/create-simulator.py "iPhone Duo" 27.2
"""

import json, subprocess, sys


def simctl(*arguments):
    return subprocess.run(["xcrun", "simctl", *arguments], capture_output=True, text=True)


device, version = sys.argv[1:3]
runtimes = [
    runtime for runtime in json.loads(simctl("list", "runtimes", "--json").stdout)["runtimes"]
    if runtime["isAvailable"] and runtime.get("platform", "iOS") == "iOS"
    and (runtime["version"] + ".").startswith(version + ".")
]
for runtime in runtimes:
    created = simctl("create", f"Tabs {device}", device, runtime["identifier"])
    if created.returncode == 0:
        print(f"{device} on {runtime['name']} ({runtime['buildversion']})", file=sys.stderr)
        print(created.stdout.strip())
        sys.exit()
sys.exit(f"No installed iOS {version} runtime accepts {device}. Found: {[r['identifier'] for r in runtimes]}")
