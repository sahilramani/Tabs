//
//  NameFieldEditTests.swift
//  TabsTests
//
//  The review card's wrapping name field: Return ends editing without
//  changing the name, and pasted line breaks become single spaces.
//

import XCTest
@testable import Tabs

final class NameFieldEditTests: XCTestCase {

    func testPlainEditIsAccepted() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Netflix", new: "Netflix Premium"),
                       .accept("Netflix Premium"))
    }

    func testDeletingEverythingIsAccepted() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Netflix", new: ""), .accept(""))
    }

    func testReturnAtTheEndCommits() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Netflix", new: "Netflix\n"), .commit)
    }

    func testReturnMidWordCommitsAndKeepsTheName() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Netflix", new: "Net\nflix"), .commit)
    }

    func testReturnAtTheStartCommits() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Netflix", new: "\nNetflix"), .commit)
    }

    func testReturnOverASelectionCommits() {
        // "flix" selected, then Return.
        XCTAssertEqual(NameFieldEdit.resolve(old: "Netflix", new: "Net\n"), .commit)
    }

    func testReturnInAnEmptyFieldCommits() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "", new: "\n"), .commit)
    }

    func testCarriageReturnLineFeedCountsAsOneReturn() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Netflix", new: "Netflix\r\n"), .commit)
    }

    func testPastedLineBreakBecomesASpace() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "", new: "Adobe\nCreative Cloud"),
                       .accept("Adobe Creative Cloud"))
    }

    func testPastedRunOfLineBreaksBecomesOneSpace() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Adobe", new: "Adobe\n\n\r\nCreative\u{2028}Cloud"),
                       .accept("Adobe Creative Cloud"))
    }

    func testPasteMidNameKeepsTheRest() {
        XCTAssertEqual(NameFieldEdit.resolve(old: "Apple ", new: "Apple One\nFamily"),
                       .accept("Apple One Family"))
    }

    func testInsertedTextFindsTheChangedSpan() {
        XCTAssertEqual(NameFieldEdit.insertedText(old: "Netflix", new: "Netflix Basic"), " Basic")
        XCTAssertEqual(NameFieldEdit.insertedText(old: "aa", new: "aXa"), "X")
        XCTAssertNil(NameFieldEdit.insertedText(old: "Netflix", new: "Net"))
    }
}
