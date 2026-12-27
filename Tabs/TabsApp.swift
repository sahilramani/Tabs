//
//  TabsApp.swift
//  Tabs
//
//  App entry point. Sets up the local-only SwiftData container.
//
//  PRIVACY: The `ModelContainer` is configured with on-device storage and
//  CloudKit explicitly disabled — subscription data stays on this device.
//

import SwiftUI
import SwiftData

@main
struct TabsApp: App {

    /// A single, app-wide SwiftData container backed by local disk only.
    let modelContainer: ModelContainer

    @State private var storeIssue: StoreIssue?

    init() {
        #if DEBUG
        // UI tests start each launch from an empty list that is never saved.
        if CommandLine.arguments.contains("--in-memory"),
           let container = try? ModelContainer(
               for: Subscription.self,
               configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
           ) {
            modelContainer = container
            return
        }
        #endif
        let store = Self.openStore()
        modelContainer = store.container
        _storeIssue = State(initialValue: store.issue)
    }

    /// True when the unit tests host the app. Then it does no launch work at
    /// all: a launch refresh of reminders raced the tests' own refreshes.
    private static var isHostingUnitTests: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    var body: some Scene {
        WindowGroup {
            if Self.isHostingUnitTests {
                Color.clear
            } else {
                mainWindow
            }
        }
        .modelContainer(modelContainer)
    }

    private var mainWindow: some View {
        ContentView()
            #if DEBUG
            // Populate a demo dataset when launched with `--seed-demo`
            // (used for App Store screenshots and UI tests). Never runs in
            // Release; never touches a store that already has data.
            .onAppear(perform: seedDemoDataIfRequested)
            // UI tests ask for light or dark mode this way, because xcodebuild
            // ignores the switch that tests have for it.
            .preferredColorScheme(
                CommandLine.arguments.contains("--dark") ? .dark : CommandLine.arguments.contains("--light") ? .light : nil
            )
            #endif
            .alert(
                storeIssue?.title ?? "",
                isPresented: Binding(get: { storeIssue != nil }, set: { if !$0 { storeIssue = nil } }),
                presenting: storeIssue
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { issue in
                Text(issue.message)
            }
    }

    #if DEBUG
    private func seedDemoDataIfRequested() {
        guard CommandLine.arguments.contains("--seed-demo") else { return }
        let context = modelContainer.mainContext
        guard (try? context.fetchCount(FetchDescriptor<Subscription>())) == 0 else { return }

        let day: TimeInterval = 86_400

        // A few months of detected charges so the detail screen shows the
        // statement evidence behind a subscription (used for demos/screenshots).
        func monthly(_ amount: Decimal, _ merchant: String, months: Int) -> [ChargeRecord] {
            (1...months).map { i in
                let date = Date.now.addingTimeInterval(-day * 30 * Double(i))
                return ChargeRecord(
                    amount: amount,
                    date: date,
                    rawLine: "\(date.formatted(.dateTime.month(.twoDigits).day(.twoDigits))) \(merchant)",
                    currencyCode: "USD"
                )
            }
        }

        // Mirrors the design handoff's home screen: five active rows (Netflix
        // inside the ≤3-day accent window) plus one cancelled. iCloud+ starts
        // overdue, so every seeded launch rolls a renewal date forward, the
        // path that crashed at launch on early iOS 27.2 runtimes.
        let samples = [
            Subscription(name: "Netflix", price: 15.49, billingCycle: .monthly, renewalDate: .now.addingTimeInterval(day * 3), source: "bank statements", currencyCode: "USD",
                         charges: monthly(15.49, "NETFLIX.COM CA  $15.49", months: 4)),
            Subscription(name: "Spotify", price: 11.99, billingCycle: .monthly, renewalDate: .now.addingTimeInterval(day * 5), source: "bank statements", currencyCode: "USD",
                         charges: monthly(11.99, "SPOTIFY USA  $11.99", months: 3)),
            Subscription(name: "iCloud+", price: 2.99, billingCycle: .monthly, renewalDate: .now.addingTimeInterval(-day * 19), source: "bank statements", currencyCode: "USD",
                         charges: monthly(2.99, "ICLOUD+ APPLE.COM/BILL  $2.99", months: 3)),
            Subscription(name: "Disney+", price: 13.99, billingCycle: .monthly, renewalDate: .now.addingTimeInterval(day * 16), source: "bank statements", currencyCode: "USD",
                         charges: monthly(13.99, "DISNEY PLUS  $13.99", months: 3)),
            Subscription(name: "Notion", price: 8.00, billingCycle: .monthly, renewalDate: .now.addingTimeInterval(day * 19), source: "bank statements", currencyCode: "USD",
                         charges: monthly(8.00, "NOTION LABS  $8.00", months: 3)),
            Subscription(name: "Hulu", price: 17.99, billingCycle: .monthly, renewalDate: .now.addingTimeInterval(-day * 30), source: "bank statements", currencyCode: "USD",
                         charges: monthly(17.99, "HULU 877-8244808  $17.99", months: 2),
                         cancelledAt: .now.addingTimeInterval(-day * 34)),
        ]
        samples.forEach { context.insert($0) }
    }
    #endif

    /// What went wrong opening the store, told to the user once at launch.
    enum StoreIssue: Equatable {
        /// The store was unreadable: set aside, with a new one in its place.
        case movedAside
        /// Nothing could be opened on disk; this session lives in memory.
        case notSaving

        var title: String {
            switch self {
            case .movedAside: return "Couldn't Open Your List"
            case .notSaving:  return "Changes Won't Be Saved"
            }
        }

        var message: String {
            switch self {
            case .movedAside:
                return "Tabs started a new list and kept the old file on this iPhone. Import your statements again to rebuild it."
            case .notSaving:
                return "Tabs couldn't open its storage. Anything you add now is lost when the app closes. Free up some space, then reopen Tabs."
            }
        }
    }

    /// Opens the on-device store at `url`, or at SwiftData's default location.
    ///
    /// Changes to `Subscription` so far are new optional or defaulted fields,
    /// which SwiftData migrates by itself from any shipped version. There is
    /// deliberately no `SchemaMigrationPlan`: a plan rejects stores that match
    /// none of its versions, so it would have to describe 0.1.0's model too.
    ///
    /// An unreadable store is set aside, never deleted. If a new one can't be
    /// opened either, the problem isn't the file, so it goes back.
    static func openStore(at url: URL? = nil) -> (container: ModelContainer, issue: StoreIssue?) {
        let schema = Schema([Subscription.self])
        // `cloudKitDatabase: .none` keeps data strictly on-device, no iCloud sync.
        let configuration = url.map {
            ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none)
        } ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)

