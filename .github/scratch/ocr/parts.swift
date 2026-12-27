import CoreText
import CoreGraphics
import Foundation
import Vision

// Reads made-up lists of charges with Vision, as a whole and in overlapping parts, and counts what comes back right.
struct Found { var text: String; var box: CGRect; var isUpsideDown: Bool }   // origin at the top left, in points

let width: CGFloat = 402
let names = ["Netflix", "Spotify", "iCloud+", "Hulu", "NETFLIX.COM", "Disney Plus", "Adobe", "Planet Fun", "YouTube Premium", "SQ *BLUE BOTTLE", "Notion Labs", "WWW.HBOMAX.COM"]
let amounts = ["$18.88", "$6.36", "$14.99", "$19.99", "$7.77", "$3.14", "$8.08", "$9.99", "$15.49", "-$11.99", "$1,234.56", "$2.99", "$120.00", "$0.99", "$35.35", "-52.08", "$66.96", "$89.68", "$16.91", "$5.55"]

func font(_ name: String, _ size: CGFloat) -> CTFont {
    name == "system" ? CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)! : CTFontCreateWithName(name as CFString, size, nil)
}

struct Row { var name: String, amount: String, y: CGFloat }

func picture(_ rows: [Row], height: CGFloat, face: String, size: CGFloat, dark: Bool, details: Bool) -> CGImage {
    let scale: CGFloat = 3
    let context = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: scale, y: scale)
    context.setFillColor(gray: dark ? 0 : 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    func draw(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, gray: CGFloat, right: Bool = false) {
        let color = CGColor(gray: gray, alpha: 1)
        let string = CFAttributedStringCreate(nil, text as CFString, [kCTFontAttributeName: font(face, size), kCTForegroundColorAttributeName: color] as CFDictionary)!
        let line = CTLineCreateWithAttributedString(string)
        context.textPosition = CGPoint(x: right ? x - CTLineGetTypographicBounds(line, nil, nil, nil) : x, y: height - y - size)
        CTLineDraw(line, context)
    }
    let ink: CGFloat = dark ? 1 : 0
    for (index, row) in rows.enumerated() {
        draw(row.name, x: 24, y: row.y, size: size, gray: ink)
        draw(row.amount, x: 378, y: row.y, size: size, gray: ink, right: true)
        if details { draw("Dec \(index % 28 + 1), 2026", x: 24, y: row.y + 21, size: 13, gray: 0.55) }
    }
    return context.makeImage()!
}

/// Parts at most `high` times as high as the picture is wide, that overlap by at least `overlap` of its width.
func parts(_ aspect: CGFloat, high: CGFloat, overlap: CGFloat) -> [CGRect] {
    let count = max(1, Int(((aspect - overlap) / (high - overlap) - 0.001).rounded(.up)))
    guard count > 1 else { return [CGRect(x: 0, y: 0, width: 1, height: 1)] }
    let step = (aspect - high) / CGFloat(count - 1)
    return (0..<count).map { CGRect(x: 0, y: CGFloat($0) * step / aspect, width: 1, height: high / aspect) }
}

