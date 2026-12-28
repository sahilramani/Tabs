# Changelog

All notable changes to Tabs are recorded here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
While Tabs is pre-1.0 it ships as an **alpha**: the data model and detection
heuristics may still change between releases.

## [Unreleased]

### Added
- Checks that GitHub had no Mac for start again by themselves. They used to stay
  red although nothing had run.

## [0.3.1] - 2026-12-27

### Added
- Several screenshots can be scanned at once, and a scan of more than one
  document shows how far it is.
- The review points out a subscription that was charged after you cancelled it.
- About links to the privacy policy.
- `scripts/make-icon-layers.py` splits the icon artwork into the four layers
  Icon Composer needs for a layered iOS 26+ app icon, asserting every shape in
  the source SVG lands in exactly one layer.
- `make screens` opens every screen at four text sizes, in light and dark, and
  saves screenshots. The *iOS versions* workflow does the same, along with the
  unit tests, on iOS 17.5 through 27.3 and on iPhone Duo.

### Changed
- A subscription's price is its latest charge. It was the average of all
  charges found, which is a price nobody pays once it has changed.
- Reminders arrive at nine in the morning and say when the subscription renews.
  They came at the time of day it was entered, and said "soon".
- A scan that finds nothing says what Tabs looks for, and offers to add the
  subscription by hand. It was an alert titled "Couldn't Import".
- The home screen has one button to add the first subscription instead of two,
  and no warning sign above it.
- The lines between rows start at the name, and the cards on the review screen
  fade out under the Save button.
- About shows the app's icon, and the build number behind the version.
- The privacy policy and About say that a backup of the iPhone includes the
  list, as it does for every app.
- CI builds and tests against the iOS 27 SDK (Xcode 27) as well as Xcode 26,
  on the newest iOS each has instead of the first simulator listed.
- Rows on the home screen fade out under the add button, which used to sit on
  top of whichever price was there.
- From iOS 26 on, sheets are closed and saved with the system's symbols instead
  of words, and the questions before deleting a subscription or emptying the
  trash come out of the button that asks. They used to point at the middle of
  the list.
- A subscription's name and price are edited in a sheet. The alerts they used
  to open can't wrap a long name, and iOS 27.1 draws the text field in them off
  center.
- The site points at the open TestFlight beta instead of an App Store release
  that has not shipped, and no longer advertises iPad support.

### Fixed
- Scanning a screenshot of a bank app finds the charges in it. Text recognition
  reads a picture one column at a time, so no merchant was ever on a line with
  its amount, and the scan came back empty. A name that comes out one letter
  off still counts as the same merchant. A whole page saved as one long picture
  works too, and so does a photo taken at an angle.
- Importing a newer statement keeps the earlier charges of a subscription, the
  name you gave it, and a yearly cycle that a single charge can't show. It used
  to replace all of that, and to add a renamed subscription a second time.
- Typing a price keeps every digit. On iOS 26.5, 25 could end up as $2.00, and
  on iOS 17, a change to a price in a foreign currency was lost.
- Statements that write dates as "Dec 18" no longer lose every merchant that
  Tabs doesn't know by name.
- Money that comes in isn't taken for a charge, nor a date like 18.12.2026 for
  a price, and a known brand has to start a word: "Paws" isn't AWS.
- Tabs no longer crashes on launch on early iOS 27.2 runtimes when a renewal
  is overdue. Rolling the date forward used `Date`'s `>=`, which those
  runtimes are missing.
- Opening the trash no longer freezes Tabs on iOS 17. The screen rebuilt itself
  without end.
- From iOS 18 on, scrolling a sheet or pulling it down no longer presses the
  button under the finger, which could pick an import option or open a link.
- The next renewal always reads Dec 30, 2026, and its calendar opens below the
  row. From iOS 26 on, the detail screen used to open with 12/30/26.
- A subscription that renews on the 31st stays on the 31st. Rolling it through
  February used to move it to the 28th for good.
- Renewal reminders keep coming when Tabs isn't opened. Each subscription had
  one reminder, and the next was only scheduled when the app came to the
  foreground, so a forgotten subscription went quiet after one cycle. Tabs now
  schedules up to a year of monthly renewals, within the limit iOS puts on
  pending notifications, and tops them up whenever it is opened.
- Reminders resume after notification permission is turned back on. A
  subscription saved while it was off never got one.
- Reminders that iOS refuses are tried again. iOS 27 can turn them down right
  after notifications are allowed, and Tabs gave up. It now asks again, there
  and whenever it is opened.
- The "Renewal reminders are off" banner follows the answer to the permission
  prompt right away, and also appears when iOS refuses the reminders.
- A store that can't be opened is set aside instead of deleted, and Tabs says
  so. It used to remove the database and start empty without a word.
- iPhone Duo: the review screen's chips wrap instead of running off the card
  when folded, the import sheet's captions wrap, and the buttons that close or
  save a sheet no longer scroll away with its title. Unfolded, every list keeps
  to a readable width, with its title above it.
- Every screen survives accessibility text sizes. Names were cut down to a
  letter, prices clipped, buttons truncated, and the ALPHA badge read "ALP...".
  Text now scales with the user's setting throughout, a name wraps in full
  while it is being edited too, and a value moves below its label once the two
  no longer fit on one line. Messages that outgrow the screen scroll, and a
  scan can still be cancelled.
- Statement lines, dates in the trash and on cancelled rows, the privacy note
  and the app version are dark enough to read. In light mode, the charges behind
  a detected subscription were green on gray and all but invisible.
