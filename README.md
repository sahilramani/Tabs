<p align="center">
  <img src="docs/branding/logo-512.png" alt="Tabs" width="160" />
</p>

# Tabs

Keeps tabs on your subscriptions. A **privacy-first** iOS app that finds
recurring charges by scanning bank statements — **100% on-device**. Your
screenshots, PDFs, and financial data **never leave your phone**. There is no
networking layer in this app by design.

## Get the app

The beta is open on [TestFlight](https://testflight.apple.com/join/5kyPqh7J) —
iPhone, iOS 17 or later, no invite needed. It ships with four months of
fictional statements from a bank that does not exist, so you can watch the
whole detection flow without pointing it at your own data.

Alpha software: detection accuracy depends heavily on how your bank formats
its statements, and only a handful of formats have been tested. Reports of
charges it misses or misreads are the most useful feedback, especially from
credit unions, regional banks, and banks outside the US.

To build from source instead, see [Requirements](#requirements).

## How it works

1. **Import** a subscription any of four ways from the add sheet:
   - **Scan a screenshot** — pick one or more images; Apple's **Vision**
     framework (`VNRecognizeTextRequest`) OCRs them locally, and the text is put
     back into rows from where it stands in the picture.
   - **Import a PDF statement** — **PDFKit** (`PDFDocument`) extracts the text
     locally.
   - **Import a folder** of statements at once — more history, stronger
     detection.
   - **Add manually** — name, price, and billing cycle, no statement needed.
2. **Detect** — a heuristic parser groups statement lines by merchant, clusters
   them by amount, and surfaces the ones that behave like subscriptions.
3. **Review** — a human-in-the-loop step. You edit the detected name, price, and
   cycle before anything is saved. Subscriptions you already track are updated
   instead of added again, and a cancelled one that was charged anyway is
   pointed out.
4. **Save** — selected items are written to a local **SwiftData** store and a
   local renewal reminder is scheduled via `UNUserNotificationCenter`.

Once saved, a subscription can be **cancelled** (kept for your records, dropped
from the spend total, reminders stopped) or **deleted** — deletes move to a
**Trash** and can be restored until you empty it.

## Requirements

- Xcode 26 or later (the design layer uses the iOS 26 `glassEffect` symbol;
  see the build note below). Builds clean on Xcode 27.
- iOS 17.0+ at runtime

Open `Tabs.xcodeproj` and run on a device or simulator.

> Note: a simulator's photo library has no statements in it. To test the
> screenshot path, drag the made-up bank screens in `TabsTests/Screens` onto the
> simulator.

## Project structure

```
Tabs/
├── TabsApp.swift                      # App entry; local-only SwiftData container
├── AppInfo.swift                      # Version + release-stage strings (ALPHA badge)
├── Models/
│   ├── BillingCycle.swift             # Billing cadence, date math, cycle inference
│   ├── Subscription.swift             # SwiftData @Model (persistence, rollover, cancel state)
│   ├── ChargeRecord.swift             # Persisted statement evidence behind a subscription
│   ├── ScannedSubscriptionDraft.swift # Transient detection candidate
│   ├── ReviewCaption.swift            # Review-sheet caption copy (statement counts)
│   └── CurrencyFormat.swift           # Shared locale-aware currency formatting
├── Services/
│   ├── LocalStatementScannerService.swift  # Vision + PDFKit extraction
│   ├── StatementRows.swift                 # Charges from where text stands in a picture
│   ├── RecurringChargeDetector.swift       # Recurring-charge heuristics
│   ├── SubscriptionMatcher.swift           # Which drafts continue a saved subscription
│   ├── SubscriptionKeywordCatalog.swift    # Modular brand registry (extend here)
│   └── NotificationManager.swift           # Local renewal reminders
├── Views/
│   ├── ContentView.swift              # Home: spend summary, active + cancelled lists
│   ├── ImportSheetView.swift          # Add sheet: scan / PDF / folder / manual
│   ├── ScanReviewView.swift           # Review/edit drafts, duplicate flags, save
│   ├── SubscriptionDetailView.swift   # One subscription: billing, reminder; cancel/restore/delete
│   ├── AddSubscriptionView.swift      # Manual entry form
│   ├── EditSubscriptionView.swift     # Name and price of a saved subscription
│   ├── SubscriptionFields.swift       # The name and price rows both forms share
│   ├── SampleStatementsView.swift     # Bundled sample statements: read, then import
│   ├── TrashView.swift                # Deleted subscriptions: restore or empty
│   ├── AboutView.swift                # About sheet: version + privacy stance
│   ├── PDFDocumentPicker.swift        # UIDocumentPickerViewController (PDFs + folders)
│   ├── NameField.swift                # Editable name that wraps instead of scrolling away
│   ├── RenewalDatePicker.swift        # Next renewal, with a calendar that opens below it
│   ├── SheetButtons.swift             # Close, cancel, and save buttons in the bar of a sheet
│   ├── Route.swift                    # The screens that open on top of the home screen
│   └── BrandStyle.swift               # Deterministic monogram avatars (no bundled logos)
├── DesignSystem/
│   ├── Theme.swift                    # Semantic colors, type ramp, spacing, glass surface
│   └── FittingLayouts.swift           # Rows and messages that fit at every text size
└── PrivacyInfo.xcprivacy              # App Store privacy manifest
TabsTests/
├── RecurringChargeDetectorTests.swift # Detector, cycle-inference, and lifecycle tests
├── ScreenshotScanTests.swift          # Reads the made-up bank screens in Screens/
├── StatementRowsTests.swift           # Rows from the positions of texts
├── SubscriptionMatcherTests.swift     # Importing the next statement
├── ReviewCaptionTests.swift           # Review-sheet caption copy
├── ModelStoreTests.swift              # The list survives upgrades and unreadable stores
├── NameFieldTests.swift               # Names stay on one line of text
├── SubscriptionReminderTests.swift    # Per-subscription reminder lead time + fire dates
└── PendingReminderTests.swift         # What reaches the notification center
TabsUITests/
└── ScreenTests.swift                  # Every screen at several text sizes, with screenshots
```

## Extending detection

Add brands in **one place** — `SubscriptionKeywordCatalog.defaultRules`:

```swift
BrandRule("Crunchyroll", aliases: ["crunchyroll", "crunchy roll"]),
```

The money-matching regex and detection heuristics (amount clustering, cadence
regularity, statement-vocabulary filtering) live in
`RecurringChargeDetector.swift`, with unit coverage in `TabsTests/`.

## Design system

The visual language ("Vital Green" accent, iOS 26 Liquid Glass) lives in
`Tabs/DesignSystem/Theme.swift` — semantic colors, an SF Pro type ramp,
spacing/radius scales, and the `tabsGlass()` surface — backed by named color
sets in `Assets.xcassets`.

> **Build note:** `tabsGlass()` uses `glassEffect` on iOS 26, so the project
> requires the **Xcode 26 SDK** to compile. It still runs on iOS 17+ via a
> `.regularMaterial` fallback.

## Privacy guarantees

- No `URLSession`, no analytics SDKs, no remote endpoints anywhere.
- SwiftData container is configured with `cloudKitDatabase: .none` (no iCloud sync).
- All OCR/PDF/parsing work runs locally and asynchronously off the main thread.
- `Tabs/PrivacyInfo.xcprivacy` declares it formally: no tracking, no
  collected data types, and required-reason entries only for APIs reached
  through Apple frameworks (SwiftData/CoreData, Foundation).

The full policy is in [PRIVACY.md](PRIVACY.md); vulnerability reporting is in
[SECURITY.md](SECURITY.md).

## License

MIT — see [LICENSE](LICENSE). Contributions are covered by
[CONTRIBUTING.md](CONTRIBUTING.md) and the
[code of conduct](CODE_OF_CONDUCT.md).

Tabs has no third-party dependencies: it builds against Apple frameworks only
(SwiftUI, SwiftData, Vision, PDFKit, UserNotifications), bundles no fonts, and
ships no brand logos — the avatars you see are monograms generated from the
subscription name.

### Trademarks

Product and service names in this repository — in the detection catalog, the
sample statements, and the screenshots — are trademarks of their respective
owners. They appear only to identify the services Tabs detects. Tabs is not
affiliated with, endorsed by, or sponsored by any of them.
