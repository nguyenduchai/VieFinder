import AVFoundation
import ImageIO
import Testing
@testable import CaseFinder

struct MetadataTests {
    @Test func imagePropertiesExifGpsAndFilesystemAreReadWithoutChangingOriginal() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Synthetic.jpg")
        let context = try #require(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        let output = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        let props: [CFString: Any] = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Synthetic Camera"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:01:02 03:04:05", kCGImagePropertyExifFNumber: 2.8],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 10.5, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 108.0, kCGImagePropertyGPSLongitudeRef: "E"]]
        CGImageDestinationAddImage(output, image, props as CFDictionary)
        #expect(CGImageDestinationFinalize(output))
        let before = try Data(contentsOf: url), date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let result = try await read(url, in: disk.root)
        #expect(value("Width (pixels)", result) == "32")
        #expect(value("Height (pixels)", result) == "16")
        #expect(value("Camera model", result) == "Synthetic Camera")
        #expect(value("EXIF captured", result) == "2026:01:02 03:04:05")
        #expect(value("GPS latitude", result)?.contains("10.5") == true)
        #expect(value("Permissions (POSIX)", result) != "Unavailable")
        #expect(value("Owner", result) != "Unavailable")
        #expect(value("Filesystem", result) != "Unavailable")
        #expect(try Data(contentsOf: url) == before)
        #expect(try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == date)
    }

    @Test func pdfPageCountAndVersionUseDocumentMetadataOnly() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("TwoPages.pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 300)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<2 { context.beginPDFPage(nil); context.endPDFPage() }
        context.closePDF()
        let result = try await read(url, in: disk.root)
        #expect(value("Page count", result) == "2")
        #expect(value("PDF version", result)?.hasPrefix("1.") == true)
        #expect(result.notice == nil)
    }

    @Test func lockedPdfNeverClaimsZeroPages() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Locked.pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 300)
        let options = [kCGPDFContextUserPassword: "synthetic-password", kCGPDFContextOwnerPassword: "synthetic-owner"] as CFDictionary
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, options))
        context.beginPDFPage(nil); context.endPDFPage(); context.closePDF()
        let result = try await read(url, in: disk.root)
        #expect(value("Page count", result) == nil)
        #expect(value("Status", result)?.contains("Password protected") == true)
    }

    @Test func videoAndAudioUseAsynchronousTrackProperties() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Clip.mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 32])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 32])
        writer.add(input); #expect(writer.startWriting()); writer.startSession(atSourceTime: .zero)
        var pixel: CVPixelBuffer?
        #expect(CVPixelBufferCreate(kCFAllocatorDefault, 64, 32, kCVPixelFormatType_32ARGB, nil, &pixel) == kCVReturnSuccess)
        let buffer = try #require(pixel)
        CVPixelBufferLockBaseAddress(buffer, [])
        if let bytes = CVPixelBufferGetBaseAddress(buffer) { memset(bytes, 0, CVPixelBufferGetDataSize(buffer)) }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        for index in 0..<3 {
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, ContinuousClock.now < deadline else { throw CocoaError(.fileWriteUnknown) }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 2)))
        }
        input.markAsFinished(); await writer.finishWriting()
        #expect(writer.status == .completed)
        let result = try await read(url, in: disk.root)
        #expect(value("Resolution", result) == "64 × 32")
        #expect(value("Codec", result) == "avc1")
        #expect(value("Duration (s)", result) != nil)
        #expect(value("FPS (nominal)", result) != nil)
        // A tiny uncompressed WAV exercises the separate audio track path.
        let audio = disk.root.appendingPathComponent("Tone.wav")
        var bytes = Data("RIFF".utf8)
        func number<T: FixedWidthInteger>(_ value: T) { var little = value.littleEndian; withUnsafeBytes(of: &little) { bytes.append(contentsOf: $0) } }
        number(UInt32(36 + 16000)); bytes.append(Data("WAVEfmt ".utf8)); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(UInt32(8000)); number(UInt32(16000)); number(UInt16(2)); number(UInt16(16)); bytes.append(Data("data".utf8)); number(UInt32(16000)); bytes.append(Data(count: 16000))
        try bytes.write(to: audio)
        let sound = try await read(audio, in: disk.root)
        #expect(sound.sections.contains { $0.title == "Audio" })
        #expect(value("Sample rate (Hz)", sound) == "8000")
        #expect(value("Duration (s)", sound) == "1.000")
    }

    @Test func corruptContentKeepsFilesystemDataAndMissingEntryThrows() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        for name in ["Broken.jpg", "Broken.pdf", "Broken.mov"] {
            let url = disk.root.appendingPathComponent(name)
            try Data("not valid media".utf8).write(to: url)
            let result = try await read(url, in: disk.root)
            #expect(value("Filename", result) == name)
            #expect(result.notice?.contains("unavailable") == true)
        }
        let item = syntheticItem(disk.root.appendingPathComponent("Missing.pdf"))
        await #expect(throws: (any Error).self) { try await MetadataService().metadata(for: item) }
    }

    @Test func directoriesAndSymbolicLinksNeverInspectDescendantContent() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let folder = disk.root.appendingPathComponent("Directory.pdf")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = disk.root.appendingPathComponent("Link.jpg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        for url in [folder, link] {
            let result = try await read(url, in: disk.root)
            #expect(result.sections.map(\.title) == ["General", "File System"])
            #expect(result.notice == nil)
        }
    }

    @Test func sparseLargeFileDoesNotRequireWholeFileReadAndCancellationThrows() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Large.bin")
        #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 21 * 1024 * 1024 * 1024); try handle.close()
        let result = try await read(url, in: disk.root)
        #expect(result.sections.count == 2)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await MetadataService().metadata(for: syntheticItem(url))
        }
        do { _ = try await task.value; Issue.record("Cancelled metadata read succeeded") } catch is CancellationError { }
    }

    @Test func cloudContentAvailabilityNeverInventsLocality() {
        var item = syntheticItem(URL(fileURLWithPath: "/synthetic/Cloud.jpg"))
        for state in [CloudFileState.cloudOnly, .downloading, .uploading, .unknown, .syncIssue("Offline")] { item.cloudState = state; #expect(!item.canReadContent) }
        for state in [CloudFileState.availableLocally, .downloadedNeedsUpdate] { item.cloudState = state; #expect(item.canReadContent) }
        item.cloudState = nil; #expect(item.canReadContent)
    }

    private func read(_ url: URL, in folder: URL) async throws -> FileMetadata {
        let item = try #require(try await FileSystemService().contents(of: folder).first { $0.url.path == url.path })
        return try await MetadataService().metadata(for: item)
    }
    private func value(_ name: String, _ result: FileMetadata) -> String? { result.sections.flatMap(\.fields).first { $0.name == name }?.value }
}

func syntheticItem(_ url: URL) -> FileItem {
    FileItem(url: url, name: url.lastPathComponent, fileExtension: url.pathExtension, isDirectory: false, size: 12,
        creationDate: nil, modificationDate: nil, contentType: nil, isHidden: false, isPackage: false, isSymbolicLink: false, metadataUnavailable: false)
}

@MainActor
struct InspectorTests {
    @Test func supersededProviderCannotOverwriteNewSelectionAndEmptyOrMultipleClearMetadata() async throws {
        let provider = HeldMetadata()
        let model = InspectorViewModel(service: provider)
        let old = Task { await model.inspect([syntheticItem(URL(fileURLWithPath: "/synthetic/Old"))]) }
        for await _ in provider.started.prefix(1) { }
        #expect(model.isLoading)
        #expect(model.metadata?.sections.first?.fields.first?.value == "Old")
        await model.inspect([syntheticItem(URL(fileURLWithPath: "/synthetic/New"))])
        await provider.release(); await old.value
        #expect(model.metadata?.sections.first?.fields.first?.value == "New")
        #expect(!model.isLoading)
        await model.inspect([]); #expect(model.metadata == nil); #expect(model.selectionCount == 0)
        await model.inspect([syntheticItem(URL(fileURLWithPath: "/A")), syntheticItem(URL(fileURLWithPath: "/B"))])
        #expect(model.metadata == nil); #expect(model.selectionCount == 2)
    }
    @Test func quickSelectionCancellationSkipsDeepReadAndErrorsRemainVisible() async throws {
        let provider = CountingMetadata(), model = InspectorViewModel(service: provider)
        let task = Task { await model.inspect([syntheticItem(URL(fileURLWithPath: "/synthetic/Old"))]) }
        await Task.yield(); task.cancel(); await task.value
        #expect(await provider.calls == 0)
        await model.inspect([syntheticItem(URL(fileURLWithPath: "/synthetic/Missing"))])
        #expect(model.metadata?.notice?.contains("Unable to read") == true)
        #expect(!model.isLoading)
    }
    @Test func previewSelectionFollowsOnlyActivePaneAndClearsOnVolumeLoss() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let a = disk.root.appendingPathComponent("A.txt"), b = disk.root.appendingPathComponent("B.txt")
        try Data("A".utf8).write(to: a); try Data("B".utf8).write(to: b)
        let model = WorkspaceViewModel(store: MetadataMemoryStore())
        await model.start()
        let panes = model.panes
        await panes.panes[0].browser.navigate(to: disk.root)
        panes.panes[0].browser.selection = [a]
        #expect(model.previewItems.map(\.url) == [a]); #expect(model.canPreview)
        panes.setLayout(.verticalSplit)
        await panes.panes[1].browser.navigate(to: disk.root)
        panes.panes[1].browser.selection = [b]
        panes.activate(panes.panes[1], focus: true)
        #expect(model.previewItems.map(\.url) == [b])
        panes.activate(panes.panes[0], focus: true)
        #expect(model.previewItems.map(\.url) == [a])
        panes.panes[0].browser.storageDidUnmount(disk.root)
        #expect(model.previewItems.isEmpty); #expect(!model.canPreview)
    }
    @Test func inspectorVisibilityIsBackwardCompatibleAndIndependentPerWorkspace() async throws {
        let a = Workspace(name: "A"), b = Workspace(name: "B")
        let library = WorkspaceLibrary(store: MetadataMemoryStore())
        await library.start()
        let first = library.workspaces[0].id
        let second = library.addWorkspace(name: b.name).id
        library.setInspectorVisible(true, for: first)
        #expect(library.workspaces.first { $0.id == second }?.inspectorVisible == true)
        library.setInspectorVisible(false, for: second)
        #expect(library.workspaces.first { $0.id == first }?.inspectorVisible == true)
        #expect(library.workspaces.first { $0.id == second }?.inspectorVisible == false)
        let encoded = try JSONEncoder().encode(library.workspaces)
        #expect(try JSONDecoder().decode([Workspace].self, from: encoded) == library.workspaces)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any])
        json.removeValue(forKey: "inspectorVisible")
        #expect(try JSONDecoder().decode(Workspace.self, from: JSONSerialization.data(withJSONObject: json)).inspectorVisible == false)
        json["inspectorVisible"] = "invalid"
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Workspace.self, from: JSONSerialization.data(withJSONObject: json)) }
    }
}

private actor HeldMetadata: MetadataProviding {
    nonisolated let started: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation
    private var held: CheckedContinuation<FileMetadata, Never>?
    init() { (started, signal) = AsyncStream.makeStream() }
    func metadata(for item: FileItem) async -> FileMetadata {
        if item.name == "Old" { return await withCheckedContinuation { held = $0; signal.yield(()) } }
        return FileMetadata(sections: [FileMetadata.general(item)])
    }
    func release() { held?.resume(returning: FileMetadata(sections: [MetadataSection(title: "Old", fields: [])])); held = nil }
}
private actor CountingMetadata: MetadataProviding {
    private(set) var calls = 0
    func metadata(for item: FileItem) throws -> FileMetadata { calls += 1; throw CocoaError(.fileReadNoSuchFile) }
}

private actor MetadataMemoryStore: WorkspaceStoring {
    private var archive: WorkspaceArchive?
    func load() -> WorkspaceArchive? { archive }
    func save(_ archive: WorkspaceArchive) { self.archive = archive }
}