        if let container = try? ModelContainer(for: schema, configurations: [configuration]) {
            return (container, nil)
        }
        if let aside = moveStoreAside(at: configuration.url) {
            if let container = try? ModelContainer(for: schema, configurations: [configuration]) {
                return (container, .movedAside)
            }
            restoreStore(from: aside, to: configuration.url)
        }

        let memoryOnly = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            return (try ModelContainer(for: schema, configurations: [memoryOnly]), .notSaving)
        } catch {
            fatalError("Failed to create even an in-memory ModelContainer: \(error)")
        }
    }

    private static let storeSuffixes = ["", "-wal", "-shm"]

    /// Renames the store and its SQLite sidecars to
    /// `<name>.unreadable-<id>[-wal|-shm]` and returns the new base URL, or
    /// `nil` with everything back in place if any part couldn't move.
    static func moveStoreAside(at url: URL) -> URL? {
        let aside = URL(fileURLWithPath: url.path + ".unreadable-\(UUID().uuidString)")
        let fileManager = FileManager.default
        var moved: [(from: URL, to: URL)] = []
        for suffix in storeSuffixes {
            let source = URL(fileURLWithPath: url.path + suffix)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            let destination = URL(fileURLWithPath: aside.path + suffix)
            do {
                try fileManager.moveItem(at: source, to: destination)
                moved.append((source, destination))
            } catch {
                for step in moved { try? fileManager.moveItem(at: step.to, to: step.from) }
                return nil
            }
        }
        return aside
    }

    /// Undoes `moveStoreAside`, replacing whatever a failed open left behind.
    static func restoreStore(from aside: URL, to url: URL) {
        let fileManager = FileManager.default
        // Nothing was set aside, so there is nothing to put back.
        guard fileManager.fileExists(atPath: aside.path) else { return }
        for suffix in storeSuffixes {
            let original = URL(fileURLWithPath: url.path + suffix)
            let saved = URL(fileURLWithPath: aside.path + suffix)
            try? fileManager.removeItem(at: original)
            if fileManager.fileExists(atPath: saved.path) {
                try? fileManager.moveItem(at: saved, to: original)
            }
        }
    }
}
