//
//  PictureParts.swift
//  Tabs
//
//  PRIVACY: Pure on-device geometry. No network, no disk, no logging.
//
//  Vision reads a picture best when it is about as high as wide. In a screenshot
//  it takes some names for upside down, and in a longer picture it finds half of
//  the text or none. So it gets one part at a time. The parts overlap, so that
//  each line is whole in at least one of them.
//

import CoreGraphics

struct PictureParts {

    /// From 0 to 1 with the origin at the top left, like the texts in them.
    let frames: [CGRect]

    /// - Parameter aspect: The height of the picture as a part of its width.
    init(aspect: CGFloat) {
        // The part that two neighbors share is a line or two on a phone.
        let height: CGFloat = 1, overlap: CGFloat = 0.25
        let count = max(1, ((aspect - overlap) / (height - overlap)).rounded(.up))
        let step = count > 1 ? (aspect - height) / (count - 1) : 0
        frames = (0..<Int(count)).map { index in
            CGRect(x: 0, y: CGFloat(index) * step / aspect, width: 1, height: min(height / aspect, 1))
        }
    }

    /// The texts found in each of the parts, where they are in the picture.
    func joined(_ texts: [[PositionedText]]) -> [PositionedText] {
        var joined: [PositionedText] = []
        for (index, frame) in frames.enumerated() {
            let above = joined
            for var text in texts[index] {
                text.y = frame.minY + text.y * frame.height
                text.height *= frame.height
                text.slope *= frame.height
                // The edge of a part can cut a line in half. The part next to
                // it has all of that line.
                let reach = (text.height + abs(text.slope) * text.width) / 2 + text.height / 4
                let isCut = index > 0 && text.y - reach < frame.minY
                    || index < frames.count - 1 && text.y + reach > frame.maxY
                if !isCut, !above.contains(where: { $0.overlaps(text) }) { joined.append(text) }
            }
        }
        return joined
    }
}

private extension PositionedText {

    func overlaps(_ other: PositionedText) -> Bool {
        let left = max(x - width / 2, other.x - other.width / 2)
        let right = min(x + width / 2, other.x + other.width / 2)
        guard left < right else { return false }
        func y(of text: PositionedText) -> CGFloat { text.y + text.slope * ((left + right) / 2 - text.x) }
        return abs(y(of: self) - y(of: other)) < min(height, other.height) / 2
    }
}
