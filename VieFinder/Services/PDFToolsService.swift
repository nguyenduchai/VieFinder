import AppKit
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

actor PDFToolsService: PDFToolsProviding {
    private let authorize: DocumentWriteAuthorization
    init(authorize: @escaping DocumentWriteAuthorization = { _ in }) { self.authorize = authorize }

    func inspect(_ urls: [URL]) throws -> [DocumentPage] {
        guard (1...100).contains(urls.count), Set(urls).count == urls.count else { throw DocumentToolFailure(String(localized: "Select 1–100 distinct PDF/image documents.")) }
        var pages: [DocumentPage] = [], total: Int64 = 0
        for url in urls {
            try Task.checkCancellation()
            let reader = try DocumentReadFile(url, maximum: DocumentLimits.pdfBytes)
            total += reader.input.stamp.size
            guard total <= DocumentLimits.pdfBytes else { throw DocumentToolFailure(String(localized: "The combined PDF/image inputs exceed 256 MiB. Choose fewer inputs.")) }
            let data = try reader.data()
            if url.pathExtension.lowercased() == "pdf" {
                let doc = try pdf(data)
                for number in 1...doc.pageCount {
                    guard let page = doc.page(at: number - 1) else { throw DocumentToolFailure(String(localized: "A PDF page is unavailable.")) }
                    try bounds(page)
                    pages.append(DocumentPage(input: reader.input, number: number, isImage: false, label: String(localized: "Page \(number) · \(page.bounds(for: .cropBox).width.formatted()) × \(page.bounds(for: .cropBox).height.formatted()) pt")))
                }
            } else {
                let image = try image(data), count = CGImageSourceGetCount(image)
                guard (1...DocumentLimits.pages).contains(count) else { throw DocumentToolFailure(String(localized: "Unsupported image frame count.")) }
                for number in 1...count { pages.append(DocumentPage(input: reader.input, number: number, isImage: true, label: String(localized: "Image frame \(number)"))) }
            }
            guard pages.count <= DocumentLimits.pages else { throw DocumentToolFailure(String(localized: "The page plan exceeds 2,000 pages.")) }
            try reader.verify()
        }
        return pages
    }
    func export(_ pages: [DocumentPage], directory: URL, name: String, split: Bool,
                progress: @escaping @Sendable (String) async -> Void) async throws -> URL {
        guard (1...DocumentLimits.pages).contains(pages.count) else { throw DocumentToolFailure(String(localized: "Keep 1–2,000 pages in the output plan.")) }
        guard split || name.lowercased().hasSuffix(".pdf") else { throw DocumentToolFailure(String(localized: "The output filename must end with .pdf.")) }
        let destination = directory.appendingPathComponent(name)
        try await authorize(destination); try Task.checkCancellation()
        let output = try DocumentOutput(directory: directory, name: name, isDirectory: split)
        var inputs: [URL: DocumentReadFile] = [:], pdfs: [URL: PDFDocument] = [:], images: [URL: CGImageSource] = [:], bytes: Int64 = 0
        for page in pages where inputs[page.input.url] == nil {
            let reader = try DocumentReadFile(page.input.url, maximum: DocumentLimits.pdfBytes, expected: page.input)
            bytes += reader.input.stamp.size
            guard bytes <= DocumentLimits.pdfBytes else { throw DocumentToolFailure(String(localized: "The input plan exceeds 256 MiB.")) }
            let data = try reader.data()
            if page.isImage { images[page.input.url] = try image(data) }
            else { pdfs[page.input.url] = try pdf(data) }
            inputs[page.input.url] = reader
        }
        let combined = PDFDocument()
        var imagePixels = 0
        for (offset, value) in pages.enumerated() {
            try Task.checkCancellation()
            guard [0, 90, 180, 270].contains(value.rotation), value.number > 0 else { throw DocumentToolFailure(String(localized: "The page plan has an invalid page number or rotation.")) }
            await progress(String(localized: "Preparing output page \(offset + 1)/\(pages.count)"))
            let page: PDFPage
            if value.isImage, let source = images[value.input.url] {
                guard value.number <= CGImageSourceGetCount(source), let cg = CGImageSourceCreateThumbnailAtIndex(source, value.number - 1,
                    [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                     kCGImageSourceThumbnailMaxPixelSize: 4_000] as CFDictionary),
                      let p = PDFPage(image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))) else {
                    throw DocumentToolFailure(String(localized: "An image frame could not be rendered."))
                }
                imagePixels += cg.width * cg.height
                guard imagePixels <= 40_000_000 else { throw DocumentToolFailure(String(localized: "Image pages exceed the 40-megapixel combined raster budget. Export fewer image frames at a time.")) }
                page = p
            } else {
                guard let source = pdfs[value.input.url], value.number <= source.pageCount,
                      let p = source.page(at: value.number - 1)?.copy() as? PDFPage else { throw DocumentToolFailure(String(localized: "A source page is unavailable. Load the plan again.")) }
                page = p
            }
            try bounds(page); page.rotation = ((page.rotation + value.rotation) % 360 + 360) % 360
            if split {
                let doc = PDFDocument(); doc.insert(page, at: 0)
                try output.write(try encoded(doc), relative: "output/" + String(format: "Page-%04d.pdf", offset + 1))
            } else { combined.insert(page, at: combined.pageCount) }
        }
        if !split { try output.write(try encoded(combined)) }
        for reader in inputs.values { try reader.verify() }
        try await authorize(output.url)
        for reader in inputs.values { try reader.verify() }
        return try output.commit()
    }
    private func encoded(_ doc: PDFDocument) throws -> Data {
        guard let data = doc.dataRepresentation(), data.count <= 512 * 1_024 * 1_024,
              let reopened = PDFDocument(data: data), reopened.pageCount == doc.pageCount else { throw DocumentToolFailure(String(localized: "The derivative PDF could not be encoded or exceeds 512 MiB.")) }
        return data
    }
    private func pdf(_ data: Data) throws -> PDFDocument {
        guard let doc = PDFDocument(data: data), !doc.isLocked, !doc.isEncrypted, doc.allowsCopying,
              (1...DocumentLimits.pages).contains(doc.pageCount) else {
            throw DocumentToolFailure(String(localized: "The PDF is damaged, encrypted, restricts copying or has an unsupported page count. No password is requested."))
        }
        return doc
    }
    private func image(_ data: Data) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source), UTType(type as String)?.conforms(to: .image) == true else { throw DocumentToolFailure(String(localized: "Choose PDF or ImageIO image inputs.")) }
        return source
    }
    private func bounds(_ page: PDFPage) throws {
        let b = page.bounds(for: .cropBox)
        guard [b.origin.x,b.origin.y,b.width,b.height].allSatisfy(\.isFinite), b.width > 0, b.height > 0,
              b.width <= 10_000_000, b.height <= 10_000_000 else { throw DocumentToolFailure(String(localized: "A page has an unsupported page size.")) }
    }
}
