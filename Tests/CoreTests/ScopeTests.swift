import Testing
import Foundation
@testable import Core

struct ScopeTests {
    let home = "/Users/test"
    let cache = "/Users/test/Library/Caches/org.garden.Foxtrot"
    let recent = "/Users/test/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments"
    let crash = "/Users/test/Library/Application Support/CrashReporter"

    @Test func homeAndCloudBoundaries() throws {
        let d = try Fixture()
        for folder in ["Documents","Desktop","Downloads"] {
            #expect(!d.disk.allows(home + "/" + folder + "/item"))
            #expect(d.disk.allows(cache + "/" + folder))
            #expect(d.disk.allows("/Library/" + folder + "/item"))
            #expect(d.disk.allows("/Users/second/" + folder + "/item"))
            let app = home + "/" + folder + "/Drop.app"
            #expect(d.disk.allows(app,selected:app))
        }
        for root in ["Library/Mobile Documents/com~apple~CloudDocs","Library/CloudStorage/iCloud Drive","iCloud Drive"] {
            let app = home + "/" + root + "/Cloud.app"
            #expect(!d.disk.allows(app,selected:app))
        }
        #expect(!d.disk.allows(home + "/Library/Caches/com.apple.metal"))
    }

    @Test(arguments:[Mode.trash,Mode.erase])
    func entireOwnedTreeAndSizes(_ mode:Mode) throws {
        let f = try Fixture()
        try f.setup()
        let paths = [cache + "/com.apple.metal/metalfe/one",cache + "/documents/keep.db",cache + "/.hidden",
                     f.app + "/Contents/Resources/com.apple.metal/metalfe/x",f.app + "/Contents/Resources/Documents/info"]
        for p in paths { try f.file(p,["a":p]) }
        try f.file(home + "/Documents/outside",["data":String(repeating:"x",count:4000)])
        let link = cache + "/Desktop"
        try FileManager.default.createSymbolicLink(atPath:f.disk.real(link),withDestinationPath:f.disk.real(home + "/Documents"))
        let report = f.engine.preview(f.app)
        let row = try #require(report.items.first { $0.path == cache })
        let app = try #require(report.items.first { $0.isBundle })
        let files = paths + [link,f.app + "/Contents/Info.plist",f.app + "/Contents/PlugIns/Tool.appex/Contents/Info.plist"]
        let expected = try files.reduce(Int64.zero) { sum,p in
            if p == link { return sum + (f.disk.info(p)?.st_blocks ?? 0) * 512 }
            let values = try URL(fileURLWithPath:f.disk.real(p)).resourceValues(forKeys:[.totalFileAllocatedSizeKey])
            return sum + Int64(try #require(values.totalFileAllocatedSize))
        }
        #expect(row.size + app.size == expected)
        #expect(report.recommended.contains(row.id) && report.recommended.contains(app.id))
        let result = f.engine.execute(report,ids:report.recommended,mode:mode) { _,_ in }
        #expect(!result.interrupted && f.disk.missing(f.app) && f.disk.missing(cache))
        #expect(f.disk.safe(home + "/Documents/outside"))
    }
    @Test(arguments:[Mode.trash,Mode.erase])
    func itemItselfIsLink(_ mode:Mode) throws {
        let f = try Fixture()
        try f.setup()
        try f.dir(cache.parent)
        let original = home + "/Downloads/source"
        try f.file(original + "/keep")
        try FileManager.default.createSymbolicLink(atPath:f.disk.real(cache),withDestinationPath:f.disk.real(original))
        let report = f.engine.preview(f.app)
        let row = try #require(report.items.first { $0.path == cache })
        #expect(row.size == (f.disk.info(cache)?.st_blocks ?? 0) * 512)
        #expect(f.disk.remove(Request(change:.remove,item:row,mode:mode,selected:f.app)).ok)
        #expect(f.disk.info(cache) == nil && f.disk.safe(original + "/keep"))
    }
    @Test func exactNameAndHelpers() throws {
        let f = try Fixture()
        try f.setup()
        let helper = f.app + "/Contents/Library/Spotlight/Importer.mdimporter/Contents/Info.plist"
        try f.file(helper,["CFBundleIdentifier":"net.reader.Spotter"])
        let quick = f.app + "/Contents/Library/QuickLook/Generator.qlgenerator/Contents/Info.plist"
        try f.file(quick,["CFBundleIdentifier":"net.reader.Quick"])
        let prefs = home + "/Library/Preferences/net.reader.Spotter.plist"
        let scripts = home + "/Library/Application Scripts/net.reader.Quick"
        try f.file(prefs)
        try f.dir(scripts)
        let byName = home + "/Library/Application Support/fOxTrOt"
        try f.dir(byName)
        try f.dir(byName + "Pro")
        try f.dir(byName + "-")
        let report = f.engine.preview(f.app)
        for p in [prefs,scripts] {
            let item = try #require(report.items.first { $0.path == p })
            #expect(item.reason.contains("Yardımcı") && report.recommended.contains(item.id))
        }
        let name = try #require(report.items.first { $0.path == byName })
        #expect(name.grade == .orange && name.canChoose && !report.recommended.contains(name.id))
        #expect(!report.items.contains { $0.path == byName + "Pro" || $0.path == byName + "-" })
        var owner = try #require(report.owner)
        owner.team = "AB12CD34EF"
        let group = home + "/Library/Group Containers/AB12CD34EF.unrelated"
        #expect(owner.match(group)?.grade == .orange)
        #expect(owner.match(group.replacingOccurrences(of:"AB12CD34EF.",with:"AB12CD34EF2.")) == nil)
        owner.groups.insert(group.leaf)
        #expect(owner.match(group)?.grade == .target)
        var second = owner
        second.path = "/Applications/Second.app"
        #expect(Index(owners:[owner,second]).shared(group.leaf,target:owner))
    }
    @Test func onlyOwnedReportFiles() throws {
        let f = try Fixture()
        try f.setup()
        let mine = recent + "/org.garden.foxtrot.sfl3"
        let sub = recent + "/org.garden.Foxtrot.Tool.sfl2"
        let legacy = recent + "/org.garden.Foxtrot.sfl"
        let plist = crash + "/Foxtrot_01234567-ABCD-1234-9876-ABCDEFABCDEF.plist"
        let diag = home + "/Library/Logs/DiagnosticReports/Foxtrot-2026-12-29-120000.ips"
        let other = [recent + "/org.garden.FoxtrotPro.sfl3",recent + "/org.garden.Foxtrot.sfl2.zip",
                     crash + "/FoxtrotPro_0123456789ABCDEF.plist",diag + ".txt",diag.stem + "-2.ips"]
        for p in [mine,sub,legacy,plist] + other { try f.file(p,["CFBundleIdentifier":"org.other.Drop"]) }
        try f.file(plist)
        try f.file(diag,["CFBundleIdentifier":"org.garden.Foxtrot"])
        let fakeDir = recent + "/org.garden.Foxtrot.sfl4"
        try f.dir(fakeDir)
        let report = f.engine.preview(f.app)
        let special = report.items.filter { $0.evidence != nil }
        #expect(Set(special.map(\.path)) == Set([mine,sub,legacy,plist,diag]))
        #expect(special.first { $0.path == plist }?.grade == .orange)
        #expect(!report.items.contains { $0.path == recent || $0.path == crash || other.contains($0.path) })
        var forged = try #require(special.first { $0.path == mine })
        forged.path = other[0]
        #expect(!f.disk.unchanged(forged,selected:f.app))
        forged.path = fakeDir
        #expect(!f.disk.unchanged(forged,selected:f.app))
        let result = f.engine.execute(report,ids:report.recommended.union(special.map(\.id)),mode:.erase) { _,_ in }
        #expect(!result.interrupted)
        #expect(special.allSatisfy { f.disk.missing($0.path) })
        #expect(other.allSatisfy(f.disk.safe))
        #expect(f.disk.safe(recent) && f.disk.safe(crash) && f.disk.safe(fakeDir))
    }
}

extension ScopeTests {
    @Test func recentRecordWithoutDirectoryListing() throws {
        let f = try Fixture()
        try f.setup()
        let path = recent + "/org.garden.foxtrot.sfl4"
        try f.file(path)
        try #require(chmod(f.disk.real(recent),0o311) == 0)
        defer { chmod(f.disk.real(recent),0o700) }
        let report = f.engine.preview(f.app)
        let item = try #require(report.items.first { $0.path == path })
        let values = try URL(fileURLWithPath:f.disk.real(path)).resourceValues(forKeys:[.totalFileAllocatedSizeKey])
        #expect(item.canChoose && item.size == Int64(values.totalFileAllocatedSize ?? -1))
        #expect(report.notes.contains { $0.contains("doğrudan denetlendi") })
        #expect(f.disk.unchanged(item,selected:f.app))
        #expect(!f.disk.allows(path))
    }