- VoiceOver reads out the Cancel button during a scan. It was merged into the
  scan's status, which never mentioned it.
- A merchant seen only once no longer arrives pre-selected as a monthly
  subscription. A single sighting leaves no gap to measure a cycle from, so the
  draft is badged "Seen once — check the cycle" and left deselected rather than
  adding a guessed monthly amount to the spend total. An annual charge like
  Amazon Prime was being counted as $151.68 a month.
- `make run` no longer fails when Simulator.app is missing from an Xcode
  install; the app still installs and launches headlessly.

## [0.3.0] - 2026-08-30

### Added
- Sample statements ship with the app — four fictional months from a bank that
  doesn't exist, readable in full before importing, so the detector can be
  tried without handing it a real bank statement. Four months because
  detection needs three sightings of a charge before it will call something
  recurring; a single statement finds nothing.
- A privacy policy page at <https://www.sahilramani.com/Tabs/privacy.html>,
  generated from `PRIVACY.md` so the hosted policy and the one in the
  repository cannot drift apart. CI fails if they do.

### Changed
- Scoped to iPhone. iPad and Mac Catalyst are off until those layouts actually
  exist, rather than shipping a stretched phone layout as tablet support.
- Locked to portrait. Every screen was designed and captured portrait, and
  rotating only stretched them.
- Signed builds read the Apple Developer Team ID from `ASC_TEAM_ID` instead of
  carrying it in the committed project, so contributors aren't pushed onto a
  team they don't belong to. `make device`, `make archive`, and `make export`
  now fail with a readable message when it isn't set.
- `samples/` generates the whole four-month set; the single-month fixture it
  replaces could not produce a detection at all.

### Fixed
- Social share cards. `og:image` pointed at the `github.io` address, which only
  redirects to the site's real domain, and scrapers generally don't follow
  redirects for images.
- The site now enforces HTTPS. The custom domain had an approved certificate,
  but enforcement was off, so `http://` was answered as-is.

## [0.2.0] - 2026-08-19

### Added
- Per-subscription reminder lead time — each subscription now has its own
  "Reminder" setting (on renewal day up to 7 days before) on the detail screen.
- The detector now surfaces merchants that recur on a regular cadence but with
  varying amounts (gas stations, utilities) as deselected review candidates
  badged "Amounts vary — looks one-off", instead of hiding them.
- Import sheet: the floating add button opens a single sheet with all four
  paths — scan a screenshot, import a PDF statement, import a folder, or add
  manually.

### Changed
- Redesigned all four core screens per the app-screens design handoff:
  - **Home** — plain left-aligned monthly-spend header with dimmed cents,
    Active/Cancelled sections, renewal subtitles that turn green inside the
    3-day window, a gear button for About, and a floating Liquid Glass add
    button (replaces the bottom import bar).
  - **Review** — one card per candidate with a selection circle, editable name
    and price, cycle/renewal/charge-count chips, an expandable
    statement-evidence box, an "Already tracked — will update" badge (duplicates
    now stay selected and update in place), and a pinned "Save N subscriptions"
    capsule. The caption reports candidates, statements, and the month window.
  - **Detail** — centered monogram header with a status capsule, tappable
    Price/Billing cycle/Next renewal/Reminder rows, First detected + Matched
    charges provenance card, and centered Cancel/Restore and Delete rows
    (Delete confirms, then moves to the Trash).
- New app icon — a browser-tab-bar mark with the active tab in Vital Green,
  rendered from `branding/tabs-icon.svg` via `scripts/make-icon.sh`. The README
  logo is regenerated from the same source to match.
- Redesigned the GitHub Pages landing (`docs/index.html`) — dark on-brand
  marketing page with hero, how-it-works, features, privacy, and FAQ.

### Fixed
- Changing the billing cycle in the scan review screen now recomputes the
  renewal date, so a draft saved as yearly no longer keeps a monthly renewal.

## [0.1.0] - 2026-06-14

First alpha.

### Added
- On-device statement import: scan a screenshot (Vision OCR) or import a PDF /
  folder of PDFs (PDFKit). Nothing leaves the device.
- Recurring-charge detection that groups statement lines by merchant, splits a
  merchant into price clusters, and surfaces likely subscriptions.
- Review screen: edit a draft's name, price, and billing cycle before saving;
  inspect the statement lines behind each detection.
- Duplicate guard on import — a draft is matched to an existing subscription by
  brand and price, so re-importing updates in place instead of duplicating, and
  distinct same-brand plans stay separate.
- Local persistence (SwiftData) and renewal reminders (local notifications).
- Subscription lifecycle: cancel/restore (kept in an archive), and a **trash**
  with restore and empty — deletes are undoable.
- Editing the billing cycle realigns the next renewal date to the new cadence.
- Multi-currency display (USD, EUR, GBP detected from statement symbols).
- Monthly-equivalent spend summary across active subscriptions.

### Security & privacy
- No networking layer, no analytics, no tracking. iCloud sync disabled.
- App Store privacy manifest declares no data collection.

[Unreleased]: https://github.com/sahilramani/Tabs/compare/v0.3.1...HEAD
[0.3.1]: https://github.com/sahilramani/Tabs/releases/tag/v0.3.1
[0.3.0]: https://github.com/sahilramani/Tabs/releases/tag/v0.3.0
[0.2.0]: https://github.com/sahilramani/Tabs/releases/tag/v0.2.0
[0.1.0]: https://github.com/sahilramani/Tabs/releases/tag/v0.1.0
