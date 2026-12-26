//
//  ModelStoreTests.swift
//  TabsTests
//
//  The on-disk store: a saved list survives reopening through the versioned
//  schema, and a store that can't be opened is moved aside instead of deleted.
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
            let container = TabsApp.makeContainer(at: url)
            container.mainContext.insert(
                Subscription(name: "Netflix", price: 15.49, billingCycle: .monthly, renewalDate: .now)
            )
            try container.mainContext.save()
        }
        let reopened = TabsApp.makeContainer(at: url)
        let names = try reopened.mainContext.fetch(FetchDescriptor<Subscription>()).map(\.name)
        XCTAssertEqual(names, ["Netflix"])
    }

    func testUnreadableStoreIsMovedAsideNotDeleted() throws {
        let url = directory.appending(path: "tabs.store")
        let garbage = Data("not a sqlite database".utf8)
        try garbage.write(to: url)

        let container = TabsApp.makeContainer(at: url)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Subscription>()), 0)

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let aside = try XCTUnwrap(files.first { $0.hasPrefix("tabs.store.unreadable-") && !$0.hasSuffix("-wal") && !$0.hasSuffix("-shm") })
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: aside)), garbage)
    }

    func testMoveAsideCarriesTheSidecars() throws {
        let url = directory.appending(path: "tabs.store")
        for suffix in ["", "-wal", "-shm"] {
            try Data(suffix.utf8).write(to: URL(fileURLWithPath: url.path + suffix))
        }
        TabsApp.moveStoreAside(at: url, now: Date(timeIntervalSince1970: 42))

        let files = Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
        XCTAssertEqual(files, [
            "tabs.store.unreadable-42",
            "tabs.store.unreadable-42-wal",
            "tabs.store.unreadable-42-shm",
        ])
    }
}
