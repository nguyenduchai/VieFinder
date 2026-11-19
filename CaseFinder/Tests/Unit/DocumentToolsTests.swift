import AppKit
import CaseFinderArchive
import CoreGraphics
import CoreText
import CryptoKit
import Darwin
import ImageIO
import PDFKit
import Testing
@testable import CaseFinder

@Suite(.serialized)
struct PDFToolsTests {
    @Test func mergeExtractReorderRotateAndSplitKeepSourceBytesAndMetadata() async throws {
        let f = try DocumentFixture(); defer { f.remove() }
        let a = try f.pdf("A.pdf", labels: ["ALPHA", "BETA"]), b = try f.pdf("B.pdf", labels: ["GAMMA"])
        let before = try [a,b].map(f.fingerprint), service = PDFToolsService()
        let pages = try await service.inspect([a,b]); #expect(pages.map(\.number) == [1,2,1])
        var plan = [pages[2],pages[0]];plan[0].rotation = 90
        let out = try await service.export(plan, directory: f.output, name: "merged.pdf", split: false, progress: { _ in })
        let doc = try #require(PDFDocument(url: out)); #expect(doc.pageCount == 2)
        #expect(doc.page(at: 0)?.string?.contains("GAMMA") == true);#expect(doc.page(at: 0)?.rotation == 90)
        #expect(doc.page(at: 1)?.string?.contains("ALPHA") == true)
        let split = try await service.export(pages, directory: f.output, name: "Split", split: true, progress: { _ in })
        #expect(try FileManager.default.contentsOfDirectory(atPath: split.path).sorted() == ["Page-0001.pdf","Page-0002.pdf","Page-0003.pdf"])
        for (index, text) in ["ALPHA","BETA","GAMMA"].enumerated() {
            let d = try #require(PDFDocument(url: split.appendingPathComponent(String(format: "Page-%04d.pdf",index+1))))
            #expect(d.pageCount == 1 && d.page(at: 0)?.string?.contains(text) == true)
        }
        #expect(try [a,b].map(f.fingerprint) == before);#expect(try f.stages().isEmpty)
    }
    @Test func imagesBecomeRealPDFPagesAndPreserveImageSources() async throws {
        let f = try DocumentFixture();defer { f.remove() }; let image = try f.png(), before = try f.fingerprint(image), s = PDFToolsService()
        let pages = try await s.inspect([image]);#expect(pages.count == 1 && pages[0].isImage)
        let output = try await s.export(pages,directory:f.output,name:"image.pdf",split:false,progress:{_ in})
        let doc = try #require(PDFDocument(url: output));#expect(doc.pageCount == 1)
        let b = try #require(doc.page(at:0)).bounds(for:.mediaBox);#expect(b.width == 600 && b.height == 400)
        let pixels = try f.render(#require(doc.page(at:0))), center = (200 * 600 + 300) * 4
        #expect(Int(pixels[center+2]) > Int(pixels[center]) + 50)
        #expect(try f.fingerprint(image) == before)
    }
    @Test func compressedImageInputsCannotRetainUnboundedOutputRasters() async throws {
        let f=try DocumentFixture();defer{f.remove()};let image=try f.png(width:4_000,height:4_000),before=try f.fingerprint(image)
        let b=f.input.appendingPathComponent("second.png"),c=f.input.appendingPathComponent("third.png")
        try FileManager.default.copyItem(at:image,to:b);try FileManager.default.copyItem(at:image,to:c)
        let service=PDFToolsService(),plan=try await service.inspect([image,b,c])
        await #expect(throws:(any Error).self) {try await service.export(plan,directory:f.output,name:"too-many-pixels.pdf",split:false,progress:{_ in})}
        #expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty);#expect(try f.fingerprint(image)==before)
    }
    @Test func malformedEncryptedSpecialAndExcessiveInputsFailVisibly() async throws {
        let f = try DocumentFixture();defer { f.remove() };let s=PDFToolsService(), bad=f.input.appendingPathComponent("bad.pdf")
        try Data("damaged".utf8).write(to:bad)
        await #expect(throws:(any Error).self) {try await s.inspect([bad])}
        let good=try f.pdf("good.pdf",labels:["SOURCE"]), doc=try #require(PDFDocument(url:good)), locked=f.input.appendingPathComponent("locked.pdf")
        #expect(doc.write(to:locked,withOptions:[.ownerPasswordOption:"owner",.userPasswordOption:"secret"]))
        await #expect(throws:(any Error).self) {try await s.inspect([locked])}
        let link=f.input.appendingPathComponent("link.pdf");try FileManager.default.createSymbolicLink(at:link,withDestinationURL:good)
        await #expect(throws:(any Error).self) {try await s.inspect([link])}
        await #expect(throws:(any Error).self) {try await s.inspect(Array(repeating:good,count:101))}
        let fifo=f.input.appendingPathComponent("fifo.pdf");#expect(mkfifo(fifo.path,0o600)==0)
        await #expect(throws:(any Error).self) {try await s.inspect([fifo])}
    }
    @Test func reviewedInputEditsAndInvalidPagePlansNeverCommit() async throws {
        let f=try DocumentFixture();defer{f.remove()};let url=try f.pdf("source.pdf",labels:["ONE"]),s=PDFToolsService()
        var plan=try await s.inspect([url]);plan[0].rotation=45
        await #expect(throws:(any Error).self) {try await s.export(plan,directory:f.output,name:"bad.pdf",split:false,progress:{_ in})}
        plan[0].rotation=0;try Data("replacement".utf8).write(to:url)
        await #expect(throws:(any Error).self) {try await s.export(plan,directory:f.output,name:"changed.pdf",split:false,progress:{_ in})}
        #expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
    @Test func existingNamesLinksAndUnsafeNamesKeepPreviousOutputs() async throws {
        let f=try DocumentFixture();defer{f.remove()};let source=try f.pdf("A.pdf",labels:["ONE"]),s=PDFToolsService(),plan=try await s.inspect([source])
        let previous=f.output.appendingPathComponent("previous.pdf");try Data("existing".utf8).write(to:previous)
        for name in ["previous.pdf","../escape.pdf","", "x/y.pdf"] {
            await #expect(throws:(any Error).self) {try await s.export(plan,directory:f.output,name:name,split:false,progress:{_ in})}
        }
        let link=f.output.appendingPathComponent("link.pdf");try FileManager.default.createSymbolicLink(at:link,withDestinationURL:source)
        await #expect(throws:(any Error).self) {try await s.export(plan,directory:f.output,name:"link.pdf",split:false,progress:{_ in})}
        #expect(try Data(contentsOf:previous)==Data("existing".utf8));#expect(try f.stages().isEmpty)
    }
    @Test func cancellationAndLateAuthorizationFailureDiscardOnlyOwnedStages() async throws {
        let f=try DocumentFixture();defer{f.remove()};let url=try f.pdf("A.pdf",labels:["ONE","TWO"]),s=PDFToolsService(),plan=try await s.inspect([url])
        let task=Task {try await s.export(plan,directory:f.output,name:"cancel.pdf",split:false) {_ in withUnsafeCurrentTask{$0?.cancel()}}}
        await #expect(throws:CancellationError.self) {try await task.value};#expect(try f.stages().isEmpty)
        let counter=DocumentAuthorizationProbe()
        let denied=PDFToolsService { _ in try await counter.authorize() }
        await #expect(throws:(any Error).self) {try await denied.export(plan,directory:f.output,name:"denied.pdf",split:false,progress:{_ in})}
        #expect(await counter.count==2);#expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
    @Test func evidenceAndStoragePolicyBlockDerivativeWritesButPermitReads() async throws {
        let f=try DocumentFixture();defer{f.remove()};let source=try f.pdf("A.pdf",labels:["ONE"])
        let protection=await MainActor.run {EvidenceProtection()},guarder=EvidenceAccessGuard(protection:protection)
        let protected=try await guarder.makeSource(f.output);await protection.replace([protected])
        let service=PDFToolsService {try await guarder.checkWrite($0)},plan=try await service.inspect([source])
        await #expect(throws:(any Error).self) {try await service.export(plan,directory:f.output,name:"blocked.pdf",split:false,progress:{_ in})}
        let policy=StoragePolicyService(service:FileOperationsService(),policy:.localOnly,classify:{_ in .otherCloud})
        let restricted=PDFToolsService {try await policy.checkWrite($0)}
        await #expect(throws:(any Error).self) {try await restricted.export(plan,directory:f.output,name:"cloud.pdf",split:false,progress:{_ in})}
        #expect(try f.stages().isEmpty)
    }
    @Test func returnedPDFRendersTheExpectedRotatedPage() async throws {
        let f=try DocumentFixture();defer{f.remove()};let source=try f.pdf("A.pdf",labels:["VISUAL ALPHA"]),s=PDFToolsService()
        var plan=try await s.inspect([source]);plan[0].rotation=90
        let output=try await s.export(plan,directory:f.output,name:"visual.pdf",split:false,progress:{_ in})
        let original=try #require(PDFDocument(url:source)?.page(at:0)?.copy() as? PDFPage);original.rotation=90
        let actual=try #require(PDFDocument(url:output)?.page(at:0))
        #expect(try f.render(original)==f.render(actual))
    }
}

@Suite(.serialized)
struct ArchiveServiceTests {
    @Test func equivalentNativeFileURLsSupportPDFAndArchiveRoundTrips() async throws {
        let f = try DocumentFixture()
        defer { f.remove() }
        let source = try f.pdf("Alias.pdf", labels: ["NATIVE PANEL ALIAS"])
        let before = try f.fingerprint(source)
        let grantedSource = URL(fileURLWithPath: source.lastPathComponent, relativeTo: source.deletingLastPathComponent())
        #expect(grantedSource.path == source.path)
        #expect(grantedSource != grantedSource.standardizedFileURL)
        let pdf = PDFToolsService(), archives = ArchiveService()
        let plan = try await pdf.inspect([grantedSource])
        let derivative = try await pdf.export(plan, directory: f.output, name: "Derivative.pdf", split: false, progress: { _ in })
        #expect(PDFDocument(url: derivative)?.page(at: 0)?.string?.contains("NATIVE PANEL ALIAS") == true)
        let zip = try await archives.createZIP([grantedSource], directory: f.output, name: "Alias.zip", progress: { _ in })
        let grantedZIP = URL(fileURLWithPath: zip.lastPathComponent, relativeTo: zip.deletingLastPathComponent())
        #expect(grantedZIP != grantedZIP.standardizedFileURL)
        let snapshot = try await archives.inspect(grantedZIP)
        #expect(snapshot.members.map(\.path) == ["Alias.pdf"])
        let extracted = try await archives.extract(snapshot, selected: ["Alias.pdf"], directory: f.output, name: "Extracted", progress: { _ in })
        #expect(try Data(contentsOf: extracted.appendingPathComponent("Alias.pdf")) == Data(contentsOf: source))
        #expect(try f.fingerprint(source) == before)
        #expect(try f.stages().isEmpty)
    }
    @Test func createdZIPBrowsesBeforeExtractionAndRoundTripsFilesEmptyFoldersAndUnicode() async throws {
        let f=try DocumentFixture();defer{f.remove()};let folder=f.input.appendingPathComponent("Tree")
        try FileManager.default.createDirectory(at:folder.appendingPathComponent("Empty"),withIntermediateDirectories:true)
        try Data("ALPHA".utf8).write(to:folder.appendingPathComponent("Nguyễn.txt"))
        let nested=folder.appendingPathComponent("Nested");try FileManager.default.createDirectory(at:nested,withIntermediateDirectories:true)
        try Data(repeating:0x37,count:1_500_003).write(to:nested.appendingPathComponent("data.bin"))
        let before=try f.fingerprint(folder.appendingPathComponent("Nguyễn.txt")),s=ArchiveService()
        let zip=try await s.createZIP([folder],directory:f.output,name:"roundtrip.zip",progress:{_ in})
        let zipData=try Data(contentsOf:zip)
        func word(_ at:Int)->Int {Int(zipData[at]) | (Int(zipData[at+1]) << 8)}
        func dword(_ at:Int)->Int {word(at) | (word(at+2) << 16)}
        let end=zipData.count-22
        #expect(Array(zipData[end..<(end+4)])==[0x50,0x4b,0x05,0x06])
        var cursor=dword(end+16),unicodeNames=0
        for _ in 0..<word(end+10) {
            #expect(Array(zipData[cursor..<(cursor+4)])==[0x50,0x4b,0x01,0x02])
            let length=word(cursor+28),name=try #require(String(data:zipData[(cursor+46)..<(cursor+46+length)],encoding:.utf8))
            if name.unicodeScalars.contains(where:{$0.value>127}) {
                unicodeNames+=1;#expect(word(cursor+8)&0x800 != 0)
                let local=dword(cursor+42);#expect(word(local+6)&0x800 != 0)
            }
            cursor+=46+length+word(cursor+30)+word(cursor+32)
        }
        #expect(unicodeNames==1)
        let snapshot=try await s.inspect(zip);#expect(snapshot.members.count==5);#expect(snapshot.children(of:"").map(\.path)==["Tree"])
        #expect(snapshot.children(of:"Tree").contains{$0.path=="Tree/Empty" && $0.isDirectory})
        #expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path)==["roundtrip.zip"])
        let extracted=try await s.extract(snapshot,selected:["Tree"],directory:f.output,name:"Extracted",progress:{_ in})
        #expect(try Data(contentsOf:extracted.appendingPathComponent("Tree/Nguyễn.txt"))==Data("ALPHA".utf8))
        #expect(try Data(contentsOf:extracted.appendingPathComponent("Tree/Nested/data.bin"))==Data(repeating:0x37,count:1_500_003))
        #expect(try f.fingerprint(folder.appendingPathComponent("Nguyễn.txt"))==before);#expect(try f.stages().isEmpty)
        #expect(try FileManager.default.attributesOfItem(atPath:extracted.path)[.posixPermissions] as? Int==0o700)
        #expect(try FileManager.default.attributesOfItem(atPath:extracted.appendingPathComponent("Tree/Nguyễn.txt").path)[.posixPermissions] as? Int==0o600)
    }
    @Test func selectedExtractionDoesNotMaterializeOtherFiles() async throws {
        let f=try DocumentFixture();defer{f.remove()};let zip=try f.archive("selection.zip",format:"zip",entries:[("A/one.txt",Data("one".utf8),false),("B/two.txt",Data("two".utf8),false)])
        let s=ArchiveService(),snapshot=try await s.inspect(zip)
        let output=try await s.extract(snapshot,selected:["A"],directory:f.output,name:"Selected",progress:{_ in})
        #expect(FileManager.default.fileExists(atPath:output.appendingPathComponent("A/one.txt").path));#expect(!FileManager.default.fileExists(atPath:output.appendingPathComponent("B").path))
    }
    @Test func tarCompressedTarAndStandaloneGZIPAreBrowsableAndExtractable() async throws {
        let f=try DocumentFixture();defer{f.remove()};let s=ArchiveService()
        for (name,format) in [("data.tar","tar"),("data.tar.gz","tgz"),("hello.txt.gz","gzip")] {
            let url=try f.archive(name,format:format,entries:[("hello.txt",Data("HELLO".utf8),false)])
            let snapshot=try await s.inspect(url);#expect(snapshot.members.count==1 && snapshot.members[0].path=="hello.txt")
            let out=try await s.extract(snapshot,selected:["hello.txt"],directory:f.output,name:format,progress:{_ in})
            #expect(try Data(contentsOf:out.appendingPathComponent("hello.txt"))==Data("HELLO".utf8))
        }
    }
    @Test func traversalAbsoluteWindowsAndControlNamesAreRefusedBeforeOutputs() async throws {
        let f=try DocumentFixture();defer{f.remove()};let s=ArchiveService()
        for (index,name) in ["../escape", "/absolute", "A/../../outside", "C:/windows", "A\\file", "A/./file", "a\nname"].enumerated() {
            let url=try f.archive("bad-\(index).tar",format:"tar",entries:[(name,Data("x".utf8),false)])
            await #expect(throws:(any Error).self) {try await s.inspect(url)}
        }
        let absoluteDirectory=try f.archive("absolute-directory.tar",format:"tar",entries:[("/",Data(),true)])
        await #expect(throws:(any Error).self) {try await s.inspect(absoluteDirectory)}
        #expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
    @Test func linkSpecialDuplicateAliasAndPrefixConflictsAreRefused() async throws {
        let f=try DocumentFixture();defer{f.remove()};let s=ArchiveService()
        for (index,names) in [["same","same"],["Case","case"],["A/file","a/other"],["a","a/child"]].enumerated() {
            let url=try f.archive("alias-\(index).tar",format:"tar",entries:names.map{($0,Data("x".utf8),false)})
            await #expect(throws:(any Error).self) {try await s.inspect(url)}
        }
        for (index,kind) in [S_IFLNK,S_IFIFO].enumerated() {
            let url=try f.specialArchive("special-\(index).tar",kind:kind)
            await #expect(throws:(any Error).self) {try await s.inspect(url)}
        }
    }
    @Test func changedSnapshotsExistingOutputsAndDirectoryRedirectsCannotOverwrite() async throws {
        let f=try DocumentFixture();defer{f.remove()};let url=try f.archive("source.zip",format:"zip",entries:[("file.txt",Data("x".utf8),false)]),s=ArchiveService(),snapshot=try await s.inspect(url)
        let existing=f.output.appendingPathComponent("Existing");try FileManager.default.createDirectory(at:existing,withIntermediateDirectories:false)
        try Data("keep".utf8).write(to:existing.appendingPathComponent("keep.txt"))
        await #expect(throws:(any Error).self) {try await s.extract(snapshot,selected:["file.txt"],directory:f.output,name:"Existing",progress:{_ in})}
        try Data("changed".utf8).write(to:url)
        await #expect(throws:(any Error).self) {try await s.extract(snapshot,selected:["file.txt"],directory:f.output,name:"Changed",progress:{_ in})}
        #expect(try Data(contentsOf:existing.appendingPathComponent("keep.txt"))==Data("keep".utf8));#expect(try f.stages().isEmpty)
    }
    @Test func cancelledZIPAndExtractionCleanStagingAndKeepSources() async throws {
        let f=try DocumentFixture();defer{f.remove()};let a=try f.pdf("A.pdf",labels:["SOURCE"]),before=try f.fingerprint(a),s=ArchiveService()
        let task=Task {try await s.createZIP([a],directory:f.output,name:"cancel.zip") {_ in withUnsafeCurrentTask{$0?.cancel()}}}
        await #expect(throws:CancellationError.self) {try await task.value}
        let zip=try f.archive("source.zip",format:"zip",entries:[("file.txt",Data(repeating:0x42,count:1_000_000),false)]),snapshot=try await s.inspect(zip)
        let extracting=Task {try await s.extract(snapshot,selected:["file.txt"],directory:f.output,name:"cancelled") {_ in withUnsafeCurrentTask{$0?.cancel()}}}
        await #expect(throws:CancellationError.self) {try await extracting.value}
        #expect(try f.stages().isEmpty);#expect(try f.fingerprint(a)==before);#expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
    @Test func recursiveInputsRefuseLinksAndSelfDescendantOutputs() async throws {
        let f=try DocumentFixture();defer{f.remove()};let s=ArchiveService(),dir=f.input.appendingPathComponent("Folder")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let link=dir.appendingPathComponent("alias");try FileManager.default.createSymbolicLink(at:link,withDestinationURL:f.output)
        await #expect(throws:(any Error).self) {try await s.createZIP([dir],directory:f.output,name:"bad.zip",progress:{_ in})}
        try FileManager.default.removeItem(at:link)
        await #expect(throws:(any Error).self) {try await s.createZIP([dir],directory:dir,name:"recursive.zip",progress:{_ in})}
        #expect(try FileManager.default.contentsOfDirectory(atPath:dir.path).isEmpty)
    }
    @Test func malformedAndExcessivelyDeepArchivesFailWithoutExtraction() async throws {
        let f=try DocumentFixture();defer{f.remove()};let s=ArchiveService(),bad=f.input.appendingPathComponent("bad.zip");try Data("not an archive".utf8).write(to:bad)
        await #expect(throws:(any Error).self) {try await s.inspect(bad)}
        let deep=try f.archive("deep.tar",format:"tar",entries:[(Array(repeating:"dir",count:65).joined(separator:"/")+"/file",Data("x".utf8),false)])
        await #expect(throws:(any Error).self) {try await s.inspect(deep)}
    }
    @Test func damagedZIPChecksumCannotPublishAnExtractedFolder() async throws {
        let f=try DocumentFixture();defer{f.remove()}
        let zip=try f.archive("bad-crc.zip",format:"zip",entries:[("file.txt",Data("checksum contents".utf8),false)])
        var bytes=try Data(contentsOf:zip)
        let range=try #require(bytes.range(of:Data([0x50,0x4b,0x01,0x02])))
        bytes[range.lowerBound+16] ^= 0xff;try bytes.write(to:zip)
        let s=ArchiveService(),snapshot=try await s.inspect(zip)
        await #expect(throws:(any Error).self) {try await s.extract(snapshot,selected:["file.txt"],directory:f.output,name:"Bad CRC",progress:{_ in})}
        #expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
    @Test func excessiveDeclaredBytesAndEntryCountAreRefusedDuringListing() async throws {
        let f=try DocumentFixture();defer{f.remove()};let s=ArchiveService()
        let tar=try f.archive("large.tar",format:"tar",entries:[("file",Data(),false)])
        var bytes=try Data(contentsOf:tar)
        bytes.replaceSubrange(124..<136,with:Array("50000000000\0".utf8))
        bytes.replaceSubrange(148..<156,with:Array(repeating:UInt8(32),count:8))
        let sum=bytes.prefix(512).reduce(0){$0+Int($1)},checksum=Array(String(format:"%06o",sum).utf8)+[0,32]
        bytes.replaceSubrange(148..<156,with:checksum);try bytes.write(to:tar)
        await #expect(throws:(any Error).self) {try await s.inspect(tar)}
        let many=try f.archive("many.tar",format:"tar",entries:(0...10_000).map{("file-\($0)",Data(),false)})
        await #expect(throws:(any Error).self) {try await s.inspect(many)}
        let roots=try f.archive("many-roots.tar",format:"tar",entries:Array(repeating:(".",Data(),true),count:10_001))
        await #expect(throws:(any Error).self) {try await s.inspect(roots)}
    }
    @Test func realEvidenceGuardBlocksZIPAndExtractionDestinations() async throws {
        let f=try DocumentFixture();defer{f.remove()}
        let protection=await MainActor.run{EvidenceProtection()},guarder=EvidenceAccessGuard(protection:protection)
        await protection.replace([try await guarder.makeSource(f.output)])
        let s=ArchiveService{try await guarder.checkWrite($0)}
        let source=try f.pdf("source.pdf",labels:["SOURCE"])
        await #expect(throws:(any Error).self) {try await s.createZIP([source],directory:f.output,name:"blocked.zip",progress:{_ in})}
        let tar=try f.archive("source.tar",format:"tar",entries:[("file",Data("x".utf8),false)]),snapshot=try await s.inspect(tar)
        await #expect(throws:(any Error).self) {try await s.extract(snapshot,selected:["file"],directory:f.output,name:"Blocked",progress:{_ in})}
        #expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
    @Test func lateEvidenceAuthorizationRejectsCompleteStagedArchive() async throws {
        let f=try DocumentFixture();defer{f.remove()};let source=try f.pdf("A.pdf",labels:["ONE"]),probe=DocumentAuthorizationProbe(),s=ArchiveService { _ in try await probe.authorize() }
        await #expect(throws:(any Error).self) {try await s.createZIP([source],directory:f.output,name:"denied.zip",progress:{_ in})}
        #expect(await probe.count==2);#expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
}

private actor DocumentAuthorizationProbe {
    private(set) var count=0
    func authorize() throws {count+=1;if count==2 {throw DocumentToolFailure("Late authorization refused")}}
}

struct DocumentFixture {
    let root:URL;let input:URL;let output:URL
    init() throws {
        root=FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderDocuments-\(UUID())");input=root.appendingPathComponent("Input");output=root.appendingPathComponent("Output")
        try FileManager.default.createDirectory(at:input,withIntermediateDirectories:true);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
    }
    func remove(){try? FileManager.default.removeItem(at:root)}
    func stages() throws->[String] {try FileManager.default.contentsOfDirectory(atPath:output.path).filter{$0.hasPrefix(".CaseFinder-")}}
    func fingerprint(_ url:URL)throws->String {
        var s=stat();guard lstat(url.path,&s)==0 else {throw DocumentToolFailure("Fixture stat failed")}
        return "\(SHA256.hash(data: try Data(contentsOf:url)))|\(s.st_dev)|\(s.st_ino)|\(s.st_mode)|\(s.st_mtimespec)|\(s.st_ctimespec)"
    }
    func pdf(_ name:String,labels:[String])throws->URL {
        let url=input.appendingPathComponent(name);var box=CGRect(x:0,y:0,width:420,height:320)
        guard let context=CGContext(url as CFURL,mediaBox:&box,nil) else {throw DocumentToolFailure("Fixture PDF failed")}
        for label in labels {
            context.beginPDFPage(nil);context.setFillColor(CGColor(gray:1,alpha:1));context.fill(box)
            context.textPosition=CGPoint(x:40,y:200)
            let line=NSAttributedString(string:label,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName("Helvetica" as CFString,30,nil)])
            CTLineDraw(CTLineCreateWithAttributedString(line),context);context.endPDFPage()
        };context.closePDF();return url
    }
    func png(width:Int=600,height:Int=400)throws->URL {
        let url=input.appendingPathComponent("image.png")
        guard let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),let dest=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil) else {throw DocumentToolFailure("Fixture image failed")}
        c.setFillColor(CGColor(red:0.2,green:0.4,blue:0.8,alpha:1));c.fill(CGRect(x:0,y:0,width:width,height:height))
        guard let cg=c.makeImage() else {throw DocumentToolFailure("Fixture raster failed")};CGImageDestinationAddImage(dest,cg,nil)
        guard CGImageDestinationFinalize(dest) else {throw DocumentToolFailure("Fixture image write failed")};return url
    }
    func render(_ page:PDFPage)throws->Data {
        let b=page.bounds(for:.mediaBox),rotated=page.rotation%180 != 0,w=Int(rotated ? b.height:b.width),h=Int(rotated ? b.width:b.height)
        guard let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),let ref=page.pageRef else {throw DocumentToolFailure("Render failed")}
        context.setFillColor(CGColor(gray:1,alpha:1));context.fill(CGRect(x:0,y:0,width:w,height:h));context.concatenate(ref.getDrawingTransform(.mediaBox,rect:CGRect(x:0,y:0,width:w,height:h),rotate:0,preserveAspectRatio:true));context.drawPDFPage(ref)
        guard let data=context.data else {throw DocumentToolFailure("Render pixels missing")};return Data(bytes:data,count:w*h*4)
    }
    func archive(_ name:String,format:String,entries:[(String,Data,Bool)])throws->URL {
        let url=input.appendingPathComponent(name),fd=Darwin.open(url.path,O_WRONLY|O_CREAT|O_EXCL,0o600)
        guard fd>=0,let writer=archive_write_new() else {throw DocumentToolFailure("Fixture archive failed")};defer{archive_write_free(writer);Darwin.close(fd)}
        if format=="zip" {guard archive_write_set_format_zip(writer)==0 else {throw DocumentToolFailure("ZIP fixture format failed")}}
        else if format=="gzip" {_ = archive_write_set_format_raw(writer);_ = archive_write_add_filter_gzip(writer)}
        else {_ = archive_write_set_format_pax_restricted(writer);if format=="tgz" {_ = archive_write_add_filter_gzip(writer)}}
        guard archive_write_open_fd(writer,fd)==0 else {throw DocumentToolFailure("Fixture archive open failed")}
        for (path,data,folder) in entries {
            guard let e=archive_entry_new() else {throw DocumentToolFailure("Fixture entry failed")};defer{archive_entry_free(e)}
            archive_entry_set_pathname_utf8(e,path);archive_entry_set_filetype(e,UInt32(folder ? S_IFDIR:S_IFREG));archive_entry_set_perm(e,0o600);archive_entry_set_size(e,folder ? 0:Int64(data.count))
            guard archive_write_header(writer,e)==0 else {throw DocumentToolFailure("Fixture header failed")}
            if !folder {let n=data.withUnsafeBytes{archive_write_data(writer,$0.baseAddress,$0.count)};guard n==data.count else {throw DocumentToolFailure("Fixture data failed")}}
            guard archive_write_finish_entry(writer)==0 else {throw DocumentToolFailure("Fixture finish failed")}
        };guard archive_write_close(writer)==0 else {throw DocumentToolFailure("Fixture close failed")};return url
    }
    func specialArchive(_ name:String,kind:mode_t)throws->URL {
        let url=input.appendingPathComponent(name),fd=Darwin.open(url.path,O_WRONLY|O_CREAT|O_EXCL,0o600)
        guard fd>=0,let a=archive_write_new(),let e=archive_entry_new() else {throw DocumentToolFailure("Fixture special failed")};defer{archive_entry_free(e);archive_write_free(a);Darwin.close(fd)}
        _ = archive_write_set_format_pax_restricted(a);_ = archive_write_open_fd(a,fd);archive_entry_set_pathname_utf8(e,"special");archive_entry_set_filetype(e,UInt32(kind));archive_entry_set_perm(e,0o600);archive_entry_set_size(e,0)
        if kind==S_IFLNK {archive_entry_set_symlink(e,"../../outside")}
        guard archive_write_header(a,e)==0,archive_write_close(a)==0 else {throw DocumentToolFailure("Fixture special header failed")};return url
    }
}

@Suite(.serialized)
@MainActor
struct DocumentToolsViewModelTests {
    @Test func explicitLoadEditingAndReopeningDoNotReplayWork() async throws {
        let f=try DocumentFixture();defer{f.remove()};let url=try f.pdf("A.pdf",labels:["ONE","TWO"]),service=PDFToolsService()
        let m=make(f,inputs:[url]);#expect(m.pages.isEmpty && m.snapshot==nil && m.lastOutput==nil)
        m.loadPages();await settled(m);#expect(m.pages.count==2)
        let id=m.pages[0].id;m.pageSelection=[id];m.rotatePages();m.movePage(1)
        #expect(m.pages[1].id==id && m.pages[1].rotation==90);m.removePages();#expect(m.pages.count==1)
        let reopened=make(f,inputs:[url]);#expect(reopened.pages.isEmpty && reopened.snapshot==nil)
        #expect(try await service.inspect([url]).count==2)
    }
    @Test func mutationHoldsGlobalLeaseUntilCommitAndRefresh() async throws {
        let f=try DocumentFixture();defer{f.remove()};let url=try f.pdf("A.pdf",labels:["ONE"]),session=FileOperationSession(),probe=DocumentPDFProbe()
        let m=DocumentToolsViewModel(inputs:[url],tab:.pdf,pdf:probe,archives:ArchiveService(),access:DocumentFolderAccess(f.output),session:session)
        m.loadPages();await settled(m);await m.chooseOutput();m.exportPDF()
        for _ in 0..<100 {if await probe.started{break};try await Task.sleep(for:.milliseconds(10))}
        #expect(m.isBusy && session.isBusy && !m.canEdit);m.cancel();#expect(m.isBusy)
        await probe.finish(f.output.appendingPathComponent("committed.pdf"));await settled(m)
        #expect(!session.isBusy && m.lastOutput?.lastPathComponent=="committed.pdf")
    }
    @Test func volumeLossCancelsReadAndRejectsIgnoringProvidersLateResult() async throws {
        let f=try DocumentFixture();defer{f.remove()};let url=try f.pdf("A.pdf",labels:["ONE"]),probe=DocumentPDFProbe(holdInspection:true)
        let m=DocumentToolsViewModel(inputs:[url],tab:.pdf,pdf:probe,archives:ArchiveService(),access:DocumentFolderAccess(f.output),session:FileOperationSession())
        m.loadPages();for _ in 0..<100 {if await probe.started{break};try await Task.sleep(for:.milliseconds(10))}
        m.storageDidUnmount(f.root);await probe.finish(f.output);await settled(m)
        #expect(m.pages.isEmpty && m.failure != nil)
    }
    @Test func ownerToolBlocksOtherWindowsWorkspaceManagementAndClose() async throws {
        let f=try DocumentFixture();defer{f.remove()};let library=WorkspaceLibrary(store:WorkspaceStore(url:f.root.appendingPathComponent("workspaces.json")))
        let model=WorkspaceViewModel(library:library,window:library.windows[0]);await model.start();model.openDocumentTools(.archive)
        #expect(model.documentTools != nil && model.hasPendingFileDialog && !model.canClose && !model.canManage)
        #expect(library.hasPendingInteraction);model.openOCR();#expect(model.ocr==nil)
        model.closeDocumentTools();#expect(model.documentTools==nil && model.canClose)
    }
    @Test func missingVolumePreflightKeepsOutputsAndReleasesLease() async throws {
        let f=try DocumentFixture();defer{f.remove()};let url=try f.pdf("A.pdf",labels:["ONE"]),session=FileOperationSession()
        let m=DocumentToolsViewModel(inputs:[url],tab:.archive,pdf:PDFToolsService(),archives:ArchiveService(),access:DocumentFolderAccess(f.output),session:session,unavailable:{_ in f.root})
        await m.chooseOutput();m.createZIP();await settled(m)
        #expect(m.failure != nil && !session.isBusy && m.lastOutput==nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath:f.output.path).isEmpty)
    }
    private func make(_ f:DocumentFixture,inputs:[URL])->DocumentToolsViewModel {
        DocumentToolsViewModel(inputs:inputs,tab:.pdf,pdf:PDFToolsService(),archives:ArchiveService(),access:DocumentFolderAccess(f.output),session:FileOperationSession())
    }
    private func settled(_ m:DocumentToolsViewModel) async {
        for _ in 0..<500 {if !m.isBusy{return};try? await Task.sleep(for:.milliseconds(10))};Issue.record("Document tool did not settle")
    }
}

@MainActor
private final class DocumentFolderAccess:FolderAccessProviding {
    let homeDirectory:URL?;init(_ url:URL){homeDirectory=url}
    func hasGrant(for url:URL)->Bool{true}
    func chooseFolder(startingAt url:URL?)async->URL?{homeDirectory}
    func chooseDestination(startingAt url:URL?,move:Bool)async->URL?{homeDirectory}
}
private actor DocumentPDFProbe:PDFToolsProviding {
    let holdInspection:Bool;private(set)var started=false
    private var continuation:CheckedContinuation<URL,Never>?
    init(holdInspection:Bool=false){self.holdInspection=holdInspection}
    func inspect(_ urls:[URL])async throws->[DocumentPage] {
        if holdInspection {started=true;_ = await withCheckedContinuation{continuation=$0}}
        let url=urls[0],input=DocumentInput(url:url,stamp:OCRFingerprint(device:0,inode:0,size:0,modifiedSeconds:0,modifiedNanoseconds:0,changedSeconds:0,changedNanoseconds:0))
        return [DocumentPage(input:input,number:1,isImage:false,label:"Test page")]
    }
    func export(_ pages:[DocumentPage],directory:URL,name:String,split:Bool,progress:@escaping @Sendable(String)async->Void)async throws->URL {
        started=true;return await withCheckedContinuation{continuation=$0}
    }
    func finish(_ url:URL){continuation?.resume(returning:url);continuation=nil}
}
