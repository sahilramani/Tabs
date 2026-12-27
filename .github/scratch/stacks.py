"""Prints the heaviest path of each recorded hang, without the tree drawing."""
import glob, re
for path in sorted(glob.glob("/tmp/sample-*.txt")):
    print("===", path)
    text = open(path, errors="replace").read()
    if "Call graph:" not in text:
        print(text[:500]); continue
    shown = 0
    for line in text.split("Call graph:", 1)[1].split("Total number", 1)[0].splitlines():
        match = re.match(r"^[ +!:|]*(\d+) (.*)$", line)
        if not match:
            continue
        depth, count, frame = len(line) - len(line.lstrip(" +!:|")), int(match[1]), match[2]
        frame = re.sub(r"\s+\[0x.*", "", frame)
        if shown < 60 or "Tabs.debug.dylib" in frame:
            print(f"{depth:4} {count:6} {frame[:170]}")
            shown += 1
        if shown > 160:
            break
