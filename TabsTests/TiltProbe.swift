//
//  Temporary: how many charges are read from photos of statements, taken at
//  several angles. Not to be merged.
//

import UIKit
import Vision
import XCTest
@testable import Tabs

@MainActor
final class TiltProbe: XCTestCase {

    private let scanner = LocalStatementScannerService()

    private let rows: [(day: String, name: String, amount: String)] = [
        ("12/02", "YOUTUBEPREMIUM G.CO/HELPPAY#", "13.99"), ("12/03", "WALGREENS #3412 OAKLAND CA", "14.22"),
        ("12/05", "ADOBE *CREATIVE CLOUD 408-536-6000", "59.99"), ("12/08", "APPLE.COM/BILL 866-712-7753 CA", "2.99"),
        ("12/11", "UBER *TRIP HELP.UBER.COM", "23.40"), ("12/13", "HULU 877-8244858 CA", "18.99"),
        ("12/14", "SPOTIFY USA 877-7781161 NY", "11.99"), ("12/17", "TRADER JOE S #203 OAKLAND CA", "52.08"),
        ("12/18", "NETFLIX.COM 866-579-7172 CA", "15.49"), ("12/19", "NYTIMES*NYTIMES 800-698-4637", "4.25"),
        ("12/20", "DISNEYPLUS 888-9057888 CA", "13.98"), ("12/21", "SHELL OIL 57444 OAKLAND", "41.90"),
        ("12/22", "NOTION LABS SAN FRANCISCO", "8.00"), ("12/23", "DROPBOX*7GK2 141-5857693", "11.98"),
        ("12/24", "PLANET FIT CLUB FEES 510", "24.99"), ("12/25", "PARAMOUNT+ 888-274-5343", "7.99"),
        ("12/26", "AUDIBLE*2K4RT AMZN.COM/BILL", "14.95"), ("12/27", "PATREON* MEMBER 833-972-87", "5.50"),
        ("12/28", "HEADSPACE 855-432-3862", "12.99"), ("12/29", "MAX.COM 855-442-6629 NY", "16.99"),
    ]

