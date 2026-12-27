"""Finds the first commit after 0.3.0 that hangs, for each scenario."""
import os, shutil, subprocess, sys
UDID = os.environ["UDID"]
log = subprocess.run(["git", "log", "--reverse", "--format=%h %s", "v0.3.0..51b9367", "--", "Tabs"],
                     capture_output=True, text=True, check=True).stdout
commits = ["v0.3.0"] + [line.split()[0] for line in log.splitlines()]
subjects = {line.split()[0]: line for line in log.splitlines()}
common = ["-scheme", "TabsUITests", "-destination", f"id={UDID}", "-derivedDataPath", "build/DerivedData"]
results = {}

def test(index):
    if index in results:
        return results[index]
    commit = commits[index]
    shutil.rmtree("Tabs")
    subprocess.run(["git", "checkout", "-q", commit, "--", "Tabs"], check=True)
    build = subprocess.run(["xcodebuild", "build-for-testing", *common, "CODE_SIGNING_ALLOWED=NO", "-quiet"],
                           capture_output=True, text=True)
    if build.returncode:
        print(f"== {commit} doesn't build", [l for l in build.stdout.splitlines() if "error:" in l][:3], flush=True)
        results[index] = {}
        return {}
    print(f"== {subjects.get(commit, commit)}", flush=True)
    results[index] = {}
    for scenario in ("walk", "quick"):
        # Older versions keep what they are seeded with, so each starts afresh.
        subprocess.run(["xcrun", "simctl", "uninstall", UDID, "com.sahilramani.tabs"], capture_output=True)
        run = subprocess.run(["xcodebuild", "test-without-building", *common, "-collect-test-diagnostics", "never",
                              "-only-testing:TabsUITests/ScratchTests/test00"], capture_output=True, text=True,
                             env={**os.environ, "TEST_RUNNER_RUNS": f"none:{scenario}"})
        output = (run.stdout + run.stderr).splitlines()
        if any(l.startswith("START") for l in output):
            results[index][scenario] = not any(l.startswith("DONE") for l in output)
        print(f"  {scenario}:", {True: "HANGS", False: "ok", None: "no result"}[results[index].get(scenario)],
              *[l[:200] for l in output if "error:" in l][:2], flush=True)
    return results[index]

for scenario in ("walk", "quick"):
    good, bad = 0, len(commits) - 1
    if test(bad).get(scenario) is not True:
        print(f"## {scenario}: the newest commit doesn't hang", flush=True); continue
    if test(good).get(scenario) is not False:
        print(f"## {scenario}: 0.3.0 hangs too", flush=True); continue
    while bad - good > 1:
        middle = (good + bad) // 2
        while middle < bad and test(middle).get(scenario) is None:
            middle += 1
        if middle == bad:
            break
        if results[middle][scenario]: bad = middle
        else: good = middle
    print(f"## {scenario}: last good {commits[good]}, first bad {subjects[commits[bad]]}", flush=True)
