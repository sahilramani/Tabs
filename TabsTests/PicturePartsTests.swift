//
//  PicturePartsTests.swift
//  TabsTests
//
//  Cuts a picture into parts and puts the texts found in them back together.
//

import XCTest
@testable import Tabs

final class PicturePartsTests: XCTestCase {

    private let detector = RecurringChargeDetector()

    private func text(_ string: String, x: CGFloat = 0.2, y: CGFloat, width: CGFloat = 0.2) -> PositionedText {
        PositionedText(text: string, x: x, y: y, width: width, height: 0.02)
    }

    /// What Vision finds in a part, measured from the top of that part: a line
    /// that the edge cuts comes out as nonsense.
    private func read(_ texts: [PositionedText], in frame: CGRect) -> [PositionedText] {
        texts.compactMap { text in
            let top = max(text.y - text.height / 2, frame.minY), bottom = min(text.y + text.height / 2, frame.maxY)
            guard bottom > top else { return nil }
            var text = text
            if bottom - top < text.height * 0.99 { text.text = "~~" }
            text.y = ((top + bottom) / 2 - frame.minY) / frame.height
            text.height = (bottom - top) / frame.height
            return text
        }
    }

    func testAPictureThatIsNotHighStaysWhole() {
        for aspect in [0.1, 0.5, 1] as [CGFloat] {
            XCTAssertEqual(PictureParts(aspect: aspect).frames, [CGRect(x: 0, y: 0, width: 1, height: 1)])
        }
    }

    func testPartsCoverThePictureAndOverlap() {
        for aspect in [1.01, 1.33, 2.17, 20] as [CGFloat] {
            let frames = PictureParts(aspect: aspect).frames
            XCTAssertEqual(frames.first?.minY, 0)
            XCTAssertEqual(try XCTUnwrap(frames.last).maxY, 1, accuracy: 0.000001)
            for (above, below) in zip(frames, frames.dropFirst()) {
                XCTAssertGreaterThan((above.maxY - below.minY) * aspect, 0.5999, "At \(aspect)")
            }
        }
    }

    /// Wherever the list starts, so that the edges cut different lines.
    func testEachLineIsFoundOnce() {
        let parts = PictureParts(aspect: 2.17)
        for start in stride(from: 0.01, to: 0.06, by: 0.001) as StrideTo<CGFloat> {
            let list = (0..<19).map { text("Line \($0)", y: start + CGFloat($0) * 0.05) }
            let found = parts.joined(parts.frames.map { read(list, in: $0) }, by: detector.clarity)
            XCTAssertEqual(found.map(\.text), list.map(\.text), "Starting at \(start)")
            for (found, line) in zip(found, list) {
                XCTAssertEqual(found.y, line.y, accuracy: 0.000001)
                XCTAssertEqual(found.height, line.height, accuracy: 0.000001)
            }
        }
    }

    /// The line in the middle of a picture with two parts, read once by each.
    private func joined(_ first: [PositionedText], _ second: [PositionedText]) -> [String] {
        let parts = PictureParts(aspect: 1.3)
        XCTAssertEqual(parts.frames.count, 2)
        let texts = zip([first, second], parts.frames).map { read($0, in: $1) }
        return parts.joined(texts, by: detector.clarity).sorted { $0.x < $1.x }.map(\.text)
    }

    /// Vision can read a merchant and an amount as one text in one part and as
    /// two in the other.
    func testALineThatWasReadInTwoWays() {
        let apart = [text("Netflix", y: 0.5), text("$15.49", x: 0.8, y: 0.5)]
        let together = [text("Netflix $15.49", x: 0.5, y: 0.5, width: 0.8)]
        XCTAssertEqual(joined(apart, together), ["Netflix", "$15.49"])
        XCTAssertEqual(joined(together, apart), ["Netflix $15.49"])
    }

    func testTheClearerReadingStays() {
        let good = [text("Netflix", y: 0.5), text("$11.49", x: 0.8, y: 0.5)]
        for misread in ["511.49", ":11.4¢", "14 49"] {
            let bad = [text("vettn", y: 0.5), text(misread, x: 0.8, y: 0.5)]
            XCTAssertEqual(joined(bad, good), ["Netflix", "$11.49"])
            XCTAssertEqual(joined(good, bad), ["Netflix", "$11.49"])
        }
    }

    /// One part misses it, or takes it for upside down.
    func testALineThatOnlyOnePartFound() {
        let line = [text("Netflix", y: 0.5), text("$15.49", x: 0.8, y: 0.5)]
        XCTAssertEqual(joined([], line), ["Netflix", "$15.49"])
        XCTAssertEqual(joined(line, [line[1]]), ["Netflix", "$15.49"])
    }

    /// In a photo taken at an angle, the end of one line is as high as the
    /// start of the next.
    func testLinesAtAnAngleStayApart() {
        let parts = PictureParts(aspect: 1.5)
        let slope: CGFloat = 0.05
        let list = (0..<4).flatMap { index in
            let y = 0.42 + CGFloat(index) * 0.03
            return [text("Name \(index)", x: 0.2, y: y), text("$\(index).99", x: 0.8, y: y + 0.6 * slope)].map { text in
                var text = text
                text.slope = slope
                return text
            }
        }
        let texts = parts.frames.map { frame in
            read(list, in: frame).map { text in
                var text = text
                text.slope /= frame.height
                return text
            }
        }
        let found = parts.joined(texts, by: detector.clarity)
        XCTAssertEqual(found.map(\.text).sorted(), list.map(\.text).sorted())
    }
}
