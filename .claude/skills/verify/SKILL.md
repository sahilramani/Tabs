---
name: verify
description: Build, run, and visually verify the Tabs iOS app in the Simulator — launch seeded demo data, capture screenshots, drive the UI.
---

# Verifying Tabs

Surface is an iOS GUI: build for the simulator, launch with seed args, screenshot, and drive taps via computer-use on the Simulator window.

## Every screen at once

`make screens` runs `TabsUITests`: every screen at four text sizes, light and dark. Screenshots land in `build/screens`. Tests can't unfold iPhone Duo, so do that by hand in the Simulator and run `testUnfolded` on its own. Start here after a layout change, and look at the `largest-` ones first. The "iOS versions" workflow does the same on iOS 17.5 to 27.3.

## Build + install + launch

```bash
UD=$(./scripts/sim-udid.sh)      # booted iPhone, or one on the newest runtime
xcodebuild -project Tabs.xcodeproj -scheme Tabs -configuration Debug \
  -destination "id=$UD" -derivedDataPath build/DerivedData build -quiet

xcrun simctl boot $UD 2>/dev/null; xcrun simctl ui $UD appearance dark
xcrun simctl install $UD build/DerivedData/Build/Products/Debug-iphonesimulator/Tabs.app
xcrun simctl launch $UD com.sahilramani.tabs --seed-demo      # bundle id is lowercase "tabs"
xcrun simctl io $UD screenshot out.png
```

## Gotchas

- Bundle id is `com.sahilramani.tabs` (lowercase t) — `com.sahilramani.Tabs` fails with FBSOpenApplicationServiceErrorDomain 4.
- `--seed-demo` only seeds an **empty** store; `simctl uninstall` first for a clean slate.
- `--seed-review` presents the review sheet with demo drafts (add `--seed-demo` too if you want duplicates flagged). DEBUG builds only.
- `--seed-import` presents the import sheet; `--seed-detail` pushes the soonest-renewing active subscription (pair it with `--seed-demo` so there is one). DEBUG builds only. Together with the two above, all four core screens can be captured without driving the UI — useful when Simulator control isn't available.
- `--seed-scanning` shows the scan card without a scan running, `--seed-nothing-found` the review after a scan without results, `--seed-reminders-off` the banner for denied notifications, and `--in-memory` starts from an empty store that is never saved. DEBUG builds only.
- For one launch at a larger text size: `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL`.
- iPhone Duo has two displays: `simctl io $UD screenshot --display=1` is the cover, `--display=3` the inner one. The one that is off captures black.
- Design sources and the app-screens handoff live in `design/`; `design/screenshots/` are the mockups, `docs/screenshots/` the real captures published on the site.
- Mouse-wheel scroll does nothing in the Simulator — use a click-drag to scroll lists.
- Saving from the review sheet triggers the notification-permission alert on first run; Allow it or reminders silently no-op.

## Flows worth driving

- Home: spend header math (active only), ≤3-day renewals green, Cancelled section dimmed/struck.
- `+` → import sheet → each row routes to its picker **after** the sheet dismisses (`performPendingImportAction`).
- Review: selection circle toggles update both Save counts; charges chip expands the evidence box; duplicates stay selected and update in place on save (spend total changes, no duplicate rows).
- Detail: Reminder menu persists per subscription; Cancel moves the row to Cancelled and drops the spend total; Delete confirms then moves to Trash (trash toolbar icon appears on Home).
