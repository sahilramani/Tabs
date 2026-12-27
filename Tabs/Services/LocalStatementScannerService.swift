//
//  LocalStatementScannerService.swift
//  Tabs
//
//  ─────────────────────────────────────────────────────────────────────────
//  PRIVACY MANIFESTO (read me):
//
//  This service is the heart of Tabs's "100% on-device" promise.
//
//  • Image OCR runs through Apple's Vision framework (`VNRecognizeTextRequest`)
//    locally on the Neural Engine / CPU. No image data leaves the device.
//  • PDF extraction uses PDFKit (`PDFDocument`) which reads bytes already on
//    disk. No upload, no remote parsing.
//  • Detection (`RecurringChargeDetector`) is pure string processing.
//
//  THERE ARE NO NETWORK CALLS ANYWHERE IN THIS FILE — AND THERE MUST NEVER BE.
//  If you ever find yourself importing a networking type here, stop. The whole
//  value proposition of this app is that the user's bank statements never touch
//  a server. Keep it that way.
//  ─────────────────────────────────────────────────────────────────────────
//

import Foundation
// Vision's request/handler types (VNImageRequestHandler, VNRecognizeTextRequest)
// predate Swift Concurrency and aren't marked Sendable, yet we legitimately use
// them across a dispatch boundary. `@preconcurrency` silences the resulting
// Sendable warnings without weakening our own concurrency safety.
@preconcurrency import Vision
import PDFKit

/// Errors surfaced to the UI. Each case maps to a friendly, user-facing message.
enum StatementScanError: LocalizedError, Equatable {
    case invalidImage
    case noTextFound
    case noPDFs
    case couldNotReadPDF
    case emptyDocument

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "That image couldn't be read. Try a clearer screenshot."
        case .noTextFound:
            return "No text was found in the image."
        case .noPDFs:
            return "There are no PDF statements in there."
        case .couldNotReadPDF:
            return "Could not read PDF. The file may be password-protected or corrupted."
        case .emptyDocument:
            return "The PDF didn't contain any readable text. If it's a scanned (image-only) statement, try a screenshot instead."
        }
    }
}

/// What one scan produced: the detected drafts, if any, plus how many source
/// documents (screenshots / PDF statements) actually contributed text — the
/// review screen's caption reports both.
struct ScanBatch {
    let drafts: [ScannedSubscriptionDraft]
    let statementCount: Int
    /// Singular noun for the caption, e.g. "screenshot" or "statement".
    let sourceNoun: String
}

/// Told how many of the picked documents have been read.
typealias ScanProgress = @MainActor @Sendable (_ done: Int, _ total: Int) -> Void

/// Parses on-device statement sources (images, PDFs) into subscription drafts.
///
/// Two layers:
///   1. Extraction — turn a source into lines of text (Vision / PDFKit).
///   2. Detection  — turn those into drafts (`RecurringChargeDetector`).
/// The UI owns approval + persistence.
final class LocalStatementScannerService {

    /// The generic recurring-charge detector that turns statement text into drafts.
    private let detector: RecurringChargeDetector

    init(catalog: SubscriptionKeywordCatalog = SubscriptionKeywordCatalog()) {
        self.detector = RecurringChargeDetector(catalog: catalog)
    }

    // MARK: - 1a. Image extraction (Vision)

    /// Recognizes the text in screenshots entirely on-device and returns drafts.
    /// One that can't be read is skipped, so it doesn't fail the batch.
    ///
    /// - Parameter load: Hands over the bytes of one image. Called for one at a
    ///   time, so that a year of screenshots isn't in memory all at once.
    func scanImages<Source>(
        _ sources: [Source],
        onProgress: ScanProgress? = nil,
        load: (Source) async throws -> Data?
    ) async throws -> ScanBatch {
        var lines: [StatementLine] = []
        var readCount = 0
        var failure = StatementScanError.invalidImage
        for (index, source) in sources.enumerated() {
            // Stop promptly if the user cancelled the scan from the overlay.
            try Task.checkCancellation()
            await onProgress?(index, sources.count)
            do {
                guard let image = try await load(source) else { continue }
                lines += try await charges(in: image)
                readCount += 1
            } catch let error as StatementScanError {
                failure = error
            } catch {}
        }
        try Task.checkCancellation()

        guard readCount > 0 else { throw failure }
        return ScanBatch(drafts: detector.drafts(from: lines), statementCount: readCount, sourceNoun: "screenshot")
    }

    /// The charges in one picture of a transaction list.
    func charges(in image: Data) async throws -> [StatementLine] {
        let texts = try await recognizeText(in: image)
        guard !texts.isEmpty else { throw StatementScanError.noTextFound }
        return StatementRows(detector: detector).charges(in: texts)
    }