    /// A page on a desk, turned by `degrees`.
    private func photo(_ size: CGSize, _ degrees: CGFloat, draw: (CGContext, CGRect) -> Void) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            UIColor(white: 0.36, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            context.cgContext.rotate(by: degrees * .pi / 180)
            let page = CGRect(x: -size.width * 0.45, y: -size.height * 0.41, width: size.width * 0.9, height: size.height * 0.82)
            UIColor.white.setFill()
            context.fill(page)
            draw(context.cgContext, page)
        }
    }

    private func draw(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: UIFont.Weight = .regular, gray: CGFloat = 0, right: Bool = false) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: UIColor(white: gray, alpha: 1),
        ]
        let width = (text as NSString).size(withAttributes: attributes).width
        (text as NSString).draw(at: CGPoint(x: right ? x - width : x, y: y), withAttributes: attributes)
    }

    /// Date, description, amount and balance on one line, `count` lines.
    private func table(_ count: Int, _ size: CGSize, _ degrees: CGFloat, font: CGFloat) -> Data {
        photo(size, degrees) { _, page in
            let step = page.height * 0.8 / CGFloat(count)
            draw("Transaction detail", x: page.minX + 40, y: page.minY + 20, size: font * 1.4, weight: .bold)
            for (index, row) in rows.prefix(count).enumerated() {
                let y = page.minY + page.height * 0.15 + step * CGFloat(index)
                draw(row.day, x: page.minX + 40, y: y, size: font)
                draw(row.name, x: page.minX + page.width * 0.14, y: y, size: font)
                draw(row.amount, x: page.maxX - page.width * 0.17, y: y, size: font, right: true)
                draw(String(format: "%d,%03d.%02d", 3 + index % 2, 990 - 37 * index, (index * 17) % 100), x: page.maxX - 40, y: y, size: font, right: true)
                UIColor(white: 0.8, alpha: 1).setFill()
                UIRectFill(CGRect(x: page.minX + 36, y: y - (step - font * 1.2) / 2, width: page.width - 72, height: 1))
            }
        }
    }

    /// A bank app on a screen: the merchant with its date below, the amount at the right.
    private func list(_ count: Int, _ size: CGSize, _ degrees: CGFloat, font: CGFloat) -> Data {
        photo(size, degrees) { _, page in
            let step = page.height * 0.94 / CGFloat(count)
            for (index, row) in rows.prefix(count).enumerated() {
                let y = page.minY + page.height * 0.04 + step * CGFloat(index)
                draw(row.name.prefix(22).trimmingCharacters(in: .whitespaces), x: page.minX + 40, y: y, size: font, weight: .medium)
                draw("Dec \(row.day.suffix(2)), 2026", x: page.minX + 40, y: y + font * 1.3, size: font * 0.8, gray: 0.45)
                draw("$" + row.amount, x: page.maxX - 40, y: y, size: font, weight: .medium, right: true)
            }
        }
    }

    private var kinds: [(String, Int, (CGFloat) -> Data)] {
        [
            ("table wide 9", 9, { self.table(9, CGSize(width: 1680, height: 960), $0, font: 26) }),
            ("table page 20", 20, { self.table(20, CGSize(width: 1500, height: 2000), $0, font: 24) }),
            ("table dense 20", 20, { self.table(20, CGSize(width: 2000, height: 1000), $0, font: 24) }),
            ("list 8", 8, { self.list(8, CGSize(width: 1200, height: 1600), $0, font: 44) }),
        ]
    }

    /// The texts in a picture, the way LocalStatementScannerService reads them.
    private func texts(in image: Data) throws -> [PositionedText] {
        let size = try XCTUnwrap(UIImage(data: image)?.size)
        let parts = PictureParts(aspect: size.height / size.width)
        let requests = parts.frames.map { frame -> VNRecognizeTextRequest in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.regionOfInterest = CGRect(x: frame.minX, y: 1 - frame.maxY, width: frame.width, height: frame.height)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            return request
        }
        try VNImageRequestHandler(data: image).perform(requests)
        let found = requests.map { request in
            (request.results ?? []).compactMap { found -> PositionedText? in
                let width = found.topRight.x - found.topLeft.x
                guard width > 0, let text = found.topCandidates(1).first?.string else { return nil }
                let start = 1 - (found.topLeft.y + found.bottomLeft.y) / 2
                let end = 1 - (found.topRight.y + found.bottomRight.y) / 2
                return PositionedText(
                    text: text, x: found.boundingBox.midX, y: (start + end) / 2, width: width,
                    height: abs(found.topLeft.y - found.bottomLeft.y), slope: (end - start) / width
                )
            }
        }
        return parts.joined(found, by: RecurringChargeDetector().clarity)
    }

    /// Where each text is: x, y, width, height and slope, in 1/10000, and how it starts.
    func testRaw() throws {
        for (kind, _, picture) in kinds {
            for degrees in [-5, -4, -3, -2, -1.5, -1, -0.5, 0, 0.5, 1, 1.5, 2, 3, 4, 5] as [CGFloat] {
                let lines = try texts(in: picture(degrees)).map { text in
                    [text.x, text.y, text.width, text.height, text.slope].map { String(Int(($0 * 10_000).rounded())) }
                        .joined(separator: " ") + " " + text.text.prefix(6).replacingOccurrences(of: " ", with: "_")
                }
                print("RAW \(UIDevice.current.systemVersion) \(kind) at \(degrees)\n" + lines.joined(separator: "\n") + "\nEND")
            }
        }
    }

    func testAngles() async throws {
        for (kind, count, picture) in kinds {
            var total = 0, line = ""
            for degrees in [-5, -4, -3, -2, -1.5, -1, -0.5, 0, 0.5, 1, 1.5, 2, 3, 4, 5] as [CGFloat] {
                let found = try await scanner.charges(in: picture(degrees))
                let right = rows.prefix(count).filter { row in
                    found.contains { charge in
                        let day = charge.date.map { Calendar.current.dateComponents([.month, .day], from: $0) }
                        let amount = RecurringChargeDetector.chargeAmount(in: charge.text, min: 0, max: 10_000)
                        return amount == Decimal(string: row.amount) && charge.text.contains(row.name.prefix(4))
                            && day?.day == Int(row.day.suffix(2))
                    }
                }.count
                total += right
                line += " \(degrees):\(right)" + (found.count > right ? "(+\(found.count - right))" : "")
            }
            print("TILT \(UIDevice.current.systemVersion) \(kind): \(total) of \(count * 15) |\(line)")
        }
    }
}
