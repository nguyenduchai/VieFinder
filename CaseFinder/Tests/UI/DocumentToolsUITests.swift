import AppKit
import CoreGraphics
import CoreText
import ImageIO
import PDFKit
import XCTest

@MainActor
final class DocumentToolsUITests: XCTestCase {
    private var app:XCUIApplication?
    private var root:URL?
    private var clipboard:[NSPasteboardItem]=[]
    override func setUp() async throws {
        try await super.setUp();continueAfterFailure=false
        clipboard=NSPasteboard.general.pasteboardItems?.map{item in
            let copy=NSPasteboardItem();for type in item.types{if let data=item.data(forType:type){copy.setData(data,forType:type)}};return copy
        } ?? []
    }
    override func tearDown() async throws {
        if let app,app.state != .notRunning {let a=XCTAttachment(string:app.debugDescription);a.name="DocumentTools-AX";a.lifetime = .keepAlways;add(a);app.terminate()}
        if let root{try? FileManager.default.removeItem(at:root)}
        NSPasteboard.general.clearContents();if !clipboard.isEmpty{NSPasteboard.general.writeObjects(clipboard)}
        try await super.tearDown()
    }
    func testPDFPlanAndArchiveRoundTripInLightMode()throws{try workflow("light")}
    func testPDFPlanAndArchiveRoundTripInDarkMode()throws{try workflow("dark")}
    func testEvidenceInputsRemainReadableAndProtectedOutputIsRefused()throws{
        let folders=try fixture(),app=launch("dark"),source=folders.input.appendingPathComponent("A.pdf"),before=try Data(contentsOf:source)
        open(folders.input,app);app.tables["fileTable"].staticTexts["A.pdf"].click()
        command("File","Mark Current Folder as Evidence Source",app)
        XCTAssertTrue(app.staticTexts["evidenceReadOnly"].waitForExistence(timeout:10))
        tool("PDF Tools…",app);app.buttons["loadDocumentPages"].click();contains("pdfPlanSummary","2 page(s)",app)
        output(folders.output,app);app.buttons["exportDocumentPDF"].click();contains("documentToolMessage","Created:",app)
        XCTAssertEqual(PDFDocument(url:folders.output.appendingPathComponent("Combined.pdf"))?.pageCount,2)
        output(folders.input,app);edit("Blocked.pdf",app.textFields["documentPDFName"]);app.buttons["exportDocumentPDF"].click()
        XCTAssertTrue(app.staticTexts["documentToolError"].waitForExistence(timeout:15));XCTAssertFalse(FileManager.default.fileExists(atPath:folders.input.appendingPathComponent("Blocked.pdf").path))
        XCTAssertEqual(try Data(contentsOf:source),before)
    }
    private func workflow(_ appearance:String)throws{
        let folders=try fixture(),app=launch(appearance),sources=["A.pdf","B.pdf","image.png"].map{folders.input.appendingPathComponent($0)},before=try ["A.pdf","B.pdf","image.png"].map{try Data(contentsOf:folders.input.appendingPathComponent($0))}
        open(folders.input,app);app.tables["fileTable"].staticTexts["A.pdf"].click();app.typeKey("a",modifierFlags:.command)
        tool("PDF Tools…",app);XCTAssertFalse(app.buttons["exportDocumentPDF"].isEnabled)
        app.buttons["loadDocumentPages"].click();contains("pdfPlanSummary","4 page(s)",app)
        let table=app.descendants(matching:.any).matching(identifier:"documentPagePlan").firstMatch
        table.staticTexts["A.pdf"].firstMatch.click();app.buttons["rotateDocumentPages"].click();app.buttons["moveDocumentPageDown"].click()
        output(folders.output,app);app.buttons["exportDocumentPDF"].click();contains("documentToolMessage","Created:",app)
        let combined=try XCTUnwrap(PDFDocument(url:folders.output.appendingPathComponent("Combined.pdf")))
        XCTAssertEqual(combined.pageCount,4);XCTAssertTrue(combined.page(at:0)?.string?.contains("BETA")==true);XCTAssertEqual(combined.page(at:1)?.rotation,90)
        edit("Selected.pdf",app.textFields["documentPDFName"]);app.buttons["extractDocumentPages"].click();contains("documentToolMessage","Selected.pdf",app)
        let selected=try XCTUnwrap(PDFDocument(url:folders.output.appendingPathComponent("Selected.pdf")));XCTAssertEqual(selected.pageCount,1);XCTAssertTrue(selected.string?.contains("ALPHA")==true)
        app.buttons["splitDocumentPDF"].click();contains("documentToolMessage","Split Pages",app)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:folders.output.appendingPathComponent("Split Pages").path).count,4)
        let pdfShot=XCTAttachment(screenshot:app.sheets.firstMatch.screenshot());pdfShot.name="Phase16-PDF-"+appearance;pdfShot.lifetime = .keepAlways;add(pdfShot)
        app.buttons["closeDocumentTools"].click()
        tool("Archive Browser & ZIP…",app);output(folders.output,app);app.buttons["createDocumentZIP"].click();contains("documentToolMessage","Created ZIP:",app)
        app.buttons["closeDocumentTools"].click();open(folders.output,app)
        XCTAssertTrue(app.tables["fileTable"].staticTexts["Archive.zip"].waitForExistence(timeout:10))
        app.tables["fileTable"].staticTexts["Archive.zip"].click();tool("Archive Browser & ZIP…",app)
        app.buttons["browseDocumentArchive"].click();contains("archiveEntrySummary","6 actual archive entries",app)
        let archive=app.descendants(matching:.any).matching(identifier:"documentArchiveTable").firstMatch
        archive.staticTexts["Nested"].click();app.buttons["openArchiveFolder"].click();contains("archiveFolderPath","/Nested",app)
        archive.staticTexts["note.txt"].click();output(folders.output,app)
        edit("Selected Archive",app.textFields["documentExtractName"]);app.buttons["extractArchiveSelection"].click();contains("documentToolMessage","Extracted to new folder:",app)
        XCTAssertEqual(try Data(contentsOf:folders.output.appendingPathComponent("Selected Archive/Nested/note.txt")),Data("NESTED".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath:folders.output.appendingPathComponent("Selected Archive/A.pdf").path))
        app.buttons["archiveFolderUp"].click();edit("Extracted Archive",app.textFields["documentExtractName"]);app.buttons["extractArchiveAll"].click();contains("documentToolMessage","Extracted Archive",app)
        for (index,url) in sources.enumerated(){XCTAssertEqual(try Data(contentsOf:url),before[index]);XCTAssertEqual(try Data(contentsOf:folders.output.appendingPathComponent("Extracted Archive/"+url.lastPathComponent)),before[index])}
        let zipShot=XCTAttachment(screenshot:app.sheets.firstMatch.screenshot());zipShot.name="Phase16-Archive-"+appearance;zipShot.lifetime = .keepAlways;add(zipShot)
        app.buttons["closeDocumentTools"].click();app.typeKey("q",modifierFlags:.command);XCTAssertTrue(app.wait(for:.notRunning,timeout:15))
        app.launch();app.activate();XCTAssertTrue(app.tables["fileTable"].waitForExistence(timeout:15));tool("PDF Tools…",app);contains("pdfPlanSummary","0 page(s)",app)
    }
    private func launch(_ appearance:String)->XCUIApplication{
        let app=XCUIApplication();self.app=app
        app.launchArguments=["-ApplePersistenceIgnoreState","YES","-AppleLanguages","(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"]=UUID().uuidString;app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"]=appearance
        app.launch();app.activate();XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout:15));return app
    }
    private func open(_ url:URL,_ app:XCUIApplication){app.activate();app.typeKey("o",modifierFlags:[.command,.shift]);panel(url,app);XCTAssertTrue(app.tables["fileTable"].waitForExistence(timeout:10))}
    private func output(_ url:URL,_ app:XCUIApplication){app.activate();app.buttons["chooseDocumentOutput"].click();panel(url,app);contains("documentOutputFolder",url.lastPathComponent,app)}
    private func panel(_ url:URL,_ app:XCUIApplication){
        let panel=app.descendants(matching:.any).matching(identifier:"open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout:10));app.activate();app.typeKey("g",modifierFlags:[.command,.shift])
        let path=app.textFields["PathTextField"];XCTAssertTrue(path.waitForExistence(timeout:10));edit(url.path+"/",path);path.typeKey(.return,modifierFlags:[])
        expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:path);waitForExpectations(timeout:10);app.activate();panel.buttons["OKButton"].click()
    }
    private func tool(_ title:String,_ app:XCUIApplication){command("Tools",title,app);XCTAssertTrue(app.buttons["closeDocumentTools"].waitForExistence(timeout:10))}
    private func command(_ menu:String,_ title:String,_ app:XCUIApplication){
        app.activate();app.menuBars.menuBarItems[menu].click();let item=app.menuItems[title];XCTAssertTrue(item.isEnabled);item.click();if item.isHittable{app.typeKey(.return,modifierFlags:[])}
    }
    private func edit(_ text:String,_ field:XCUIElement){field.click();field.typeKey("a",modifierFlags:.command);NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string);field.typeKey("v",modifierFlags:.command)}
    private func contains(_ id:String,_ value:String,_ app:XCUIApplication){
        expectation(for:NSPredicate(format:"label CONTAINS %@ OR value CONTAINS %@",value,value),evaluatedWith:app.staticTexts[id]);waitForExpectations(timeout:20)
        if id=="documentToolMessage" {expectation(for:NSPredicate(format:"enabled == true"),evaluatedWith:app.buttons["closeDocumentTools"]);waitForExpectations(timeout:15)}
    }
    private func fixture()throws->(input:URL,output:URL){
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderDocumentUI-\(UUID())");self.root=root
        let input=root.appendingPathComponent("Input"),output=root.appendingPathComponent("Output")
        for dir in [input,output,input.appendingPathComponent("Empty"),input.appendingPathComponent("Nested")]{try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)}
        try Data("NESTED".utf8).write(to:input.appendingPathComponent("Nested/note.txt"))
        for (name,labels) in [("A.pdf",["ALPHA","BETA"]),("B.pdf",["GAMMA"])]{
            var box=CGRect(x:0,y:0,width:420,height:320);let c=try XCTUnwrap(CGContext(input.appendingPathComponent(name) as CFURL,mediaBox:&box,nil))
            for label in labels{c.beginPDFPage(nil);c.textPosition=CGPoint(x:40,y:200);CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string:label,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName("Helvetica" as CFString,30,nil)])),c);c.endPDFPage()};c.closePDF()
        }
        let bitmap=try XCTUnwrap(CGContext(data:nil,width:600,height:400,bitsPerComponent:8,bytesPerRow:2400,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue));bitmap.setFillColor(CGColor(red:0.2,green:0.4,blue:0.8,alpha:1));bitmap.fill(CGRect(x:0,y:0,width:600,height:400))
        let dest=try XCTUnwrap(CGImageDestinationCreateWithURL(input.appendingPathComponent("image.png") as CFURL,"public.png" as CFString,1,nil));CGImageDestinationAddImage(dest,try XCTUnwrap(bitmap.makeImage()),nil);XCTAssertTrue(CGImageDestinationFinalize(dest))
        return(input,output)
    }
}
