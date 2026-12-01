import AppKit
import Darwin
import Testing
@testable import VieFinder

struct HashTests {
    @Test func knownEmptyAndAbcVectorsForAllAlgorithms() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Vector.bin")
        let vectors = [
            ["e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e", "d41d8cd98f00b204e9800998ecf8427e"],
            ["ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f", "900150983cd24fb0d6963f7d28e17f72"]]
        for (index, text) in ["", "abc"].enumerated() {
            try Data(text.utf8).write(to: url)
            for (algorithmIndex, algorithm) in HashAlgorithm.allCases.enumerated() {
                let recorder = HashProgressRecorder()
                let result = try await HashService().hash(url, algorithm: algorithm) { await recorder.add($0) }
                #expect(result.hex == vectors[index][algorithmIndex])
                #expect(result.algorithm == algorithm)
                #expect(result.byteCount == Int64(text.utf8.count))
                let updates = await recorder.values
                #expect(updates.first?.completedBytes == 0)
                #expect(updates.last?.completedBytes == result.byteCount)
            }
        }
    }

    @Test func multiChunkVectorsPreserveBytesDatesAndPermissions() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Multi chunk.bin")
        let data = Data(repeating: 97, count: 2_000_003)
        try data.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o440, .modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: url.path)
        let before = try FileManager.default.attributesOfItem(atPath: url.path)
        let expected = ["62b4c77bada2208388e65fc136beafbfa4c77abacb26dbdff5310bbda125829c", "36a0b75b499b346d89b0f85d818d50785cbe4c63192cb2937f200a62f084b84a447d6d1fa2d802c932ced572874607763ba78a7070ab6b3c7accd93edaa87d3e", "5e91f7b12297caddddf56d1ebd842c62"]
        for (index, algorithm) in HashAlgorithm.allCases.enumerated() {
            let result = try await HashService().hash(url, algorithm: algorithm) { _ in }
            #expect(result.hex == expected[index])
            #expect(result.byteCount == 2_000_003)
        }
        let after = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect(try Data(contentsOf: url) == data)
        for key in [FileAttributeKey.creationDate, .modificationDate, .posixPermissions, .size, .systemFileNumber] {
            #expect((before[key] as? NSObject) == (after[key] as? NSObject))
        }
    }

    @Test func rejectsDirectoriesLinksBrokenLinksFifoMissingAndNonFileURLs() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let target = disk.root.appendingPathComponent("Target")
        try Data("abc".utf8).write(to: target)
        let link = disk.root.appendingPathComponent("Link"), broken = disk.root.appendingPathComponent("Broken")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try FileManager.default.createSymbolicLink(at: broken, withDestinationURL: disk.root.appendingPathComponent("Missing"))
        let fifo = disk.root.appendingPathComponent("Pipe")
        #expect(mkfifo(fifo.path, 0o600) == 0)
        let web = try #require(URL(string: "https://example.invalid/Synthetic"))
        for url in [disk.root, link, broken, fifo, disk.root.appendingPathComponent("Missing"), web] {
            await #expect(throws: (any Error).self) { try await HashService().hash(url, algorithm: .sha256) { _ in } }
        }
        #expect(try Data(contentsOf: target) == Data("abc".utf8))
    }

    @Test func rejectsGrowthTruncationInPlaceEditAndAtomicReplacement() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Changing.bin")
        for change in 0..<4 {
            try Data(repeating: 97, count: 2_000_003).write(to: url)
            await #expect(throws: HashFailure.changedDuringRead) {
                try await HashService().hash(url, algorithm: .sha256) { update in
                    guard update.completedBytes == 0 else { return }
                    do {
                        if change == 3 { try Data(repeating: 98, count: 2_000_003).write(to: url, options: .atomic) }
                        else {
                            let handle = try FileHandle(forWritingTo: url); defer { try? handle.close() }
                            if change == 0 { try handle.seekToEnd(); try handle.write(contentsOf: Data([98])) }
                            else if change == 1 { try handle.truncate(atOffset: 12) }
                            else { try handle.write(contentsOf: Data([98])) }
                        }
                    } catch { Issue.record(error) }
                }
            }
        }
    }

    @Test func cancellationStopsAtChunkBoundaryAndAllowsRetry() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Large.bin")
        try Data().write(to: url)
        let writer = try FileHandle(forWritingTo: url)
        try writer.truncate(atOffset: 128 * 1024 * 1024 * 1024); try writer.close()
        let gate = HashStartGate()
        let task = Task { try await HashService().hash(url, algorithm: .sha256) { value in
            if value.completedBytes == 0 { await gate.pause() }
        } }
        while !(await gate.started) { await Task.yield() }
        task.cancel(); await gate.resume()
        do { _ = try await task.value; Issue.record("Cancelled hash returned a digest") }
        catch { #expect(error is CancellationError) }
        // Cancellation must not prevent a subsequent request on the service path.
        try Data("abc".utf8).write(to: url)
        let result = try await HashService().hash(url, algorithm: .sha256) { _ in }
        #expect(result.byteCount == 3)
    }

    @Test func unreadableFileReportsPermissionErrorWithoutChangingMode() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Private.bin")
        try Data("abc".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        await #expect(throws: (any Error).self) { try await HashService().hash(url, algorithm: .sha256) { _ in } }
        #expect((try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue == 0)
    }

    @Test func changeDuringFinalProgressCallbackCannotPublishDigest() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Final.bin")
        try Data("abc".utf8).write(to: url)
        await #expect(throws: HashFailure.changedDuringRead) {
            try await HashService().hash(url, algorithm: .sha256) { update in
                if update.completedBytes == 3 {
                    do { try Data("xyz".utf8).write(to: url, options: .atomic) }
                    catch { Issue.record(error) }
                }
            }
        }
    }

    @Test func sixtyFourMiBStreamingReportsMonotonicRealByteCounts() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Large.bin")
        try Data().write(to: url)
        let writer = try FileHandle(forWritingTo: url)
        let block = Data(repeating: 97, count: 1_048_576)
        for _ in 0..<64 { try writer.write(contentsOf: block) }
        try writer.close()
        let recorder = HashProgressRecorder()
        let result = try await HashService().hash(url, algorithm: .sha256) { await recorder.add($0) }
        #expect(result.byteCount == 67_108_864)
        let values = await recorder.values
        #expect(values.first?.completedBytes == 0 && values.last?.completedBytes == result.byteCount)
        #expect(values.allSatisfy { $0.totalBytes == result.byteCount && $0.completedBytes <= result.byteCount })
        #expect(zip(values, values.dropFirst()).allSatisfy { $0.completedBytes <= $1.completedBytes })
    }
}

