import Foundation
import Testing
@testable import Core

final class FakeRunner:Runner {
    var calls = [(String,[String])]()
    var check: ((String,[String]) -> Void)?
    var failPrivacy = false
    var failedRegistrations = Set<String>()
    var entries = [LoginEntry]()
    var loginDenied = false
    var loginStuck = false
    func loginItems(removing target:LoginEntry?) throws -> [LoginEntry] {
        let args = target.map { ["delete",$0.name,$0.path] } ?? ["list"]
        calls.append(("System Events",args))
        check?("System Events",args)
        if loginDenied { throw NSError(domain:NSOSStatusErrorDomain,code:-1743) }
        if let target, !loginStuck { entries.removeAll { $0 == target } }
        return entries
    }
    var background = Response(status:1)
    var packages = [String:[String]]()
    func run(_ binary:String,_ args:[String]) -> Response {
        calls.append((binary.leaf,args))
        check?(binary.leaf,args)
        if binary.leaf == "lsregister", let path = args.last, failedRegistrations.contains(path) { return Response(status:1) }
        if binary.leaf == "sfltool" { return background }
        if binary.leaf == "pkgutil" {
            if args.first == "--pkgs" { return Response(status:0,text:packages.keys.sorted().joined(separator:"\n")) }
            if let id = args.last, let files = packages[id] {
                if args.first == "--pkg-info-plist" {
                    return Response(status:0,text:"<plist version='1.0'><dict><key>volume</key><string>/</string><key>install-location</key><string>/</string></dict></plist>")
                }
                if args.first == "--only-files" { return Response(status:0,text:files.joined(separator:"\n")) }
            }
        }
        return Response(status:binary.leaf == "tccutil" && failPrivacy ? 1 : 0)
    }
}
final class Fixture {
    let root = URL(fileURLWithPath:"/private/tmp").appendingPathComponent(UUID().uuidString)
    let fake = FakeRunner()
    var disk: Disk { Disk(root:root.path,home:"/Users/test") }
    var engine: Engine { Engine(disk,fake) }
    let app = "/Applications/Foxtrot.app"
    let prefs = "/Users/test/Library/Preferences/org.garden.Foxtrot.plist"
    let service = "/Library/LaunchDaemons/org.garden.Foxtrot.agent.plist"
    init() throws { try dir("/Users/test/.Trash") }
    deinit { try? FileManager.default.removeItem(at:root) }
    func dir(_ p:String) throws { try FileManager.default.createDirectory(atPath:disk.real(p),withIntermediateDirectories:true) }
    func file(_ p:String,_ data:[String:Any] = [:]) throws {
        try dir(p.parent)
        try PropertyListSerialization.data(fromPropertyList:data,format:.xml,options:0).write(to:URL(fileURLWithPath:disk.real(p)))
    }
    func setup() throws {
        try file(app + "/Contents/Info.plist",["CFBundleIdentifier":"org.garden.Foxtrot"])
        try file(app + "/Contents/PlugIns/Tool.appex/Contents/Info.plist",["CFBundleIdentifier":"org.garden.Foxtrot.Tool"])
        try file("/Applications/Unrelated.app/Contents/Info.plist",["CFBundleIdentifier":"net.isolated.Other"])
        try file(prefs)
        try file(service,["Label":"org.garden.Foxtrot.agent","Program":app + "/Contents/MacOS/runner"])
    }
}

