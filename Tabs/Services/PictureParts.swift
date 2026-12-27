//
//  PictureParts.swift
//  Tabs
//
//  PRIVACY: Pure on-device geometry. No network, no disk, no logging.
//
//  Vision reads a picture best when it is about as high as wide. In a screenshot
//  it takes some names for upside down, and in a longer picture it finds half of
//  the text or none. So it gets one part at a time. Neighboring parts share half
//  of what they show, so that each line is whole in one of them and most lines
//  are read twice.
//

import CoreGraphics

struct PictureParts {

    /// From 0 to 1 with the origin at the top left, like the texts in them.
    let frames: [CGRect]

    /// - Parameter aspect: The height of the picture as a part of its width.
    init(aspect: CGFloat) {
        let height: CGFloat = 1, overlap: CGFloat = 0.5
        let count = max(1, ((aspect - overlap) / (height - overlap)).rounded(.up))
        let step = count > 1 ? (aspect - height) / (count - 1) : 0
        frames = (0..<Int(count)).map { index in
            CGRect(x: 0, y: CGFloat(index) * step / aspect, width: 1, height: min(height / aspect, 1))
        }
    }

    /// The texts found in each of the parts, where they are in the picture.
    func joined(_ texts: [[PositionedText]]) -> [PositionedText] {
        var found: [(text: PositionedText, part: Int)] = []
        for (part, frame) in frames.enumerated() {
            for var text in texts[part] {
                text.y = frame.minY + text.y * frame.height
                text.height *= frame.height
                text.slope *= frame.height
                // The edge of a part can cut a line in half. The part next to
                // it has all of that line.
                let reach = (text.height + abs(text.slope) * text.width) / 2 + text.height / 4
                let isCut = part > 0 && text.y - reach < frame.minY
                    || part < frames.count - 1 && text.y + reach > frame.maxY
                if !isCut { found.append((text, part)) }
            }
        }
        // The better one of two readings stays.
        var joined: [(text: PositionedText, part: Int)] = []
        for quality in [2, 1, 0] {
            for new in found where new.text.quality == quality {
                if !joined.contains(where: { $0.part != new.part && $0.text.overlaps(new.text) }) { joined.append(new) }
            }
        }
        return joined.map(\.text)
    }
}

private extension PositionedText {

    /// "$11.49" can come out as "511.49" or ":11.4¢" in one of the parts, so an
    /// amount with its symbol is the best reading, and any amount the next best.
    var quality: Int {
        guard RecurringChargeDetector.hasMoney(text) else { return 0 }
        return RecurringChargeDetector.currencyCode(in: text) == nil ? 1 : 2
    }

    func overlaps(_ other: PositionedText) -> Bool {
        let left = max(x - width / 2, other.x - other.width / 2)
        let right = min(x + width / 2, other.x + other.width / 2)
        guard left < right else { return false }
        func y(of text: PositionedText) -> CGFloat { text.y + text.slope * ((left + right) / 2 - text.x) }
        return abs(y(of: self) - y(of: other)) < min(height, other.height) / 2
    }
}
