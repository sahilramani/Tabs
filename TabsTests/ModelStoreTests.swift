//
//  ModelStoreTests.swift
//  TabsTests
//
//  The on-disk store: a saved list survives reopening and upgrading
//  from the first release, and a store that can't be opened is moved aside instead of deleted.
//

import XCTest
import SwiftData
@testable import Tabs

@MainActor
final class ModelStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "ModelStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSavedSubscriptionsSurviveReopening() throws {
        let url = directory.appending(path: "tabs.store")
        do {
            let container = TabsApp.openStore(at: url).container
            container.mainContext.insert(
                Subscription(name: "Netflix", price: 15.49, billingCycle: .monthly, renewalDate: .now)
            )
            try container.mainContext.save()
        }
        let reopened = TabsApp.openStore(at: url).container
        let names = try reopened.mainContext.fetch(FetchDescriptor<Subscription>()).map(\.name)
        XCTAssertEqual(names, ["Netflix"])
    }

    func testUnreadableStoreIsMovedAsideNotDeleted() throws {
        let url = directory.appending(path: "tabs.store")
        let garbage = Data("not a sqlite database".utf8)
        try garbage.write(to: url)

        let (container, issue) = TabsApp.openStore(at: url)
        XCTAssertEqual(issue, .movedAside)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Subscription>()), 0)

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let aside = try XCTUnwrap(files.first { $0.hasPrefix("tabs.store.unreadable-") && !$0.hasSuffix("-wal") && !$0.hasSuffix("-shm") })
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: aside)), garbage)
    }

    func testStoreFromTheFirstReleaseOpensWithItsData() throws {
        let url = directory.appending(path: "tabs.store")
        do {
            let schema = Schema([Release010.Subscription.self])
            let container = try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            ])
            container.mainContext.insert(Release010.Subscription(name: "Netflix", renewalDate: .now))
            try container.mainContext.save()
        }
        let (container, issue) = TabsApp.openStore(at: url)
        XCTAssertNil(issue)
        let saved = try container.mainContext.fetch(FetchDescriptor<Subscription>())
        XCTAssertEqual(saved.map(\.name), ["Netflix"])
        XCTAssertEqual(saved.first?.reminderDaysBefore, 3)
    }

    func testMoveAsideAndRestoreCarryTheSidecars() throws {
        let url = directory.appending(path: "tabs.store")
        for suffix in ["", "-wal", "-shm"] {
            try Data("old\(suffix)".utf8).write(to: URL(fileURLWithPath: url.path + suffix))
        }
        let aside = try XCTUnwrap(TabsApp.moveStoreAside(at: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))

        try Data("half-made".utf8).write(to: url)
        TabsApp.restoreStore(from: aside, to: url)
        for suffix in ["", "-wal", "-shm"] {
            let data = try Data(contentsOf: URL(fileURLWithPath: url.path + suffix))
            XCTAssertEqual(data, Data("old\(suffix)".utf8))
        }
    }
}

/// The model as 0.1.0 shipped it, before `reminderDaysBefore`.
private enum Release010 {
    @Model
    final class Subscription {
        @Attribute(.unique) var id: UUID
        var name: String
        var price: Decimal
        var billingCycleRaw: String
        var renewalDate: Date
        var createdAt: Date
        var notificationIdentifier: String?
        var source: String?
        var currencyCode: String?
        var charges: [ChargeRecord] = []
        var cancelledAt: Date?
        var deletedAt: Date?

        init(name: String, renewalDate: Date) {
            self.id = UUID()
            self.name = name
            self.price = 15.49
            self.billingCycleRaw = "monthly"
            self.renewalDate = renewalDate
            self.createdAt = renewalDate
        }
    }
}
