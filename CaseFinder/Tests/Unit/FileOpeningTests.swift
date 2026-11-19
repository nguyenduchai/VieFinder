import Foundation
import Testing
@testable import CaseFinder

@MainActor
struct FileOpeningTests {
    @Test func openerPassesTheExactURLToLaunchServices() throws {
        let url = URL(fileURLWithPath: "/synthetic/sample.txt")
        var received: URL?
        let service = FileOpeningService { received = $0; return true }
        try service.open(url)
        #expect(received == url)
    }

    @Test func launchFailureIsLocalizedAndNonFileURLsAreRejected() throws {
        let service = FileOpeningService { _ in false }
        for url in [URL(fileURLWithPath: "/synthetic/missing.txt"), try #require(URL(string: "https://example.invalid"))] {
            do { try service.open(url); Issue.record("Expected an opening error") }
            catch let error as BrowserFailure { #expect(error.errorDescription != nil) }
        }
    }

    @Test func namesDoNotDefineFileIdentity() {
        let first = FileItem(url: URL(fileURLWithPath: "/a/same.txt"), name: "same.txt", fileExtension: "txt", isDirectory: false, size: nil, creationDate: nil, modificationDate: nil, contentType: nil, isHidden: false, isPackage: false, isSymbolicLink: false, metadataUnavailable: true)
        let second = FileItem(url: URL(fileURLWithPath: "/b/same.txt"), name: "same.txt", fileExtension: "txt", isDirectory: false, size: nil, creationDate: nil, modificationDate: nil, contentType: nil, isHidden: false, isPackage: false, isSymbolicLink: false, metadataUnavailable: true)
        #expect(first.id != second.id)
        #expect(first.formattedSize == "—")
        #expect(first.kind == "Metadata unavailable")
    }

    @Test func favoriteHintsUseTheAccountHomeInsteadOfTheSandboxContainer() throws {
        let home = try #require(FolderAccessService().homeDirectory)
        #expect(home.isFileURL)
        #expect(!home.path.contains("/Library/Containers/"))
    }
}
