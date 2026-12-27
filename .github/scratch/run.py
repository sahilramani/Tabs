"""Temporary. Runs "test:times ..." and prints what matters of each, then the probe on each variant of the app."""
import glob, json, os, pathlib, re, shutil, subprocess, sys, time

UDID, PLAIN = os.environ["UDID"], os.environ.get("PLAIN", "")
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
    show(*["  " + l[:300] for l in lines if re.search(r"^\w+: (typed|the first tap)", l)], sep="\n")
    if passed == int(times):
        return True
    if not ended:
        show(*lines[-25:], sep="\n  ")
    for number, line in enumerate(lines):
        if line.startswith("On screen when"):
            tree = lines[number:number + 600]
            show(*["    | " + l[:170] for l in tree[:75]], sep="\n")
            picker = next((i for i, l in enumerate(tree) if "DatePicker," in l), None)
            if picker is not None:
                show("    | ...", *["    | " + l.strip()[:170] for l in tree[picker:picker + 90]], sep="\n")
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


def probe(variant):
    """The closing test on the app from a commit, with a record of what still moves in it."""
    commit, _, times = variant.partition(":")
    shutil.rmtree("Tabs")
    subprocess.run(["git", "fetch", "-q", "--depth", "1", "origin", commit], check=True)
    subprocess.run(["git", "checkout", "-q", "FETCH_HEAD", "--", "Tabs"], check=True)
    replace("Tabs/TabsApp.swift", "struct TabsApp: App {\n",
            "struct TabsApp: App {\n    private let probe: Void = Probe.start()\n")
    shutil.copy(".github/scratch/Probe.swift", "Tabs/")
    show(f"=== PROBE of {variant}")
    if not build():
        return
    log = pathlib.Path("/tmp/animations.txt")
    log.unlink(missing_ok=True)
    run("testScreensCloseWhenDone", times, f"-{commit[:7]}")
    # What changed besides animations, and every animation that ends when something is stuck.
    last = None
    for entry in re.split(r"\n(?=\d)", log.read_text() if log.exists() else ""):
        first, _, rest = entry.partition("\n")
        entries = [l.strip() for l in rest.splitlines() if l.strip()]
        state = sorted(l for l in entries if not l.startswith("ANIMATION"))
        moving = [l for l in entries if l.startswith("ANIMATION") and "ANIMATION match-" not in l]
        if state != last:
            show("STATE", first, state, f"{len(entries) - len(state)} animations")
            if any("TRANSITION" in l or "IGNORES" in l for l in state):
                show(*["    " + l[:260] for l in moving[:12]], sep="\n")
        last = state


if TESTS:
    mark = """        XCTAssertEqual(app.state, .runningForeground, "Pulling About down opened its link")
"""
    replace("TabsUITests/ScreenTests.swift", mark, mark + """        element("Developer").tap()
        XCTAssertTrue(
            XCUIApplication(bundleIdentifier: "com.apple.mobilesafari").wait(for: .runningForeground, timeout: 20),
            "A tap on the link in About doesn't open it"
        )
""")
    if not build():
        sys.exit(1)
    for spec in TESTS:
        name, times = spec.split(":")
        run(name, times)
if os.environ.get("DELAYED"):
    replace("Tabs/Views/SubscriptionFields.swift", """                for _ in 1...20 {
                    isFocused.wrappedValue = true
                    try? await Task.sleep(for: .milliseconds(50))
                    if isFocused.wrappedValue || Task.isCancelled { return }
                }
""", """                try? await Task.sleep(for: .milliseconds(700))
                isFocused.wrappedValue = true
""")
    if build():
        run("testMakingChanges", os.environ["DELAYED"], "-delayed")
if PLAIN:
    replace("Tabs/Views/SheetButtons.swift", "simultaneousGesture(TapGesture())", "self")
    if build():
        run("testPullingASheetPicksNothing", PLAIN, "-without")
for variant in VARIANTS:
    try:
        probe(variant)
    except Exception as error:
        show("PROBE FAILED", variant, repr(error))
if os.environ.get("TYPING"):
    shutil.copy(".github/scratch/TypingTests.swift", "TabsUITests/")
    # The field from before beside the new one, and a record of what each does.
    field = "Tabs/Views/PriceField.swift"
    replace(field, "import SwiftUI\n", '''import os
import SwiftUI

private let record = Logger(subsystem: "typing", category: "price")
''')
    replace(field, '''    var body: some View {
        TextField(placeholder, text: $text)
''', '''    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("--old") {
            TextField(placeholder, value: $price, format: .currency(code: currencyCode))
                .keyboardType(.decimalPad)
                .focused($isFocused, startsEditing: startsEditing)
                .onAppear { record.log("old appears") }
                .onDisappear { record.log("old disappears") }
                .onChange(of: price) { record.log("old price \\(price.map { "\\($0)" } ?? "none", privacy: .public)") }
                .onChange(of: isFocused) { record.log("old focus \\(isFocused, privacy: .public)") }
        } else {
            new
                .onAppear { record.log("new appears") }
                .onDisappear { record.log("new disappears") }
                .onChange(of: text) { record.log("new text \\(text, privacy: .public)") }
                .onChange(of: isFocused) { record.log("new focus \\(isFocused, privacy: .public)") }
        }
    }

    private var new: some View {
        TextField(placeholder, text: $text)
''')
    show(pathlib.Path(field).read_text())
    if build():
        for label, load in [("", 0)]:
            busy = [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL) for _ in range(load)]
            started = time.time()
            lines = test("TypingTests/testTyping", f"build/typing{label}.xcresult")
            for process in busy:
                process.kill()
            show(f"RESULT typing{label} in {time.time() - started:.0f} s, {os.cpu_count()} cores",
                 *[l[:900] for l in lines if l.startswith("TYPING") or "error: -[" in l or re.match(r"Test Case .*(passed|failed)", l)],
                 sep="\n  ")
        events = subprocess.run(["xcrun", "simctl", "spawn", UDID, "log", "show", "--style", "compact", "--last", "60m",
                                 "--predicate", 'subsystem == "typing"'], capture_output=True, text=True).stdout
        show("=== what the fields did", *[re.sub(r" (Df|Db|I|E) .*\[typing:price\]", "", l)[:160] for l in events.splitlines()], sep="\n  ")
hangs = pathlib.Path("/tmp/hangs.txt")
show("=== hangs", hangs.read_text() if hangs.exists() else "none")
crashes()
