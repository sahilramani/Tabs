"""Temporary. Runs "test:times test:times ..." and prints what matters of each."""
import glob, json, os, pathlib, re, subprocess, sys, time

UDID, TESTS, PLAIN = os.environ["UDID"], os.environ["TESTS"].split(), os.environ.get("PLAIN") == "true"
COMMON = ["-scheme", "TabsUITests", "-destination", f"id={UDID}", "-derivedDataPath", "build/DerivedData"]


def show(*parts, sep=" "):
    print(*parts, sep=sep, flush=True)


def build():
    result = subprocess.run(["xcodebuild", "build-for-testing", *COMMON, "CODE_SIGNING_ALLOWED=NO"],
                            capture_output=True, text=True)
    lines = [l for l in result.stdout.splitlines() if "error:" in l or "warning: " in l and "/Tabs" in l]
    show("BUILD", "failed" if result.returncode else "ok", *sorted(set(lines))[:30], sep="\n  ")
    if result.returncode:
        sys.exit(1)


def run(test, times, label=""):
    bundle = f"build/{test}{label}.xcresult"
    started = time.time()
    result = subprocess.run(
        ["xcodebuild", "test-without-building", *COMMON, f"-only-testing:TabsUITests/ScreenTests/{test}",
         "-test-iterations", times, "-resultBundlePath", bundle, "-collect-test-diagnostics", "never"],
        capture_output=True, text=True)
    lines = (result.stdout + result.stderr).splitlines()
    ended = [l for l in lines if re.match(r"Test Case .*(passed|failed) \(", l)]
    passed = sum(" passed (" in l for l in ended)
    show(f"RESULT {test}{label}: {passed} of {times} passed in {time.time() - started:.0f} s")
    if passed == int(times):
        return
    if not ended:
        show(*lines[-25:], sep="\n  ")
    # The last steps of each run that failed, and what it said.
    steps = []
    for line in lines:
        if line.startswith("Test Case") and line.endswith("started."):
            steps = []
        elif re.match(r"\s+t = ", line):
            steps.append(line.strip()[:210])
        elif "error: -[" in line or "showed no actions" in line:
            show("  FAILED", line.split("] : ", 1)[-1][:420])
            shown = [s for s in steps if not re.search(r"Checking|Capturing|Wait for|Find the (Window|Target)", s)]
            show(*["    " + s for s in shown[-14:]], sep="\n")


def crashes():
    for path in sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/Tabs*.ips"))):
        text = pathlib.Path(path).read_text(errors="replace")
        report = json.loads(text.split("\n", 1)[1])
        show("CRASH", path, report.get("captureTime"), json.dumps(report.get("exception")),
             json.dumps(report.get("termination")), json.dumps(report.get("asi")))
        images = [image.get("name", "?") for image in report["usedImages"]]
        show("  last exception:", *[f"{images[f['imageIndex']]} {f.get('symbol', f['imageOffset'])}"
                                    for f in (report.get("lastExceptionBacktrace") or [])[:25]], sep="\n    ")
        thread = report["threads"][report.get("faultingThread", 0)]
        show(f"  thread {report.get('faultingThread')} {thread.get('queue')}:",
             *[f"{images[f['imageIndex']]} {f.get('symbol', f['imageOffset'])}"[:200] for f in thread["frames"][:45]],
             sep="\n    ")


build()
for spec in TESTS:
    run(*spec.split(":"))
if PLAIN:
    buttons = pathlib.Path("Tabs/Views/SheetButtons.swift")
    text = buttons.read_text()
    assert text.count("simultaneousGesture(TapGesture())") == 1
    buttons.write_text(text.replace("simultaneousGesture(TapGesture())", "self"))
    build()
    run("testPullingASheetPicksNothing", "1", "-without")
hangs = pathlib.Path("/tmp/hangs.txt")
show("=== hangs", hangs.read_text() if hangs.exists() else "none")
crashes()