    @Test func helperNameByItselfIsNotAnApplicationName() throws {
        let f = try Fixture()
        try f.setup()
        try f.file(f.app + "/Contents/Helpers/Updater.app/Contents/Info.plist",
                   ["CFBundleIdentifier":"net.example.updater","CFBundleExecutable":"Updater"])
        let other = "/Library/Application Support/Other/Product/Updater"
        try f.dir(other)
        let app = try #require(f.disk.bundle(f.app)?.owner)
        #expect(app.match(other) == nil)
        #expect(app.match("net.example.updater.plist")?.grade == .target)
    }

    @Test func realDocumentsAndLinkTargetsAreDifferent() throws {
        let f = try Fixture()
        try f.setup()
        let container = home + "/Library/Containers/org.garden.Foxtrot"
        let documents = container + "/Data/Documents"
        let outside = home + "/Documents/outside"
        try f.file(outside)
        try f.dir(documents)
        try FileManager.default.createSymbolicLink(atPath:f.disk.real(documents + "/alias"),withDestinationPath:f.disk.real(outside))
        let first = try #require(f.engine.preview(f.app).items.first { $0.path == container })
        #expect(first.documentWarning == nil)
        try f.file(documents + "/Nested/real")
        let report = f.engine.preview(f.app)
        let warned = try #require(report.items.first { $0.path == container })
        #expect(warned.documentCount == 1 && !report.recommended.contains(warned.id))
        #expect(!f.disk.remove(Request(change:.remove,item:first,mode:.erase,selected:f.app)).ok)
        #expect(f.disk.remove(Request(change:.remove,item:warned,mode:.erase,selected:f.app)).ok)
        #expect(f.disk.safe(outside))
    }
}

extension ScopeTests {
    @Test func installedBackgroundAppOutsideApplications() throws {
        let f = try Fixture()
        let path = home + "/.cache/tools/Writer.app"
        try f.file(path + "/Contents/Info.plist",["CFBundleIdentifier":"org.document.writer"])
        let background = Background(id:"2.org.document.writer",path:path,plist:nil)
        let ghost = Background(id:"2.org.removed.reader",path:home + "/.cache/Reader.app",plist:nil)
        let index = f.engine.index([],records:[background,ghost])
        #expect(index.identifiedOwner("org.document.writer"))
        #expect(!index.identifiedOwner("org.removed.reader"))
    }
}
