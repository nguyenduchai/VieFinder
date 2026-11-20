import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Apple Vision runs off MainActor, one bounded raster at a time. Sources are
/// pinned read-only; a document is returned only after every page succeeds.
actor OCRService: OCRRecognizing {
    func supportedLanguages() throws -> [String] { try request(language: "").supportedRecognitionLanguages().sorted() }
    func validate(_ source: OCRSource) throws {
        let reader = try OCRSourceReader(source.url, expected: source); try reader.verify()
    }
    func recognize(_ url: URL, workspaceID: UUID, language: String,
                   progress: @escaping @Sendable (OCRProgress) async -> Void) async throws -> OCRDocument {
        try Task.checkCancellation()
        let request = try request(language: language)
        let reader = try OCRSourceReader(url), provider = try reader.provider()
        let kind: OCRDocumentKind
        let count: Int
        let pdf: CGPDFDocument?
        let image: CGImageSource?
        if url.pathExtension.caseInsensitiveCompare("pdf") == .orderedSame {
            guard let document = CGPDFDocument(provider) else { throw OCRFailure(String(localized: "Unable to read this PDF. It may be damaged or changed.")) }
            guard document.isUnlocked else { throw OCRFailure(String(localized: "This PDF is locked. OCR requires an accessible document; no password is requested or stored.")) }
            pdf = document; image = nil; count = document.numberOfPages; kind = .pdf
        } else {
            guard let source = CGImageSourceCreateWithDataProvider(provider, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let identifier = CGImageSourceGetType(source), UTType(identifier as String)?.conforms(to: .image) == true else {
                throw OCRFailure(String(localized: "OCR supports PDF and ImageIO image documents. This document is unsupported or damaged."))
            }
            image = source; pdf = nil; count = CGImageSourceGetCount(source); kind = .image
        }
        guard (1...OCRLimits.pages).contains(count) else { throw OCRFailure(String(localized: "OCR requires 1–2,000 pages or image frames per document.")) }
        var pages: [OCRPage] = [], bytes = 0
        for number in 1...count {
            try Task.checkCancellation(); try reader.verify()
            await progress(OCRProgress(page: number, totalPages: count, completedPages: number - 1))
            try Task.checkCancellation()
            let raster: CGImage
            if let pdf {
                guard let page = pdf.page(at: number) else { throw OCRFailure(String(localized: "A PDF page is unavailable. The document was not indexed.")) }
                raster = try render(page)
            } else if let image {
                let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: OCRLimits.rasterEdge,
                    kCGImageSourceShouldCacheImmediately: true]
                guard let value = CGImageSourceCreateThumbnailAtIndex(image, number - 1, options as CFDictionary) else {
                    throw OCRFailure(String(localized: "An image frame could not be decoded. The document was not indexed."))
                }
                raster = value
            } else { throw OCRFailure(String(localized: "The document has no readable pages.")) }
            let result = try autoreleasepool {
                try VNImageRequestHandler(cgImage: raster, options: [:]).perform([request])
                let observations = (request.results ?? []).sorted {
                    if $0.boundingBox.midY == $1.boundingBox.midY { return $0.boundingBox.minX < $1.boundingBox.minX }
                    return $0.boundingBox.midY > $1.boundingBox.midY
                }
                guard observations.count <= 20_000 else { throw OCRFailure(String(localized: "This page exceeds the supported OCR text density.")) }
                var lines: [String] = [], confidences: [Float] = [], length = 0
                for observation in observations {
                    guard let candidate = observation.topCandidates(1).first else { continue }
                    length += candidate.string.utf8.count + 1
                    guard length <= OCRLimits.pageTextBytes else { throw OCRFailure(String(localized: "This page exceeds the 256 KiB recognized-text limit.")) }
                    lines.append(candidate.string); confidences.append(candidate.confidence)
                }
                return OCRPage(number: number, text: lines.joined(separator: "\n"),
                    meanLineConfidence: confidences.isEmpty ? nil : confidences.reduce(0, +) / Float(confidences.count))
            }
            try Task.checkCancellation(); try reader.verify()
            bytes += result.text.utf8.count
            guard bytes <= OCRLimits.documentTextBytes else { throw OCRFailure(String(localized: "This document exceeds the 4 MiB recognized-text limit. No partial index was saved.")) }
            pages.append(result)
            await progress(OCRProgress(page: number, totalPages: count, completedPages: number))
        }
        try Task.checkCancellation(); try reader.verify()
        let result = OCRDocument(workspaceID: workspaceID, source: reader.source, kind: kind, recognizedAt: Date(),
            visionRevision: request.revision, languages: request.recognitionLanguages, pages: pages)
        try result.validate(for: workspaceID); return result
    }
    private func request(language: String) throws -> VNRecognizeTextRequest {
        let value = VNRecognizeTextRequest()
        value.revision = VNRecognizeTextRequestRevision3
        value.recognitionLevel = .accurate
        value.usesLanguageCorrection = false
        let supported = try value.supportedRecognitionLanguages()
        guard !supported.isEmpty else { throw OCRFailure(String(localized: "Apple Vision reports no available recognition language on this Mac.")) }
        if language.isEmpty {
            value.automaticallyDetectsLanguage = true
            let preferred = supported.filter { $0.hasPrefix("vi-") } + supported.filter { $0 == "en-US" }
            value.recognitionLanguages = preferred.isEmpty ? Array(supported.prefix(1)) : preferred
        } else {
            guard supported.contains(language) else { throw OCRFailure(String(localized: "This language is not supported by Apple Vision on this Mac.")) }
            value.recognitionLanguages = [language]; value.automaticallyDetectsLanguage = false
        }
        return value
    }
    private func render(_ page: CGPDFPage) throws -> CGImage {
        let box = page.getBoxRect(.cropBox)
        guard box.origin.x.isFinite, box.origin.y.isFinite, box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0,
              box.width <= 10_000_000, box.height <= 10_000_000 else { throw OCRFailure(String(localized: "The PDF page has an unsupported page size.")) }
        let rotated = Int(page.rotationAngle) % 180 != 0
        let width = rotated ? box.height : box.width, height = rotated ? box.width : box.height
        let longest = max(width, height)
        let w = min(OCRLimits.rasterEdge, max(1, Int(ceil((width / longest) * CGFloat(OCRLimits.rasterEdge)))))
        let h = min(OCRLimits.rasterEdge, max(1, Int(ceil((height / longest) * CGFloat(OCRLimits.rasterEdge)))))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw OCRFailure(String(localized: "Unable to allocate the bounded PDF page raster."))
        }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        context.setFillColor(gray: 1, alpha: 1); context.fill(rect)
        let transform = page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true)
        guard [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty].allSatisfy(\.isFinite) else {
            throw OCRFailure(String(localized: "The PDF page has an unsupported drawing transform."))
        }
        context.concatenate(transform)
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { throw OCRFailure(String(localized: "Unable to render the PDF page.")) }
        return image
    }
}