    /// Runs `VNRecognizeTextRequest` in the background, and stops it when the
    /// task is cancelled.
    private func recognizeText(in image: Data) async throws -> [PositionedText] {
        let request = Self.textRequest()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        // From the data, which also says which way up a photo is.
                        let handler = VNImageRequestHandler(data: image)
                        try handler.perform([request])
                        return try (request.results ?? []).compactMap { found in
                            try Self.string(of: found, in: handler).map { PositionedText($0, at: found) }
                        }
                    })
                }
            }
        } onCancel: {
            request.cancel()
        }
    }

    private static func textRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        // `.accurate` is slower but far better for the small text on statements.
        request.recognitionLevel = .accurate
        // It corrects towards dictionary words, which merchants aren't:
        // "NETFLIX.COM" became "NETFLIX. COM".
        request.usesLanguageCorrection = false
        return request
    }

    /// Vision takes one amount in a hundred for upside down, and "$18.88" comes
    /// out as "88'8L$". It gets it right when it looks at that part alone.
    private static func string(
        of found: VNRecognizedTextObservation, in handler: VNImageRequestHandler
    ) throws -> String? {
        guard found.isUpsideDown else { return found.topCandidates(1).first?.string }
        let request = textRequest()
        let margin = -found.boundingBox.height / 4
        request.regionOfInterest = found.boundingBox.insetBy(dx: margin, dy: margin)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        try handler.perform([request])
        return request.results?.first?.topCandidates(1).first?.string
    }

    // MARK: - 1b. PDF extraction (PDFKit)

    /// Loads PDFs from the picked URLs — which may be individual PDF files
    /// and/or folders of monthly statements — merges their text, and parses the
    /// combined blob in one pass.
    ///
    /// Merging months is intentional: the detector collapses repeated charges
    /// into a single draft, while extra months raise the chance of catching a
    /// subscription a single statement happened to miss (and confirm recurrence).
    /// A file that can't be opened is skipped so one bad PDF doesn't fail the batch.
    func scanPDFs(at urls: [URL], onProgress: ScanProgress? = nil) async throws -> ScanBatch {
        // Hold security-scoped access to the picked items for the whole time we
        // read them (and, for a folder, all the PDFs inside it). Process-wide
        // access persists across the extraction tasks. Still 100% local.
        let accessed = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { accessed.forEach { $0.stopAccessingSecurityScopedResource() } }

        let pdfURLs = urls.flatMap(Self.expandToPDFs)
        guard !pdfURLs.isEmpty else { throw StatementScanError.noPDFs }
        await onProgress?(0, pdfURLs.count)

        // Extract every PDF concurrently — a folder of monthly statements
        // is the common case and extraction is CPU-bound per file — then
        // stitch results back in the stable name-sorted order so detection
        // (and the drafts it produces) stays deterministic. Each task bails
        // early if cancelled.
        let texts = await withTaskGroup(of: (Int, String?).self) { group in
            for (index, pdfURL) in pdfURLs.enumerated() {
                group.addTask(priority: .userInitiated) {
                    guard !Task.isCancelled else { return (index, nil) }
                    return (index, try? Self.extractText(fromPDFAt: pdfURL))
                }
            }
            var collected = [String?](repeating: nil, count: pdfURLs.count)
            var done = 0
            for await (index, text) in group {
                collected[index] = text
                done += 1
                await onProgress?(done, pdfURLs.count)
            }
            return collected.compactMap { $0 }
        }
        try Task.checkCancellation()

        // Found PDFs but none could be opened/read.
        guard !texts.isEmpty else { throw StatementScanError.couldNotReadPDF }
        let text = texts.joined(separator: "\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StatementScanError.emptyDocument
        }
        return ScanBatch(drafts: detector.drafts(from: text), statementCount: texts.count, sourceNoun: "statement")
    }

    /// Expands a picked URL into the PDF files it represents:
    ///   • a PDF file  → itself
    ///   • a folder    → every `.pdf` inside it (recursively), name-sorted
    ///   • anything else → empty
    private static func expandToPDFs(_ url: URL) -> [URL] {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }

        if isDirectory.boolValue {
            guard let enumerator = fm.enumerator(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { return [] }
            return enumerator
                .compactMap { $0 as? URL }
                .filter { $0.pathExtension.lowercased() == "pdf" }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        } else {
            return url.pathExtension.lowercased() == "pdf" ? [url] : []
        }
    }

    /// Pulls the `.string` value out of every page of a `PDFDocument`.
    private static func extractText(fromPDFAt url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else {
            throw StatementScanError.couldNotReadPDF
        }
        // `document.string` concatenates all pages, but we iterate page-by-page
        // to be resilient to any single page that fails to render text.
        var pageStrings: [String] = []
        for index in 0..<document.pageCount {
            if let page = document.page(at: index), let pageText = page.string {
                pageStrings.append(pageText)
            }
        }
        return pageStrings.joined(separator: "\n")
    }
}

private extension VNRecognizedTextObservation {
    /// Its corners are named the way it reads.
    var isUpsideDown: Bool { topRight.x < topLeft.x }
}

private extension PositionedText {
    /// Vision measures from the bottom left.
    init(_ text: String, at found: VNRecognizedTextObservation) {
        let start = 1 - (found.topLeft.y + found.bottomLeft.y) / 2
        let end = 1 - (found.topRight.y + found.bottomRight.y) / 2
        let length = found.topRight.x - found.topLeft.x
        self.init(
            // How Vision mostly reads the first letter of "iCloud+".
            text: text.replacingOccurrences(of: "i?¡", with: "i", options: .regularExpression),
            x: found.boundingBox.midX,
            y: (start + end) / 2,
            width: abs(length),
            height: abs(found.topLeft.y - found.bottomLeft.y),
            slope: length == 0 ? 0 : (end - start) / length
        )
    }
}