@MainActor
struct HashViewModelTests {
    @Test func selectionDoesNotHashUntilRequestedAndCopyUsesExactDigest() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("Vector.bin")
        try Data("abc".utf8).write(to: url)
        let item = try #require(try await FileSystemService().contents(of: disk.root).first)
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        board.setString("Untouched", forType: .string)
        let model = HashViewModel(pasteboard: board)
        #expect(model.algorithm == .sha256 && model.result == nil && !model.isRunning)
        #expect(board.string(forType: .string) == "Untouched")
        model.request()
        await model.calculate(item, request: try #require(model.requestID))
        #expect(model.result?.algorithm == .sha256 && model.result?.hex == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(!model.isRunning)
        model.copyHash()
        #expect(board.string(forType: .string) == model.result?.hex)
        #expect(model.message == "Hash copied.")
        model.cancel(); model.copyHash()
        #expect(model.result == nil)
    }

    @Test func cancelledStaleProviderCannotPublishProgressOrResult() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        try Data("abc".utf8).write(to: disk.root.appendingPathComponent("A"))
        let item = try #require(try await FileSystemService().contents(of: disk.root).first)
        let service = SuspendedHashProvider()
        let model = HashViewModel(service: service)
        model.request(); let id = try #require(model.requestID)
        let task = Task { await model.calculate(item, request: id) }
        while !(await service.pending) { await Task.yield() }
        // MainActor is available while IO waits; a new request supersedes the old.
        model.cancel(); task.cancel(); model.request()
        let replacement = model.requestID
        await service.finish(); await task.value
        #expect(model.requestID == replacement && model.result == nil && model.progress == nil)
        model.cancel()
    }

    @Test func cloudAndNonRegularItemsCannotStartContentRead() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        try Data().write(to: disk.root.appendingPathComponent("A"))
        var item = try #require(try await FileSystemService().contents(of: disk.root).first)
        for state in [CloudFileState.cloudOnly, .downloading, .uploading, .unknown, .syncIssue("Synthetic")] {
            item.cloudState = state
            #expect(!HashViewModel.canHash(item))
            let model = HashViewModel()
            model.request(); await model.calculate(item, request: try #require(model.requestID))
            #expect(model.result == nil && model.message?.contains("local copy") == true)
        }
        item.cloudState = .availableLocally; #expect(HashViewModel.canHash(item))
        item.cloudState = .downloadedNeedsUpdate; #expect(HashViewModel.canHash(item))
    }

    @Test func filesystemErrorsAreVisibleAndRetryRemainsPossible() async throws {
        let disk = try BrowserFixture(); defer { disk.remove() }
        let url = disk.root.appendingPathComponent("A")
        try Data().write(to: url)
        let item = try #require(try await FileSystemService().contents(of: disk.root).first)
        try FileManager.default.removeItem(at: url)
        let model = HashViewModel()
        model.request(); await model.calculate(item, request: try #require(model.requestID))
        #expect(!model.isRunning && model.result == nil && model.message?.contains("Unable to calculate") == true)
        try Data().write(to: url)
        model.request(); await model.calculate(item, request: try #require(model.requestID))
        #expect(model.result?.byteCount == 0 && model.message == nil)
    }
}

private actor HashProgressRecorder {
    var values: [HashProgress] = []
    func add(_ value: HashProgress) { values.append(value) }
}

private actor HashStartGate {
    var started = false
    private var continuation: CheckedContinuation<Void, Never>?
    func pause() async { await withCheckedContinuation { continuation = $0; started = true } }
    func resume() { continuation?.resume(); continuation = nil }
}

private actor SuspendedHashProvider: HashProviding {
    var pending = false
    private var continuation: CheckedContinuation<FileHash, any Error>?
    private var progress: (@Sendable (HashProgress) async -> Void)?
    func hash(_ url: URL, algorithm: HashAlgorithm, progress: @escaping @Sendable (HashProgress) async -> Void) async throws -> FileHash {
        self.progress = progress
        return try await withCheckedThrowingContinuation { continuation = $0; pending = true }
    }
    func finish() async {
        await progress?(HashProgress(completedBytes: 3, totalBytes: 3))
        continuation?.resume(returning: FileHash(algorithm: .sha256, hex: "stale", byteCount: 3, calculatedAt: Date()))
        continuation = nil
    }
}
