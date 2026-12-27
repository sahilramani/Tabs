"""Temporary. Launches Tabs over and over on one simulator and counts the launches it doesn't survive."""
import glob, json, os, pathlib, re, subprocess, time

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
        if len(seen) <= 6:
            show(*[f"    {images[f['imageIndex']]} {f.get('symbol', f['imageOffset'])}"[:180] for f in thread["frames"][:90]], sep="\n")


def ui(name, times):
    """The same under a UI test, which reads the screen while it comes up."""
    started = time.time()
    result = subprocess.run(
        ["xcodebuild", "test", "-project", "Tabs.xcodeproj", "-scheme", "TabsUITests", "-destination", f"id={UDID}",
         "-derivedDataPath", "/tmp/derived-ui", f"-only-testing:TabsUITests/ScreenTests/{name}", "-test-iterations", str(times),
         "-collect-test-diagnostics", "never", "CODE_SIGNING_ALLOWED=NO"], capture_output=True, text=True)
    ended = re.findall(r"Test Case .*(passed|failed) \(", result.stdout)
    show(f"RESULT {name}: {ended.count('passed')} of {len(ended)} passed, {time.time() - started:.0f} s")
    show(*["  " + l.split("] : ", 1)[-1][:300] for l in result.stdout.splitlines() if "error: -[" in l], sep="\n")
    crashes()


# Views describe themselves to VoiceOver only while something asks, as a UI test does.
for key in ["AccessibilityEnabled", "ApplicationAccessibilityEnabled"]:
    simctl("spawn", UDID, "defaults", "write", "com.apple.Accessibility", key, "-bool", "true")

if os.environ["PART"] == "now":
    ui("testReturnEndsEditing", 25)
    if build("now"):
        launch("now", 100, 3, "--seed-review")
        launch("now", 40, 3, "--seed-demo", "--seed-import")
else:
    if build("sanitized", None, "-enableAddressSanitizer", "YES"):
        launch("sanitized", 50, 5, "--seed-review", SIMCTL_CHILD_ASAN_OPTIONS="log_path=/tmp/asan:detect_leaks=0")
        for path in sorted(glob.glob("/tmp/asan*"))[:3]:
            show("ASAN", path, pathlib.Path(path).read_text(errors="replace")[:9000], sep="\n")
    if build("v030", "v0.3.0"):
        launch("v0.3.0", 100, 3, "--seed-review")
