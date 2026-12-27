"""Counts why each view's body ran again, per launch, from SwiftUI's own log."""
import collections, json, sys
names, counts = {}, collections.defaultdict(collections.Counter)
for line in sys.stdin:
    try:
        event = json.loads(line)
    except ValueError:
        continue
    pid, message = event.get("processID"), event.get("eventMessage", "")
    if event.get("subsystem") == "scratch":
        names[pid] = message
    else:
        counts[pid][message] += 1
for pid, counter in counts.items():
    print(names.get(pid, pid))
    for message, count in counter.most_common(7):
        print(f"  {count:7} {message[:260]}")
