"""Temporary. Launches Tabs over and over on one simulator and counts the launches it doesn't survive."""
import glob, json, os, pathlib, re, shutil, subprocess, time

UDID, ID = os.environ["UDID"], "com.sahilramani.tabs"
REPORTS = os.path.expanduser("~/Library/Logs/DiagnosticReports/Tabs*.ips")
seen = set()


def show(*parts, sep=" "):
    print(*parts, sep=sep, flush=True)


def simctl(*arguments, **environment):
    return subprocess.run(["xcrun", "simctl", *arguments], capture_output=True, text=True, env={**os.environ, **environment})


def build(name, commit=None, *options):
    """Builds the app of a commit, or of the checkout, and installs it on an empty simulator."""
    folder = "."
    if commit:
        folder = f"/tmp/{name}"
        subprocess.run(["git", "fetch", "-q", "--depth", "1", "origin", commit], check=True)
        subprocess.run(["git", "worktree", "add", "-q", "--detach", folder, "FETCH_HEAD"], check=True)
    result = subprocess.run(
        ["xcodebuild", "build", "-project", f"{folder}/Tabs.xcodeproj", "-scheme", "Tabs", "-destination", f"id={UDID}",
         "-derivedDataPath", f"/tmp/derived-{name}", *options, "CODE_SIGNING_ALLOWED=NO"], capture_output=True, text=True)
    show("BUILD", name, "failed" if result.returncode else "ok", *[l for l in result.stdout.splitlines() if "error:" in l][:20], sep="\n  ")
    simctl("uninstall", UDID, ID)
    installed = simctl("install", UDID, f"/tmp/derived-{name}/Build/Products/Debug-iphonesimulator/Tabs.app")
    show(installed.stderr.strip())
    return result.returncode == 0 and installed.returncode == 0


def launch(label, times, seconds, *arguments, **environment):
    """Counts the launches after which the app is gone."""
    gone, started = 0, time.time()
    for _ in range(times):
        output = simctl("launch", "--terminate-running-process", UDID, ID, *arguments, **environment)
        pid = re.search(r": (\d+)", output.stdout)
        time.sleep(seconds)
        try:
            os.kill(int(pid.group(1)), 0)
        except (AttributeError, ProcessLookupError):
            gone += 1
            if not pid:
                show("  no launch:", output.stderr.strip()[:200])
    show(f"RESULT {label} {' '.join(arguments)}: gone after {gone} of {times} launches, {time.time() - started:.0f} s")
    crashes()


def crashes():
    for path in sorted(set(glob.glob(REPORTS)) - seen):
        seen.add(path)
        try:
            report = json.loads(pathlib.Path(path).read_text(errors="replace").split("\n", 1)[1])
        except Exception as error:
            show("CRASH", path, repr(error))
            continue
        thread = report["threads"][report.get("faultingThread", 0)]
        images = [image.get("name", "?") for image in report["usedImages"]]
        show("CRASH", os.path.basename(path), json.dumps(report.get("exception")), json.dumps(report.get("asi"))[:300], thread.get("queue"))
        if len(seen) > 5:
            continue
        for number, thread in enumerate(report["threads"]):
            frames = [f"{images[f['imageIndex']]} {f.get('symbol', f['imageOffset'])}" for f in thread["frames"]]
            if number == report.get("faultingThread", 0) or any(re.match("SwiftUI|Tabs|AttributeGraph", f) for f in frames):
                show(f"  thread {number}", thread.get("queue"), thread.get("name"))
                show(*["    " + f[:180] for f in frames[:110]], sep="\n")


def ui(label, times):
    """The same from a UI test, which reads the screen while it comes up."""
    tests = pathlib.Path("TabsUITests/ScreenTests.swift")
    original = tests.read_text()
    mark = "    // MARK: - Every screen\n"
    assert original.count(mark) == 1
    tests.write_text(original.replace(mark, """    func testLaunches() {
        continueAfterFailure = true
        for number in 1...TIMES {
            app.launchArguments = ["--in-memory", "--seed-review"]
            app.launch()
            XCTAssertTrue(app.navigationBars["Review"].waitForExistence(timeout: 30), "gone after launch \\(number)")
        }
    }

""".replace("TIMES", str(times)) + mark))
    started = time.time()
    result = subprocess.run(
        ["xcodebuild", "test", "-project", "Tabs.xcodeproj", "-scheme", "TabsUITests", "-destination", f"id={UDID}",
         "-derivedDataPath", "/tmp/derived-ui", "-only-testing:TabsUITests/ScreenTests/testLaunches",
         "-collect-test-diagnostics", "never", "CODE_SIGNING_ALLOWED=NO"], capture_output=True, text=True)
    tests.write_text(original)
    failed = [l.split("] : ", 1)[-1][:200] for l in result.stdout.splitlines() if "error: -[" in l]
    show(f"RESULT {label} from a UI test: {len(failed)} failures in {times} launches, {time.time() - started:.0f} s", *failed[:20], sep="\n  ")
    if "Test Case" not in result.stdout:
        show(*result.stdout.splitlines()[-25:], sep="\n  ")
    crashes()


def use_app(commit):
    """The app's own files as they were in a commit, with the current tests."""
    subprocess.run(["git", "fetch", "-q", "--depth", "1", "origin", commit], check=True)
    shutil.rmtree("Tabs")
    subprocess.run(["git", "checkout", "-q", "FETCH_HEAD", "--", "Tabs"], check=True)


# Views describe themselves to VoiceOver only while something asks, as a UI test does.
for key in ["AccessibilityEnabled", "ApplicationAccessibilityEnabled"]:
    simctl("spawn", UDID, "defaults", "write", "com.apple.Accessibility", key, "-bool", "true")

if os.environ["PART"] == "now":
    ui("now", 70)
    if build("now"):
        # As slow as the machine was when Tabs crashed.
        busy = [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL) for _ in range(os.cpu_count())]
        launch("now", 100, 5, "--in-memory", "--seed-review")
        for process in busy:
            process.kill()
else:
    if build("sanitized", None, "-enableAddressSanitizer", "YES"):
        launch("sanitized", 50, 5, "--in-memory", "--seed-review", SIMCTL_CHILD_ASAN_OPTIONS="log_path=/tmp/asan:detect_leaks=0")
        for path in sorted(glob.glob("/tmp/asan*"))[:3]:
            show("ASAN", path, pathlib.Path(path).read_text(errors="replace")[:9000], sep="\n")
    use_app("v0.3.0")
    ui("v0.3.0", 70)
