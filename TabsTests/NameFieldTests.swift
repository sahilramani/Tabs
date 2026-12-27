//
//  NameFieldTests.swift
//  TabsTests
//
//  The rule that keeps a wrapping name field to one line of text.
//

import XCTest
@testable import Tabs

final class NameFieldTests: XCTestCase {

    private func edit(_ old: String, to new: String) -> (name: String, isDone: Bool)? {
        NameField.withoutLineBreaks(new, replacing: old)
    }

    func testOrdinaryTypingIsLeftAlone() {
        XCTAssertNil(edit("Netfli", to: "Netflix"))
        XCTAssertNil(edit("Netflix", to: ""))
    }

    func testReturnEndsEditingAndKeepsTheName() throws {
        for new in ["Netflix\n", "Netflix\r\n", "Net\nflix", "\nNetflix", "Net\n"] {
            let result = try XCTUnwrap(edit("Netflix", to: new))
            XCTAssertEqual(result.name, "Netflix")
            XCTAssertTrue(result.isDone)
        }
    }

    func testReturnInAnEmptyFieldEndsEditing() throws {
        let result = try XCTUnwrap(edit("", to: "\n"))
        XCTAssertEqual(result.name, "")
        XCTAssertTrue(result.isDone)
    }

    func testReturnBetweenRepeatedLetters() throws {
        let result = try XCTUnwrap(edit("Hulluu", to: "Hul\nluu"))
        XCTAssertEqual(result.name, "Hulluu")
        XCTAssertTrue(result.isDone)
    }

    func testPastedLineBreaksBecomeSpaces() throws {
        let result = try XCTUnwrap(edit("", to: "Adobe\r\nCreative\n\u{2028}Cloud"))
        XCTAssertEqual(result.name, "Adobe Creative Cloud")
        XCTAssertFalse(result.isDone)
    }

    func testPastedLineWithItsBreakEndsEditing() throws {
        let result = try XCTUnwrap(edit("My ", to: "My Adobe\nCloud\n"))
        XCTAssertEqual(result.name, "My Adobe Cloud")
        XCTAssertTrue(result.isDone)
    }

    /// The keyboard may correct the last word in the same edit as Return.
    func testReturnThatAlsoCorrectsAWord() throws {
        let result = try XCTUnwrap(edit("Spotfy", to: "Spotify\n"))
        XCTAssertEqual(result.name, "Spotify")
        XCTAssertTrue(result.isDone)
    }
}