func look(_ image: CGImage, _ parts: [CGRect], height: CGFloat) -> [[Found]] {
    let requests = parts.map { part in
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.regionOfInterest = CGRect(x: part.minX, y: 1 - part.maxY, width: part.width, height: part.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return request
    }
    do { try VNImageRequestHandler(cgImage: image).perform(requests) } catch { print("ERROR", error) }
    return zip(parts, requests).map { part, request in
        (request.results ?? []).compactMap { found in
            guard let text = found.topCandidates(1).first?.string else { return nil }
            let box = found.boundingBox
            return Found(text: text, box: CGRect(x: box.minX * width, y: (part.minY + (1 - box.maxY) * part.height) * height,
                                                 width: box.width * width, height: box.height * part.height * height),
                         isUpsideDown: found.topRight.x < found.topLeft.x)
        }
    }
}

/// Leaves out what the edge of a part cut, and what the part above had too.
func merged(_ all: [[Found]], _ parts: [CGRect], height: CGFloat) -> [Found] {
    var result: [Found] = []
    for (part, texts) in zip(parts, all) {
        let whole = texts.filter { text in
            let margin = text.box.height / 4
            return (part.minY <= 0 || text.box.minY > part.minY * height + margin) && (part.maxY >= 0.999 || text.box.maxY < part.maxY * height - margin)
        }
        let known = result
        for text in whole {
            let twin = known.firstIndex { other in
                other.box.minX < text.box.maxX && text.box.minX < other.box.maxX
                    && abs(other.box.midY - text.box.midY) < min(other.box.height, text.box.height) / 2
            }
            if let twin { if result[twin].isUpsideDown && !text.isUpsideDown { result[twin] = text } } else { result.append(text) }
        }
    }
    return result
}

func plain(_ text: String) -> String { text.filter { $0 != " " }.replacingOccurrences(of: "i¡", with: "i").replacingOccurrences(of: "¡", with: "i") }

struct Tally { var pictures = 0, names = 0, amounts = 0, rows = 0, upsideDown = 0, twice = 0, wrongAmount = 0, seconds = 0.0 }
var tallies: [String: Tally] = [:]
var notes: [String: [String]] = [:]

func count(_ label: String, _ rows: [Row], _ found: [Found], seconds: Double) {
    var t = tallies[label] ?? Tally()
    t.pictures += 1; t.seconds += seconds; t.rows += rows.count
    t.upsideDown += found.filter(\.isUpsideDown).count
    for row in rows {
        let here = found.filter { abs($0.box.midY - (row.y + 9)) < 11 }.sorted { $0.box.minX < $1.box.minX }
        let left = plain(here.filter { $0.box.midX < 200 }.map(\.text).joined()), right = plain(here.filter { $0.box.midX >= 200 }.map(\.text).joined())
        let all = left + right
        if all.hasPrefix(plain(row.name)) { t.names += 1 } else { notes[label, default: []].append("\(row.name)|\(all)|\(here.contains(where: \.isUpsideDown) ? "down" : "up")") }
        if all.hasSuffix(plain(row.amount)) { t.amounts += 1 } else {
            notes[label, default: []].append("\(row.amount)|\(all)|\(here.contains(where: \.isUpsideDown) ? "down" : "up")")
            if right.range(of: "^-?\\$?[0-9,]+\\.[0-9]{2}$", options: .regularExpression) != nil { t.wrongAmount += 1 }
        }
        if all.count > plain(row.name).count + plain(row.amount).count + 3 { t.twice += 1 }
    }
    tallies[label] = t
}

setvbuf(stdout, nil, _IOLBF, 0)
let quick = CommandLine.arguments.contains("--quick")
let variants: [(String, CGFloat, CGFloat)] = [("whole", 1000, 0.25), ("1.50 high", 1.5, 0.25), ("1.00 high", 1.0, 0.25), ("0.75 high", 0.75, 0.25), ("0.60 high", 0.6, 0.2)]
let kinds: [(String, Int, Bool, Bool)] = [("same name", 8, false, true), ("list", 12, true, false), ("three screens", 40, true, false), ("ten screens", 130, true, false)]
for (kind, length, details, isSame) in kinds {
    for face in ["system", "HelveticaNeue-Medium", "ArialMT"] {
        for size in [15, 16, 17] as [CGFloat] {
            for dark in [false, true] {
                if length > 100 && (size != 16 || face == "ArialMT") { continue }
                for start in 0..<(length > 20 || quick ? 1 : 3) {
                    let rows = (0..<length).map { n in
                        Row(name: isSame ? "Netflix" : names[(n + start * 5 + Int(size)) % names.count],
                            amount: amounts[(n * (isSame ? 1 : 7) + start * 8 + (isSame ? 0 : Int(size))) % amounts.count], y: 140 + 60 * CGFloat(n))
                    }
                    let height = 60 * CGFloat(length) + 200
                    let image = picture(rows, height: height, face: face, size: size, dark: dark, details: details)
                    for (label, high, overlap) in variants {
                        let pieces = parts(height / width, high: high, overlap: overlap)
                        let began = Date()
                        let all = look(image, pieces, height: height)
                        count("\(kind), \(label)", rows, merged(all, pieces, height: height), seconds: Date().timeIntervalSince(began))
                    }
                }
            }
        }
    }
    for (label, t) in tallies.sorted(by: { $0.key < $1.key }) {
        print("RESULT \(label): names \(t.names) and amounts \(t.amounts) of \(t.rows), wrong amount \(t.wrongAmount), upside down \(t.upsideDown), too much \(t.twice), \(String(format: "%.2f", t.seconds / Double(t.pictures))) s a picture")
        var times: [String: Int] = [:]
        for note in notes[label] ?? [] { times[note, default: 0] += 1 }
        print("   ", times.sorted { $0.value > $1.value }.prefix(14).map { "\($0.key) x\($0.value)" }.joined(separator: "; "))
    }
    tallies = [:]; notes = [:]
}
