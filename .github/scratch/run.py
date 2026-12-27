"""Temporary. Runs "test:times ..." and prints what matters of each, then the probe on each variant of the app."""
import glob, json, os, pathlib, re, shutil, subprocess, sys, time

UDID, PLAIN = os.environ["UDID"], os.environ.get("PLAIN") == "true"
TESTS, VARIANTS = os.environ.get("TESTS", "").split(), os.environ.get("VARIANTS", "").split()
COMMON = ["-scheme", "TabsUITests", "-destination", f"id={UDID}", "-derivedDataPath", "build/DerivedData"]


def show(*parts, sep=" "):
    print(*parts, sep=sep, flush=True)


def build():
    result = subprocess.run(["xcodebuild", "build-for-testing", *COMMON, "CODE_SIGNING_ALLOWED=NO"],
                            capture_output=True, text=True)
    lines = [l for l in result.stdout.splitlines() if "error:" in l or "warning: " in l and "/Tabs" in l]
    show("BUILD", "failed" if result.returncode else "ok", *sorted(set(lines))[:30], sep="\n  ")
    return result.returncode == 0


def test(only, bundle, times="1"):
    repeat = ["-test-iterations", times] if times != "1" else []
    result = subprocess.run(
        ["xcodebuild", "test-without-building", *COMMON, f"-only-testing:TabsUITests/{only}", *repeat,
         "-resultBundlePath", bundle, "-collect-test-diagnostics", "never"],
        capture_output=True, text=True)
    return (result.stdout + result.stderr).splitlines()


def run(name, times, label=""):
    started = time.time()
    lines = test(f"ScreenTests/{name}", f"build/{name}{label}.xcresult", times)
    ended = [l for l in lines if re.match(r"Test Case .*(passed|failed|skipped) \(", l)]
    passed = sum(" passed (" in l for l in ended)
    show(f"RESULT {name}{label}: {passed} of {times} passed in {time.time() - started:.0f} s")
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
            show("  FAILED", line.split("] : ", 1)[-1][:900])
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


def replace(path, old, new):
    file = pathlib.Path(path)
    text = file.read_text()
    assert text.count(old) == 1, (path, old, text.count(old))
    file.write_text(text.replace(old, new))


PATCHES = {
    "late": lambda: replace("Tabs/Views/ContentView.swift", "        _ = path.popLast()\n",
                            "        Task { try? await Task.sleep(for: .seconds(1)); _ = path.popLast() }\n"),
    "always": lambda: replace("Tabs/Views/ContentView.swift", "                if !trashedSubscriptions.isEmpty {\n",
                              "                if true {\n"),
}


def probe(variant):
    """The app from another commit ("v0.3.0"), or this one with a patch ("late")."""
    shutil.rmtree("Tabs")
    source = "HEAD"
    if variant != "head" and variant not in PATCHES:
        subprocess.run(["git", "fetch", "-q", "--depth", "1", "origin", variant], check=True)
        source = "FETCH_HEAD"
    subprocess.run(["git", "checkout", "-q", source, "--", "Tabs"], check=True)
    PATCHES.get(variant, lambda: None)()
    replace("Tabs/TabsApp.swift", "struct TabsApp: App {\n",
            "struct TabsApp: App {\n    private let probe: Void = Probe.start()\n")
    shutil.copy(".github/scratch/Probe.swift", "Tabs/")
    shutil.copy(".github/scratch/ProbeTests.swift", "TabsUITests/")
    show(f"=== PROBE of {variant}")
    if not build():
        return
    log = pathlib.Path("/tmp/animations.txt")
    log.unlink(missing_ok=True)
    subprocess.run(["xcrun", "simctl", "uninstall", UDID, "com.sahilramani.tabs"])
    lines = test("ProbeTests", f"build/probe-{variant}.xcresult")
    show(*[l[:230] for l in lines if "PROBE " in l or "error: -[" in l] or lines[-25:], sep="\n  ")
    # Each state once, with the first time it was seen.
    if log.exists():
        seen = set()
        for entry in re.split(r"\n(?=\d)", log.read_text()):
            first, _, rest = entry.partition("\n")
            state = re.sub(r"age -?\d+", "", rest)
            if rest.strip() and state not in seen:
                seen.add(state)
                show(first, rest[:2500])


if TESTS:
    if not build():
        sys.exit(1)
    for spec in TESTS:
        run(*spec.split(":"))
if PLAIN:
    replace("Tabs/Views/SheetButtons.swift", "simultaneousGesture(TapGesture())", "self")
    if build():
        run("testPullingASheetPicksNothing", "1", "-without")
for variant in VARIANTS:
    try:
        probe(variant)
    except Exception as error:
        show("PROBE FAILED", variant, repr(error))
hangs = pathlib.Path("/tmp/hangs.txt")
show("=== hangs", hangs.read_text() if hangs.exists() else "none")
crashes()
