"""Kills the app once it has kept a core busy for 8 seconds, and records where."""
import collections, subprocess, time

history, sampled = collections.defaultdict(list), 0
while True:
    time.sleep(1)
    listing = subprocess.run(["ps", "-axo", "pid=,time=,args="], capture_output=True, text=True).stdout
    for line in listing.splitlines():
        fields = line.split(None, 2)
        if len(fields) < 3 or "/Tabs.app/Tabs" not in fields[2]:
            continue
        pid, now = fields[0], time.time()
        used = 0.0
        for part in fields[1].split(":"):
            used = used * 60 + float(part)
        history[pid].append((now, used))
        history[pid] = [entry for entry in history[pid] if entry[0] >= now - 9]
        first = history[pid][0]
        if now - first[0] < 7.5 or used - first[1] < 0.9 * (now - first[0]):
            continue
        with open("/tmp/hangs.txt", "a") as log:
            log.write(f"{time.strftime('%H:%M:%S')} {pid} {fields[2].split('Tabs.app/Tabs', 1)[1]}\n")
        if sampled < 6:
            sampled += 1
            subprocess.run(["sudo", "sample", pid, "1", "-mayDie", "-file", f"/tmp/sample-{sampled}-{pid}.txt"],
                           capture_output=True)
        subprocess.run(["kill", "-9", pid])
        history.pop(pid)