struct FlowTests {
    @Test func phasesAndScope() throws {
        let f = try Fixture()
        try f.setup()
        let report = f.engine.preview(f.app)
        #expect(report.recommended.count == 3)
        var steps = [Int]()
        f.fake.check = { tool,_ in
            if tool == "tccutil" { #expect(f.disk.safe(f.app)); #expect(!f.disk.safe(f.service)) }
            if tool == "defaults" { #expect(!f.disk.safe(f.prefs)) }
            if tool == "lsregister" { #expect(!f.disk.safe(f.app)) }
        }
        let result = f.engine.execute(report,ids:report.recommended,mode:.trash) { n,_ in if n > 0 && steps.last != n { steps.append(n) } }
        #expect(!result.interrupted)
        #expect(steps == [1,2,3,4,5])
        let commands = f.fake.calls.filter { ["launchctl","tccutil","defaults","lsregister"].contains($0.0) }
        #expect(commands.map { $0.0 } == ["launchctl"] + Array(repeating:"tccutil",count:6) + ["defaults","lsregister","lsregister"])
        let expected = ["org.garden.Foxtrot","org.garden.Foxtrot.Tool"].flatMap { id in
            ["All","Accessibility","ListenEvent"].map { ["reset",$0,id] }
        }
        #expect(commands.filter { $0.0 == "tccutil" }.map { $0.1 } == expected)
        #expect(commands.filter { $0.0 == "lsregister" }.map { $0.1 } == [["-u",f.app],["-u","/Users/test/.Trash/Foxtrot.app"]])
        #expect(f.disk.safe("/Applications/Unrelated.app"))
    }
    @Test func changedFileAndPrivacyFailure() throws {
        let f = try Fixture()
        try f.setup()
        let report = f.engine.preview(f.app)
        try f.file(f.prefs,["changed":"new"])
        f.fake.failPrivacy = true
        let result = f.engine.execute(report,ids:report.recommended,mode:.erase) { _,_ in }
        #expect(result.tccFailed)
        #expect(f.disk.safe(f.prefs))
        #expect(!f.disk.safe(f.app))
        #expect(f.fake.calls.filter { $0.0 == "lsregister" }.count == 1)
    }
    @Test func receipts() throws {
        let f = try Fixture()
        try f.file("/usr/local/bin/test")
        var package = Receipt(id:"org.package.tools",files:["/usr/local/bin/test"],dirs:[])
        #expect(package.layer(f.disk) == nil)
        package.files.insert("/Applications/Absent.app/Contents/Info.plist")
        #expect(package.layer(f.disk) == .orange)
        package.files.remove("/usr/local/bin/test")
        #expect(package.layer(f.disk) == .red)
        package.files = ["/Volumes/Missing/Tools/bin"]
        #expect(package.layer(f.disk) == nil)
    }
    @Test func agentsAndSearch() throws {
        let f = try Fixture()
        try f.file(f.service,["Label":"org.garden.Foxtrot.agent","ProgramArguments":["/opt/bin/gone"]])
        try f.file("/usr/bin/tool")
        for cmd in ["tool","/Volumes/Absent/x"] {
            try f.file("/Library/LaunchDaemons/org.other." + cmd.leaf + ".plist",["Label":"org.test.foo","Program":cmd])
        }
        try f.file(f.prefs)
        let report = f.engine.hunt()
        #expect(report.items.filter { $0.grade == .red }.map(\.path) == [f.service])
        #expect(report.items.contains { $0.reason.hasPrefix("KESİN BOZUK SERVİS") })
        #expect(report.items.contains { $0.path == f.prefs && $0.grade == .orange })
        #expect(f.engine.hunt("FOX").items.count == 2)
        #expect(f.engine.hunt("fo").items.isEmpty)
        #expect(report.recommended.isEmpty)
    }
    @Test func protectVendorsAndGroups() throws {
        let f = try Fixture()
        try f.setup()
        try f.file("/Applications/Other.app/Contents/Info.plist",["CFBundleIdentifier":"org.garden.Other"])
        let vendor = "/Users/test/Library/Application Support/Garden"
        try f.dir(vendor)
        try f.file("/Applications/Brave Browser.app/Contents/Info.plist",["CFBundleIdentifier":"com.brave.Browser"])
        try f.dir("/Users/test/Library/Application Support/BraveSoftware")
        #expect(f.engine.preview(f.app).items.first { $0.path == vendor }?.shared == true)
        #expect(f.engine.hunt("brave").items.first { $0.path.hasSuffix("BraveSoftware") }?.shared == true)
    }
    @Test func uidInBTM() throws {
        let f = try Fixture()
        let rows = f.engine.parseBTM("Records for UID 501\n#1:\nIdentifier: org.gone.Item\nURL: ~/Library/Gone.app")
        #expect(rows.first?.path == homeDirectory(501).map { $0 + "/Library/Gone.app" })
        let numeric = f.engine.parseBTM("Records for UID 501 : x\n#1:\nIdentifier: org.gone.Item\nURL: /Users/501/Library/Gone.app")
        #expect(numeric.first?.path == homeDirectory(501).map { $0 + "/Library/Gone.app" })
    }
    @Test func sharedReceiptAndEmptyDirectory() throws {
        let f = try Fixture()
        try f.setup()
        let tool = "/usr/local/bin/foxtrotctl"
        try f.file(tool)
        f.fake.packages = ["org.garden.Foxtrot":[tool],"net.test.Second":[tool]]
        let report = f.engine.preview(f.app)
        #expect(report.items.first { $0.path == tool }?.shared == true)
        let folder = "/Library/Tools/Foxtrot"
        try f.dir(folder)
        let row = Item(kind:.receiptDir,path:folder,category:"",reason:"",mark:f.disk.stamp(folder,shallow:true))
        try f.file(folder + "/keep")
        let outcome = f.disk.remove(Request(change:.remove,item:row,mode:.erase,selected:nil))
        #expect(!outcome.ok)
        #expect(f.disk.safe(folder + "/keep"))
    }
    @Test func linkAfterPreview() throws {
        let f = try Fixture()
        try f.setup()
        let report = f.engine.preview(f.app)
        let protected = f.disk.real(f.prefs) + ".other"
        try FileManager.default.moveItem(atPath:f.disk.real(f.prefs),toPath:protected)
        try FileManager.default.createSymbolicLink(atPath:f.disk.real(f.prefs),withDestinationPath:protected)
        _ = f.engine.execute(report,ids:report.recommended,mode:.erase) { _,_ in }
        #expect(FileManager.default.fileExists(atPath:protected))
        #expect(f.disk.info(f.prefs)?.st_mode != nil)
    }
    @Test func neverFollowBundleLinks() throws {
        let f = try Fixture()
        try f.setup()
        try f.file("/keep",["data":"unrelated"])
        try FileManager.default.createSymbolicLink(atPath:f.disk.real(f.app + "/Contents/link"),withDestinationPath:f.disk.real("/keep"))
        try f.file(f.app + "/Contents/z",["data":"a"])
        let before = try #require(f.disk.stamp(f.app,app:true))
        try f.file(f.app + "/Contents/z",["data":"more text"])
        #expect(f.disk.stamp(f.app,app:true)?.digest != before.digest)
        let report = f.engine.preview(f.app)
        _ = f.engine.execute(report,ids:report.recommended,mode:.erase) { _,_ in }
        #expect(f.disk.safe("/keep"))
    }
    @Test func noGlobalReset() throws {
        let folder = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at:folder,includingPropertiesForKeys:nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf:file,encoding:.utf8)
            #expect(!text.lowercased().contains("resetbtm"))
        }
    }
}
