//
//  ContentView.swift
//  Tabs
//
//  The home screen: total monthly spend plus every locally-stored
//  subscription, sorted by soonest renewal. The floating add button opens the
//  import sheet — screenshot scan (Vision), PDF/folder import (PDFKit), or
//  manual entry. All scanning happens locally; see
//  `LocalStatementScannerService`.
//

import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct ContentView: View {

    /// The spend figure is a display numeral, so it keeps its designed size
    /// but tracks the user's text size rather than ignoring it.
    @ScaledMetric(relativeTo: .largeTitle) private var spendFigureSize: CGFloat = 56
    /// Saved subscriptions, soonest renewal first — the app's job is to catch
    /// what's about to charge, so the most actionable rows sit at the top.
    @Query(sort: \Subscription.renewalDate, order: .forward)
    private var subscriptions: [Subscription]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The on-device scanner. Stateless, so a single shared instance is fine.
    private let scanner = LocalStatementScannerService()

    /// Re-checks past-due renewal dates when the app returns to the foreground.
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext

    // Import flow state. The sheet picks a path; the matching picker is
    // presented from here once the sheet has dismissed.
    @State private var isShowingImportSheet = false
    @State private var pendingImportAction: ImportAction?
    @State private var isShowingPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isShowingPDFPicker = false
    @State private var isShowingFolderPicker = false
    @State private var isScanning = false
    @State private var scanStatusText = ""
    private static let scanSteps = [
        "Opening your statement",
        "Reading text on-device",
        "Matching recurring charges",
        "Almost done"
    ]
    @State private var scanStep = 0
    /// The in-flight scan, held so the overlay's Cancel button can stop it.
    @State private var scanTask: Task<Void, Never>?

    // Manual-add sheet state.
    @State private var isShowingAddSheet = false

    // Sample-statement preview sheet: read the fixtures before importing them.
    @State private var isShowingSampleStatements = false
    @State private var isPendingSampleImport = false

    // About sheet state (gear button).
    @State private var isShowingAbout = false

    // Review sheet state. Held as a single identifiable value so the sheet has
    // a stable identity (avoids re-presentation loops from recomputed IDs).
    @State private var reviewItem: DraftsBox?

    /// The screens open on top of this one.
    @State private var path: [Route] = []

    #if DEBUG
    /// The `--seed-*` arguments fire once per launch. `.task` re-runs whenever
    /// this view reappears (e.g. popping back from a detail push), which would
    /// otherwise re-present the demo screen forever.
    @State private var hasSeededLaunchScreen = false
    #endif

    // Error alert state.
    @State private var errorMessage: String?

    /// True when renewal reminders silently won't fire — surfaced as a banner
    /// with a path to Settings. Only nags when there's something to remind about.
    private var remindersDisabled: Bool {
        #if DEBUG
        if CommandLine.arguments.contains("--seed-reminders-off") { return true }
        #endif
        return NotificationManager.shared.areRemindersOff && !activeSubscriptions.isEmpty
    }

    @Environment(\.openURL) private var openURL

    /// Active (non-cancelled) subscriptions; the spend total counts only these.
    private var activeSubscriptions: [Subscription] {
        subscriptions.filter(\.isActive)
    }

    /// Cancelled subscriptions, kept for their history. Most-recently cancelled
    /// first so the latest action sits at the top of the archive. Trashed
    /// records are excluded — they live in the Trash, not the archive.
    private var cancelledSubscriptions: [Subscription] {
        subscriptions.filter { $0.cancelledAt != nil && !$0.isTrashed }
            .sorted { ($0.cancelledAt ?? .distantPast) > ($1.cancelledAt ?? .distantPast) }
    }

    /// Records in the trash. Used only to badge and enable the Trash entry; the
    /// Trash screen runs its own query.
    private var trashedSubscriptions: [Subscription] {
        subscriptions.filter(\.isTrashed)
    }

    /// Combined monthly-equivalent spend across active subscriptions only.
    private var totalMonthlySpend: Decimal {
        activeSubscriptions.reduce(Decimal(0)) { $0 + $1.monthlyEquivalentPrice }
    }

    /// The currency to render the spend total in: the most common one among
    /// active subscriptions, falling back to the device currency. (Without
    /// live FX — which would breach the no-network rule — a mixed-currency
    /// total is a plain numeric sum; this at least labels it sensibly.)
    private var dominantCurrencyCode: String {
        let codes = activeSubscriptions.compactMap(\.currencyCode)
        guard !codes.isEmpty else { return CurrencyFormat.deviceCode }
        return Dictionary(grouping: codes, by: { $0 })
            .max { $0.value.count < $1.value.count }?.key ?? CurrencyFormat.deviceCode
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                subscriptionList
                if isScanning { scanningOverlay }
            }
            .readableColumn(title: "Tabs", titleMode: .large)
            .overlay(alignment: .bottom) {
                if hasAddButton { addButtonBar }
            }
            .navigationDestination(for: Route.self) { screen(for: $0) }
            // Folders and PDFs can also be dragged in from Finder (Catalyst)
            // or another app (iPad). Decoded via NSItemProvider's file-url
            // representation — the typed `dropDestination(for: URL.self)`
            // never fired for Finder drags.
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                guard !isScanning, !providers.isEmpty else { return false }
                Task {
                    var urls: [URL] = []
                    for provider in providers {
                        if let url = await Self.fileURL(from: provider) { urls.append(url) }
                    }
                    if !urls.isEmpty { handlePickedPDFs(urls) }
                }
                return true
            }
            .toolbar {
                if !trashedSubscriptions.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            path = [.trash]
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("Trash, \(trashedSubscriptions.count) item\(trashedSubscriptions.count == 1 ? "" : "s")")
                    }
                }
                if #available(iOS 26.0, *) {
                    // The badge carries its own pill, so drop the toolbar's
                    // shared glass background behind it — no bubble-in-bubble.
                    ToolbarItem(placement: .topBarTrailing) {
                        StageBadge()
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        StageBadge()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingAbout = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings and about")
                }
            }
            // Import sheet: picks a path, then the matching picker presents
            // from here once the sheet is gone.
            .sheet(isPresented: $isShowingImportSheet, onDismiss: performPendingImportAction) {
                ImportSheetView { action in
                    pendingImportAction = action
                }
            }
            // Manual entry path.
            .sheet(isPresented: $isShowingAddSheet) {
                AddSubscriptionView()
            }
            // Sample statements: readable first, imported on confirmation.
            .sheet(isPresented: $isShowingSampleStatements,
                   onDismiss: performPendingSampleImport) {
                SampleStatementsView { isPendingSampleImport = true }
            }
            .sheet(isPresented: $isShowingAbout) {
                AboutView()
            }
            // Keep renewal dates current: roll past-due dates forward by their
            // cycle on launch and whenever the app becomes active again.
            .task {
                #if DEBUG
                if !hasSeededLaunchScreen {
                    hasSeededLaunchScreen = true
                    seedLaunchScreen()
                }
                #endif
                refreshRenewals()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active { refreshRenewals() }
            }
            // Image path: PhotosPicker binds a selected item; we load its data
            // and hand it to Vision.
            .photosPicker(
                isPresented: $isShowingPhotoPicker,
                selection: $photoItem,
                matching: .images,
                photoLibrary: .shared()
            )
            .onChange(of: photoItem) { _, newItem in
                guard let newItem else { return }
                handlePickedPhoto(newItem)
            }
            // PDF path — just PDFs; the folder path presents its own picker so
            // each import-sheet entry does one obvious thing.
            .sheet(isPresented: $isShowingPDFPicker) {
                PDFDocumentPicker(
                    contentTypes: [.pdf],
                    onPick: { urls in
                        isShowingPDFPicker = false
                        handlePickedPDFs(urls)
                    },
                    onCancel: { isShowingPDFPicker = false }
                )
                .ignoresSafeArea()
            }
            // Folder path.
            .sheet(isPresented: $isShowingFolderPicker) {
                PDFDocumentPicker(
                    contentTypes: [.folder],
                    onPick: { urls in
                        isShowingFolderPicker = false
                        handlePickedPDFs(urls)
                    },
                    onCancel: { isShowingFolderPicker = false }
                )
                .ignoresSafeArea()
            }
            // Review path: presented once drafts exist.
            .sheet(item: $reviewItem) { box in
                ScanReviewView(
                    drafts: box.drafts,
                    sourceLabel: box.source,
                    statementCount: box.statementCount,
                    sourceNoun: box.sourceNoun
                )
            }
            .alert(
                "Couldn't Import",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                ),
                presenting: errorMessage
            ) { _ in
                // Every failure path can still reach manual entry, so the
                // alert is never a dead end.
                Button("Add Manually") {
                    errorMessage = nil
                    // Defer so the sheet doesn't race the alert's dismissal.
                    DispatchQueue.main.async { isShowingAddSheet = true }
                }
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
        }
    }

    // MARK: - Pushed screens

    @ViewBuilder
    private func screen(for route: Route) -> some View {
        switch route {
        case .subscription(let id):
            if let subscription = subscriptions.first(where: { $0.id == id }) {
                SubscriptionDetailView(subscription: subscription, goBack: goBack)
            }
        case .charges(let id):
            if let subscription = subscriptions.first(where: { $0.id == id }) {
                ChargesListView(subscription: subscription)
            }
        case .trash:
            TrashView(goBack: goBack)
        }
    }

    /// Closes the front screen. Screens call this instead of `\.dismiss`, which
    /// iOS 17 replaces on every layout pass, rebuilding any screen that reads it.
    private func goBack() {
        _ = path.popLast()
    }

    // MARK: - Floating add button

    /// The empty message has a button of its own, and at accessibility text
    /// sizes this one would cover the message.
    private var hasAddButton: Bool {
        !(subscriptions.isEmpty && dynamicTypeSize.isAccessibilitySize)
    }

    /// What the add button takes up at the bottom of the screen. What scrolls
    /// there keeps as much free at its end.
    private static let addButtonBarHeight: CGFloat = 104

    /// The add button, above rows that fade out on their way under it, so that
    /// it never sits on top of a price. The fade starts a little higher and is
    /// complete halfway down the button.
    ///
    /// An overlay, because a `safeAreaInset` (iOS 18) and a `safeAreaBar`
    /// (iOS 26) keep the touches beside the button from the rows there.
    private var addButtonBar: some View {
        let background = Color(uiColor: subscriptions.isEmpty ? .systemBackground : .systemGroupedBackground)
        // The import sheet is glass, so the button would show through.
        let isHidden = isScanning || isShowingImportSheet
        return ZStack(alignment: .bottomTrailing) {
            LinearGradient(colors: [background.opacity(0), background], startPoint: .top, endPoint: .center)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            addButton
                .padding(.trailing, 20)
                .padding(.bottom, 30)
        }
        .frame(height: Self.addButtonBarHeight + 24)
        .opacity(isHidden ? 0 : 1)
        .animation(.easeInOut(duration: 0.2), value: isHidden)
    }

    /// The 60 pt circular entry point to the import sheet — Liquid Glass on
    /// iOS 26, a plain accent circle earlier.
    private var addButton: some View {
        Button {
            isShowingImportSheet = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .semibold))
                .frame(width: 60, height: 60)
        }
        .modifier(AddButtonStyle())
        .disabled(isScanning)
        .accessibilityLabel("Add subscriptions")
    }

    // MARK: - Subscriptions list

    @ViewBuilder
    private var subscriptionList: some View {
        if subscriptions.isEmpty {
            ScrollsWhenTall {
                ContentUnavailableView {
                    Label("No subscriptions yet", systemImage: "creditcard.trianglebadge.exclamationmark")
                } description: {
                    Text("Scan a screenshot or import a PDF bank statement to find subscriptions — all processed privately on your device.")
                } actions: {
                    Group {
                        Button {
                            isShowingImportSheet = true
                        } label: {
                            // The longest wording that fits on one line.
                            ViewThatFits(in: .horizontal) {
                                Label("Add Subscriptions", systemImage: "plus")
                                Label("Add", systemImage: "plus")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Add Subscriptions")

                        Label("Your data never leaves this phone", systemImage: "lock.shield")
                            .font(.footnote)
                            .foregroundStyle(Theme.accent)
                    }
                    // iOS 17 makes the whole message as wide as the widest of
                    // these on one line, at large text wider than the screen.
                    .containerRelativeFrame(.horizontal) { width, _ in
                        width - 2 * Theme.Space.xxxl
                    }
                }
                .padding(.bottom, hasAddButton ? Self.addButtonBarHeight : 0)
            }
        } else {
            List {
                Section {
                    // A hair of leading inset keeps the first glyph clear of
                    // the row's clipping edge (0 shaved the "M" off MONTHLY).
                    spendHeader
                        .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 16, trailing: 4))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                    if remindersDisabled {
                        reminderBanner
                            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 12, trailing: 4))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                Section("Active") {
                    ForEach(activeSubscriptions) { subscription in
                        NavigationLink(value: Route.subscription(subscription.id)) {
                            SubscriptionRow(subscription: subscription)
                        }
                        // Soft cancel (keeps history) leads; trashing trails —
                        // it's reversible from the Trash, so no confirmation.
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                moveToTrash(subscription)
                            } label: {
                                Label("Trash", systemImage: "trash")
                            }
                            Button {
                                cancelSubscription(subscription)
                            } label: {
                                Label("Cancel", systemImage: "xmark.circle")
                            }
                            .tint(Theme.warning)
                        }
                    }
                }

                if !cancelledSubscriptions.isEmpty {
                    Section("Cancelled") {
                        ForEach(cancelledSubscriptions) { subscription in
                            NavigationLink(value: Route.subscription(subscription.id)) {
                                SubscriptionRow(subscription: subscription)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    moveToTrash(subscription)
                                } label: {
                                    Label("Trash", systemImage: "trash")
                                }
                                Button {
                                    reactivateSubscription(subscription)
                                } label: {
                                    Label("Restore", systemImage: "arrow.uturn.backward")
                                }
                                .tint(Theme.accent)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.bottom, Self.addButtonBarHeight, for: .scrollContent)
        }
    }

    // MARK: - Spend header

    /// The plain, left-aligned spend summary: caption, big tabular figure with
    /// the cents dimmed, and the active count in the accent color.
    private var spendHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MONTHLY SPEND")
                .font(.footnote.weight(.semibold))
                .kerning(0.8)
                .foregroundStyle(Theme.secondary)

            Text(Self.dimmedCents(CurrencyFormat.string(from: totalMonthlySpend, code: dominantCurrencyCode)))
                .font(.system(size: spendFigureSize, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(Theme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())

            Text("across \(activeSubscriptions.count) active subscription\(activeSubscriptions.count == 1 ? "" : "s")")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Read as one summary: "Monthly spend, $84.97, across 7 active…".
        .accessibilityElement(children: .combine)
    }

    /// Dims everything from the decimal separator on (".97") to 35% so the
    /// dollars carry the visual weight, per the design handoff.
    private static func dimmedCents(_ formatted: String) -> AttributedString {
        var attributed = AttributedString(formatted)
        let separator = Locale.current.decimalSeparator ?? "."
        if let range = attributed.range(of: separator, options: .backwards) {
            attributed[range.lowerBound..<attributed.endIndex].foregroundColor = Theme.label.opacity(0.35)
        }
        return attributed
    }

    /// Shown when notification permission is denied: renewal reminders won't
    /// fire, with a one-tap path to the system settings to turn them back on.
    private var reminderBanner: some View {
        let row = AnyLayout(HStackLayout(spacing: Theme.Space.m))
        let column = AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.m))
        // Larger text needs the width: first the button moves below it, then
        // the icon above it.
        let isButtonBelow = dynamicTypeSize > .xLarge
        let banner = dynamicTypeSize.isAccessibilitySize ? column : row
        let message = isButtonBelow ? column : row
        return banner {
            Image(systemName: "bell.slash.fill")
                .foregroundStyle(Theme.warning)
                .accessibilityHidden(true)
            message {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Renewal reminders are off")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.label)
                    Text("Turn on notifications to get a heads-up before you're charged.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                }
                if !isButtonBelow { Spacer(minLength: Theme.Space.s) }
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Button("Settings") { openURL(settingsURL) }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(Theme.accent)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.m)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(Theme.warning.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .strokeBorder(Theme.warning.opacity(0.3), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - Renewal upkeep

    /// Rolls past-due renewal dates forward by their billing cycle, then brings
    /// the pending reminders in line. Runs on launch and on every return to
    /// the foreground, where notifications may have been turned on or off in
    /// Settings. Cancelled subscriptions stay at their last renewal.
    private func refreshRenewals() {
        activeSubscriptions.forEach { $0.rollRenewalForward() }
        Task { await NotificationManager.shared.refreshReminders(in: modelContext) }
    }

    // MARK: - Lifecycle actions

    /// Soft-cancel: keep the record and its history, drop it from the spend
    /// total, and stop reminding. Reversible via Restore.
    private func cancelSubscription(_ subscription: Subscription) {
        subscription.cancelledAt = .now
        NotificationManager.shared.cancelReminder(for: subscription)
    }

    /// Restore a cancelled subscription: roll its renewal up to the present and
    /// reschedule the reminder.
    private func reactivateSubscription(_ subscription: Subscription) {
        subscription.cancelledAt = nil
        subscription.rollRenewalForward()
        let restored = subscription
        Task {
            await NotificationManager.shared.requestAuthorization()
            await NotificationManager.shared.scheduleRenewalReminder(for: restored)
        }
    }

    /// Move to the trash: hide it from every list and stop reminding, but keep
    /// the record so it can be restored. Permanent deletion happens in Trash.
    private func moveToTrash(_ subscription: Subscription) {
        subscription.moveToTrash()
        NotificationManager.shared.cancelReminder(for: subscription)
    }

    // MARK: - Import routing

    /// Presents whichever picker the import sheet chose, after the sheet has
    /// fully dismissed (presenting during dismissal drops the presentation).
    private func performPendingImportAction() {
        guard let action = pendingImportAction else { return }
        pendingImportAction = nil
        switch action {
        case .scanScreenshot:
            isShowingPhotoPicker = true
        case .importPDF:
            isShowingPDFPicker = true
        case .importFolder:
            #if targetEnvironment(macCatalyst)
            // The UIKit picker can't return a folder on the Mac; use a real
            // NSOpenPanel instead (runs its own modal loop, so no sheet state).
            let urls = PDFDocumentPicker.chooseFoldersViaOpenPanel()
            if !urls.isEmpty { handlePickedPDFs(urls) }
            #else
            isShowingFolderPicker = true
            #endif
        case .addManually:
            isShowingAddSheet = true
        case .trySampleStatements:
            isShowingSampleStatements = true
        }
    }

    /// Runs after the sample sheet is gone, matching how the pickers are
    /// presented — importing mid-dismissal drops the scanning overlay.
    private func performPendingSampleImport() {
        guard isPendingSampleImport else { return }
        isPendingSampleImport = false
        let urls = SampleStatements.urls
        if urls.isEmpty {
            errorMessage = "The sample statements are missing from this build."
        } else {
            handlePickedPDFs(urls)
        }
    }

    // MARK: - Loading state

    private var scanningOverlay: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            // Only the largest text makes the card taller than a small screen.
            if dynamicTypeSize.isAccessibilitySize {
                ScrollsWhenTall { scanningCard }
            } else {
                scanningCard
            }
        }
        .transition(.opacity)
        // Cycle the step caption while scanning.
        .task(id: isScanning) {
            guard isScanning else { return }
            scanStep = 0
            while !Task.isCancelled && isScanning {
                try? await Task.sleep(for: .seconds(1.1))
                scanStep = (scanStep + 1) % Self.scanSteps.count
            }
        }
    }

    private var scanningCard: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        return VStack(spacing: Theme.Space.l) {
            VStack(spacing: Theme.Space.l) {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.accent)

                Text(scanStatusText.isEmpty ? "Reading your statement privately…" : scanStatusText)
                    .font(.tabsSubhead)
                    .foregroundStyle(Theme.label)
                    .multilineTextAlignment(.center)

                // The largest text needs the room for the Cancel button.
                if !isLarge {
                    // Thin indeterminate accent track.
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Theme.accent)
                        .frame(height: 4)

                    // Rotating, reassuring step caption. Every step takes its
                    // space, so the card keeps its height, and one fades out
                    // before the next fades in.
                    ZStack {
                        ForEach(Self.scanSteps.indices, id: \.self) { step in
                            let isCurrent = step == scanStep
                            Text(Self.scanSteps[step])
                                .opacity(isCurrent ? 1 : 0)
                                .animation(.easeInOut(duration: 0.15).delay(isCurrent ? 0.15 : 0), value: scanStep)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)

                    scanningPromise
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Scanning statement on device")
            .accessibilityAddTraits(.updatesFrequently)

            Button("Cancel") { scanTask?.cancel() }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(Theme.secondary)
                .padding(.top, Theme.Space.xs)

            // Last, so that a small screen shows the button without scrolling.
            if isLarge {
                scanningPromise
                    .accessibilityHidden(true)
            }
        }
        .padding(Theme.Space.xxl)
        .frame(maxWidth: isLarge ? .infinity : 256)
        .tabsGlass(26)
        // Soft enough to read as elevation in light mode, not a blot.
        .shadow(color: .black.opacity(0.3), radius: 24, y: 6)
        .padding(.horizontal, Theme.Space.xl)
    }

    private var scanningPromise: some View {
        Label("Nothing is uploaded", systemImage: "lock.fill")
            .font(.caption2)
            .foregroundStyle(Theme.accent)
    }

    // MARK: - Import handlers

    /// Decodes a dragged item's file URL. Finder/Files drags deliver
    /// `public.file-url` as either a URL or its data representation.
    private static func fileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) {
        runScan(source: "screenshot") {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw StatementScanError.invalidImage
            }
            return try await scanner.scanImage(data: data)
        } cleanup: {
            photoItem = nil
        }
    }

    private func handlePickedPDFs(_ urls: [URL]) {
        // The selection may include folders, so a count of picked items is
        // misleading — use a generic label that reads well for one or many.
        runScan(source: "bank statements") {
            try await scanner.scanPDFs(at: urls)
        }
    }

    /// Shared async runner: shows the loading state, runs `work` off the main
    /// thread, then either presents the review sheet or surfaces an error.
    private func runScan(
        source: String,
        work: @escaping () async throws -> ScanBatch,
        cleanup: (() -> Void)? = nil
    ) {
        withAnimation { isScanning = true }
        scanStatusText = "Reading your \(source) privately…"

        scanTask = Task {
            defer {
                withAnimation { isScanning = false }
                scanTask = nil
                cleanup?()
            }
            do {
                let batch = try await work()
                // The user may have tapped Cancel while extraction ran; don't
                // pop the review sheet for an abandoned scan.
                guard !Task.isCancelled else { return }
                reviewItem = DraftsBox(
                    drafts: batch.drafts, source: source,
                    statementCount: batch.statementCount, sourceNoun: batch.sourceNoun
                )
            } catch is CancellationError {
                return
            } catch let error as StatementScanError {
                guard !Task.isCancelled else { return }
                errorMessage = error.errorDescription
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Sheet item plumbing

    /// `.sheet(item:)` needs an `Identifiable`. We box the drafts (plus their
    /// source label and scan metadata) so the sheet presents exactly when a
    /// scan produces results.
    private struct DraftsBox: Identifiable {
        let id = UUID()
        let drafts: [ScannedSubscriptionDraft]
        let source: String
        let statementCount: Int
        let sourceNoun: String
    }

    #if DEBUG
    /// Presents a screen straight from a launch argument, for demos and
    /// screenshots, without driving a real import:
    ///
    /// - `--seed-review` presents the review sheet with sample drafts.
    /// - `--seed-nothing-found` presents it without any.
    /// - `--seed-import` presents the import sheet.
    /// - `--seed-detail` pushes the soonest-renewing active subscription,
    ///   so it needs `--seed-demo` (or a real store) to have anything to show.
    /// - `--seed-scanning` shows the scan in progress, without one running.
    ///
    /// `--seed-reminders-off` shows the banner for denied notifications.
    private func seedLaunchScreen() {
        let arguments = CommandLine.arguments
        if arguments.contains("--seed-scanning") {
            scanStatusText = "Reading your bank statements privately…"
            isScanning = true
        }
        let isNothingFound = arguments.contains("--seed-nothing-found")
        if isNothingFound || arguments.contains("--seed-review"), reviewItem == nil {
            reviewItem = DraftsBox(
                drafts: isNothingFound ? [] : Self.demoReviewDrafts, source: "bank statements",
                statementCount: 3, sourceNoun: "statement"
            )
        }
        if arguments.contains("--seed-import") {
            isShowingImportSheet = true
        }
        if arguments.contains("--seed-detail") {
            // The top row of the Active section. Fetched, because `subscriptions`
            // doesn't have what `--seed-demo` added a moment ago yet.
            let active = ((try? modelContext.fetch(FetchDescriptor<Subscription>())) ?? []).filter(\.isActive)
            active.forEach { $0.rollRenewalForward() }
            if let soonest = active.min(by: { $0.renewalDate < $1.renewalDate }) {
                path = [.subscription(soonest.id)]
            }
        }
    }

    /// Sample drafts mirroring the design handoff's review screen, used by the
    /// `--seed-review` launch argument for demos and screenshots.
    private static var demoReviewDrafts: [ScannedSubscriptionDraft] {
        func day(_ month: Int, _ day: Int) -> Date {
            Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day))!
        }
        func tx(_ amount: Decimal, _ month: Int, _ dayOfMonth: Int, _ rawLine: String) -> ScannedTransaction {
            ScannedTransaction(amount: amount, date: day(month, dayOfMonth), rawLine: rawLine, currencyCode: "USD")
        }
        return [
            ScannedSubscriptionDraft(name: "Netflix", price: 15.49, currencyCode: "USD", transactions: [
                tx(15.49, 6, 15, "06/15 NETFLIX.COM CA  $15.49"),
                tx(15.49, 5, 15, "05/15 NETFLIX.COM CA  $15.49"),
                tx(15.49, 4, 15, "04/15 NETFLIX.COM CA  $15.49"),
                tx(15.49, 3, 15, "03/15 NETFLIX.COM CA  $15.49"),
            ]),
            ScannedSubscriptionDraft(name: "Adobe Creative Cloud", price: 22.99, currencyCode: "USD", transactions: [
                tx(22.99, 6, 22, "06/22 ADOBE CREATIVE CLOUD  $22.99"),
                tx(22.99, 5, 22, "05/22 ADOBE CREATIVE CLOUD  $22.99"),
                tx(22.99, 4, 22, "04/22 ADOBE CREATIVE CLOUD  $22.99"),
            ]),
            ScannedSubscriptionDraft(name: "Spotify", price: 11.99, currencyCode: "USD", transactions: [
                tx(11.99, 6, 5, "06/05 SPOTIFY USA  $11.99"),
                tx(11.99, 5, 5, "05/05 SPOTIFY USA  $11.99"),
            ]),
            ScannedSubscriptionDraft(name: "Shell Oil", price: 42.13, currencyCode: "USD", isSelected: false, transactions: [
                tx(42.13, 6, 12, "06/12 SHELL OIL 57444 MOUNTAIN VIEW  $42.13"),
                tx(51.72, 5, 14, "05/14 SHELL OIL 57444 MOUNTAIN VIEW  $51.72"),
                tx(38.10, 4, 11, "04/11 SHELL OIL 57444 MOUNTAIN VIEW  $38.10"),
            ], amountsVary: true),
        ]
    }
    #endif
}

/// The floating add button's chrome: Liquid Glass on iOS 26, a plain accent
/// circle with a soft shadow on iOS 17–18 (and on pre-Xcode-26 toolchains).
private struct AddButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(Theme.accent)
        } else {
            fallback(content: content)
        }
        #else
        fallback(content: content)
        #endif
    }

    private func fallback(content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(Circle().fill(Theme.accent))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

/// A row in the saved-subscriptions list. Read-only — tapping the row opens
/// `SubscriptionDetailView`, where everything (including the name) is editable.
private struct SubscriptionRow: View {
    let subscription: Subscription

    /// Side-by-side name and price stop fitting at accessibility text sizes —
    /// the name hyphenates and the price clips — so the row stacks instead.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        avatar
                        nameAndSubtitle
                    }
                    priceAndCycle
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(spacing: 12) {
                    avatar
                    nameAndSubtitle
                    Spacer()
                    priceAndCycle
                }
            }
        }
        .padding(.vertical, 4)
        // One element for VoiceOver: "Netflix, renews in 3 days, $15.49".
        .accessibilityElement(children: .combine)
    }

    // A cancelled row reads as archived, not actionable: the icon fades and
    // the text turns gray, but stays dark enough to read.
    private var avatar: some View {
        BrandAvatar(name: subscription.name)
            .opacity(subscription.isActive ? 1 : 0.55)
    }
    private var textColor: Color { subscription.isActive ? Theme.label : Theme.secondary }

    private var nameAndSubtitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(subscription.name)
                .font(.headline)
                .foregroundStyle(textColor)
            subtitle
                .font(.footnote)
        }
    }

    /// Trailing-aligned beside the name, leading-aligned once stacked.
    private var priceAndCycle: some View {
        VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 1) {
            Text(subscription.formattedPrice)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(textColor)
                .strikethrough(!subscription.isActive, color: Theme.secondary)
            if subscription.isActive, subscription.billingCycle != .monthly {
                Text(subscription.billingCycle.shortSuffix)
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    /// Renewal proximity while active — in the accent color when it's ≤3 days
    /// out (the "act now" window) — or the cancelled date once archived.
    @ViewBuilder
    private var subtitle: some View {
        if let cancelledAt = subscription.cancelledAt {
            Text("Cancelled \(cancelledAt.formatted(.dateTime.month(.abbreviated).day()))")
                .foregroundStyle(Theme.secondary)
        } else {
            let days = subscription.daysUntilRenewal
            switch days {
            case ..<0:
                Text("Renewed")
                    .foregroundStyle(Theme.secondary)
            case 0:
                Text("Renews today")
                    .foregroundStyle(Theme.accent)
            case 1...3:
                Text("Renews in \(days) day\(days == 1 ? "" : "s")")
                    .foregroundStyle(Theme.accent)
            default:
                Text("Renews \(subscription.renewalDate.formatted(.dateTime.month(.abbreviated).day()))")
                    .foregroundStyle(Theme.secondary)
            }
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: Subscription.self, inMemory: true)
}
