import CoreText
import CoreGraphics
import Foundation
import Vision

// Reads made-up lists of charges with Vision, as a whole and in overlapping parts, and counts what comes back right.
struct Found { var text: String; var box: CGRect; var isUpsideDown: Bool; var confidence: Float }   // origin at the top left, in points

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
            guard let best = found.topCandidates(1).first else { return nil }
            let box = found.boundingBox
            return Found(text: best.string, box: CGRect(x: box.minX * width, y: (part.minY + (1 - box.maxY) * part.height) * height,
                                                 width: box.width * width, height: box.height * part.height * height),
                         isUpsideDown: found.topRight.x < found.topLeft.x, confidence: best.confidence)
        }
    }
}

/// Without what the edge of a part cut.
func whole(_ texts: [Found], in part: CGRect, height: CGFloat) -> [Found] {
    texts.filter { text in
        let margin = text.box.height / 4
        return (part.minY <= 0 || text.box.minY > part.minY * height + margin) && (part.maxY >= 0.999 || text.box.maxY < part.maxY * height - margin)
    }
}

func areSame(_ a: Found, _ b: Found) -> Bool {
    a.box.minX < b.box.maxX && b.box.minX < a.box.maxX && abs(a.box.midY - b.box.midY) < min(a.box.height, b.box.height) / 2
}

/// The texts of all parts, each once: the first one, or the one Vision is most sure of.
func merged(_ all: [[Found]], byConfidence: Bool) -> [Found] {
    var result: [Found] = []
    for texts in all {
        let known = result
        for text in texts where !text.isUpsideDown {
            if let twin = known.firstIndex(where: { areSame($0, text) }) {
                if byConfidence, text.confidence > result[twin].confidence, result.indices.contains(twin) { result[twin] = text }
            } else {
                result.append(text)
            }
        }
    }
    return result
}

func plain(_ text: String) -> String { text.filter { $0 != " " }.replacingOccurrences(of: "i¡", with: "i").replacingOccurrences(of: "¡", with: "i").lowercased() }

struct Tally { var pictures = 0, rows = 0, first = 0, sure = 0, upsideDown = 0, seconds = 0.0 }
var tallies: [String: Tally] = [:]
var misses: [String] = []

func isRead(_ row: Row, in found: [Found]) -> Bool {
    let here = found.filter { abs($0.box.midY - (row.y + 9)) < 11 }.sorted { $0.box.minX < $1.box.minX }
    return plain(here.map(\.text).joined()) == plain(row.name + row.amount)
}

setvbuf(stdout, nil, _IOLBF, 0)
let variants: [(String, CGFloat, CGFloat)] = [("whole", 1000, 0.25), ("1.00 high, 0.25 shared", 1.0, 0.25), ("1.00 high, 0.50 shared", 1.0, 0.5)]
let length = 40
let height = 60 * CGFloat(length) + 200
for (kind, details) in [("same name", false), ("list", true)] {
    for face in ["system", "HelveticaNeue-Medium", "ArialMT"] {
        for size in [15, 16, 17] as [CGFloat] {
            for dark in [true, false] {
                let rows = (0..<length).map { n in
                    Row(name: details ? names[(n + Int(size)) % names.count] : ["Spotify", "Netflix", "Hulu"][Int(size) - 15],
                        amount: details ? amounts[(n * 7 + Int(size)) % amounts.count] : "$\(n + 1).49", y: 140 + 60 * CGFloat(n))
                }
                let image = picture(rows, height: height, face: face, size: size, dark: dark, details: details)
                for (label, high, overlap) in variants {
                    let pieces = parts(height / width, high: high, overlap: overlap)
                    let began = Date()
                    let all = zip(look(image, pieces, height: height), pieces).map { whole($0, in: $1, height: height) }
                    let name = "\(kind), \(dark ? "dark" : "light"), \(label)"
                    var t = tallies[name] ?? Tally()
                    t.pictures += 1; t.seconds += Date().timeIntervalSince(began); t.rows += rows.count
                    t.upsideDown += all.joined().filter(\.isUpsideDown).count
                    let first = merged(all, byConfidence: false), sure = merged(all, byConfidence: true)
                    for row in rows {
                        let a = isRead(row, in: first), b = isRead(row, in: sure)
                        t.first += a ? 1 : 0; t.sure += b ? 1 : 0
                        if label != "whole", !a || !b {
                            // What each part that has the row made of it.
                            let views = zip(all, pieces).enumerated().compactMap { index, part -> String? in
                                guard part.1.minY * height < row.y - 4, part.1.maxY * height > row.y + 24 else { return nil }
                                let here = part.0.filter { abs($0.box.midY - (row.y + 9)) < 11 }.sorted { $0.box.minX < $1.box.minX }
                                return "part \(index) of \(pieces.count): " + here.map { "\($0.text)\($0.isUpsideDown ? "(down)" : "")@\(String(format: "%.1f", $0.confidence))" }.joined(separator: " ")
                            }
                            print("  \(name), \(face) \(Int(size)): \(row.name) \(row.amount) first \(a) sure \(b) | \(views.joined(separator: " | "))")
                        }
                    }
                    tallies[name] = t
                }
            }
        }
    }
    for (name, t) in tallies.sorted(by: { $0.key < $1.key }) {
        print("RESULT \(name): rows right \(t.first) (first), \(t.sure) (most sure) of \(t.rows), upside down \(t.upsideDown), \(String(format: "%.2f", t.seconds / Double(t.pictures))) s a picture")
    }
    tallies = [:]
}
