#!/usr/bin/env python3
"""
Exports the screenshots in a test result bundle under the names the UI tests
gave them, such as largest-dark-review-2.jpeg. After a failure, what Xcode
recorded about it is in there too.

Usage: ./scripts/export-screens.py build/screens.xcresult build/screens
"""

import json, re, subprocess, sys
from pathlib import Path

bundle, output = sys.argv[1], Path(sys.argv[2])
subprocess.run(
    ["xcrun", "xcresulttool", "export", "attachments", "--path", bundle, "--output-path", str(output)],
    check=True,
)
manifest = output / "manifest.json"
count = 0
for test in json.loads(manifest.read_text()):
    for attachment in test["attachments"]:
        exported = output / attachment["exportedFileName"]
        # Xcode appends "_<index>_<UUID>" to the name a test chose.
        name = attachment["suggestedHumanReadableName"].rsplit("_", 2)[0]
        # Xcode's own names can hold characters GitHub won't store.
        name = re.sub(r'["\\/:<>|*?`\r\n]+', "", name)
        exported.rename(output / f"{name}{exported.suffix}")
        count += 1
manifest.unlink()
print(f"{count} files in {output}")
