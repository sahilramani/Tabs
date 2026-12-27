//
//  StatementRows.swift
//  Tabs
//
//  PRIVACY: Pure on-device geometry. No network, no disk, no logging.
//
//  Vision reads a picture one column at a time: every merchant first, then
//  every amount. The detector needs a charge on one line, the way a PDF has it.
//  This puts those lines back together from where each text stands.
//

import CoreGraphics
import Foundation

/// A text recognized in a picture and where its middle is, from 0 to 1 with
/// the origin at the top left.
struct PositionedText: Equatable {
    var text: String
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    /// How far it drops from left to right in a photo taken at an angle,
    /// as a part of its width.
    var slope: CGFloat = 0
}

struct StatementRows {

    let detector: RecurringChargeDetector

    /// The charges in a picture of a transaction list, from top to bottom.
    func charges(in texts: [PositionedText]) -> [StatementLine] {
        let texts = Self.leveled(texts)
        var rows = rows(of: texts.filter { !detector.isAmount($0.text) })
        assign(Self.lines(of: texts.filter { detector.isAmount($0.text) }), to: &rows)

        // The date is on the same line, below the merchant, or in a heading
        // above all charges of that day.
        var charges: [StatementLine] = []
        var heading: Date?
        var blockOfLastCharge: Int?
        for (index, row) in rows.enumerated() {
            if row.isCharge {
                let below = rows[(index + 1)...].prefix { $0.block == row.block && !$0.isCharge }
                let date = row.date ?? below.lazy.compactMap(\.date).first ?? heading
                charges.append(StatementLine(text: row.text, date: date))
                blockOfLastCharge = row.block
            } else if let date = row.date, !row.namesMerchant, row.block != blockOfLastCharge {
                heading = date
            }
        }
        return charges
    }

    /// Finds the merchant that each amount belongs to.
    private func assign(_ amounts: [Line], to rows: inout [Row]) {
        let blocks = amounts.map { amount in
            rows.min { abs($0.line.y - amount.y) < abs($1.line.y - amount.y) }
                .flatMap { abs($0.line.y - amount.y) < 1.5 * max($0.line.height, amount.height) ? $0.block : nil }
        }
        for (amount, block) in zip(amounts, blocks) {
            guard let block else { continue }
            // An amount is beside its merchant, or further down because it is
            // centered on the lines that stand together.
            let merchants = rows.indices.filter {
                let distance = (amount.y - rows[$0].line.y) / max(amount.height, rows[$0].line.height)
                return rows[$0].block == block && rows[$0].namesMerchant && distance > -0.5 && distance < 2
            }
            // Those lines are a charge and its details, unless they have more
            // dates or amounts than that takes: then each one is a charge.
            let isTable = rows.filter { $0.block == block && $0.namesMerchant && $0.date != nil }.count > 1
                || blocks.filter { $0 == block }.count > 2
            let nearest = merchants.min { abs(rows[$0].line.y - amount.y) < abs(rows[$1].line.y - amount.y) }
            // A second amount for a charge is the balance after it.
            guard let row = isTable ? nearest : merchants.first, !rows[row].isCharge else { continue }
            rows[row].amount = amount
        }
    }

    // MARK: - Lines and blocks

    /// Texts side by side.
    private struct Line {
        var texts: [PositionedText]

        var y: CGFloat { texts.map(\.y).reduce(0, +) / CGFloat(texts.count) }
        var height: CGFloat { texts.map(\.height).max() ?? 0 }
        var text: String { texts.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }
    }

    /// A line other than an amount, and what it says.
    private struct Row {
        let line: Line
        /// Lines that stand close together share a block: a merchant, and its
        /// category or date below.
        let block: Int
        let date: Date?
        let namesMerchant: Bool
        /// Whether Vision read the merchant and the amount as one text.
        let hasMoney: Bool
        var amount: Line?

        var isCharge: Bool { namesMerchant && (hasMoney || amount != nil) }
        var text: String { [line.text, amount?.text].compactMap { $0 }.joined(separator: " ") }
    }

    private func rows(of texts: [PositionedText]) -> [Row] {
        let lines = Self.lines(of: texts)
        // Of a typical line, because the letters of a word decide how high the
        // box around it is.
        let height = Self.median(lines.map(\.height)) ?? 0
        var rows: [Row] = []
        for line in lines {
            var block = 0
            if let above = rows.last {
                let gap = (line.y - line.height / 2) - (above.line.y + above.line.height / 2)
                block = gap < 0.6 * height ? above.block : above.block + 1
            }
            var words = RecurringChargeDetector.withoutMoney(line.text)
            let match = RecurringChargeDetector.dateMatch(in: words)
            if let match { words.removeSubrange(match.range) }
            rows.append(Row(
                line: line,
                block: block,
                date: match?.date,
                namesMerchant: detector.merchantName(in: words) != nil,
                hasMoney: RecurringChargeDetector.hasMoney(line.text)
            ))
        }
        return rows
    }

    private static func lines(of texts: [PositionedText]) -> [Line] {
        texts.sorted { $0.y < $1.y }.reduce(into: []) { lines, text in
            if let last = lines.last, text.y - last.y < min(text.height, last.height) / 2 {
                lines[lines.count - 1].texts.append(text)
            } else {
                lines.append(Line(texts: [text]))
            }
        }
    }

    /// Turns a photo that was taken at an angle, so that the ends of a line are
    /// level again. Vision says how far each text leans, but only roughly, and up
    /// to iOS 18 it calls many of them level in any photo. Where they are is
    /// exact, though. So this goes from level to twice what the longer texts say,
    /// and takes the angle at which the least is off.
    private static func leveled(_ texts: [PositionedText]) -> [PositionedText] {
        let long = texts.filter { $0.width > 0.1 && $0.slope != 0 }
        guard let lean = median(long.map(\.slope)), let height = median(texts.map(\.height)), height > 0
        else { return texts }
        // Each step moves the ends of a line by a tenth of its height.
        let steps = (2 * abs(lean) / (height / 10)).rounded(.up)
        var leveled = texts, least = CGFloat.infinity
        for step in stride(from: 0, through: steps, by: 1) {
            let slope = 2 * lean * step / steps
            let turned = texts.map { text in
                var text = text
                text.y -= slope * text.x
                return text
            }
            // Least squares: how far the texts are from the middle of their line,
            // and the ends of the longer ones from level. A line of its own costs
            // something too, or it would be best if no text shared one.
            var off: CGFloat = 0
            for line in lines(of: turned) {
                let middle = line.y
                off += 0.1
                for text in line.texts { off += pow((text.y - middle) / height, 2) }
            }
            for text in long { off += pow((text.slope - slope) * text.width / height, 2) / 2 }
            if off < least { (leveled, least) = (turned, off) }
        }
        return leveled
    }

    private static func median(_ values: [CGFloat]) -> CGFloat? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }
}
