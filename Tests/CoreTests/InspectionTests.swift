import Foundation
import Testing
@testable import Core

struct InspectionTests {
    let container = "/Users/test/Library/Containers/org.garden.Foxtrot.Tool"
    func sample(_ f:Fixture) throws {
        try f.setup()
        try f.file(f.app + "/Contents/Library/Spotlight/Index.mdimporter/Contents/Info.plist")
        try f.file(container + "/.com.apple.containermanagerd.metadata.plist")
        try f.dir(container + "/Data/Documents")
    }

    @Test func bundleResourcesAndContainer() throws {
        let f = try Fixture()
        try sample(f)
        let report = f.engine.preview(f.app)
        let app = try #require(report.items.first { $0.isBundle })
        let row = try #require(report.items.first { $0.path == container })
        #expect(app.size > 0 && report.recommended.contains(app.id))
        #expect(row.canChoose && !row.shared && !row.unverified)
        #expect(!Shield.allows("/Users/test/Library/Spotlight"))
        try f.file(container + "/Data/Documents/keep")
        let refreshed = f.engine.preview(f.app)
        let warned = try #require(refreshed.items.first { $0.path == container })
        #expect(warned.canChoose && !warned.protected && warned.documentCount == 1)
        #expect(!refreshed.recommended.contains(warned.id))
        #expect(warned.documentWarning?.contains("Data/Documents") == true)
        #expect(warned.size > row.size)
        #expect(!f.disk.unchanged(row,selected:f.app))
    }
    @Test(arguments:[Mode.trash,Mode.erase])
    func linksAreLeaves(_ mode:Mode) throws {
        let f = try Fixture()
        try sample(f)
        try f.file("/Users/test/Desktop/keep")
        let target = f.disk.real("/Users/test/Desktop")
        for name in ["Desktop","Downloads","Mail","com.apple.security.plist","Other.app"] {
            try FileManager.default.createSymbolicLink(atPath:f.disk.real(container + "/Data/" + name),withDestinationPath:target)
        }
        try FileManager.default.createSymbolicLink(atPath:f.disk.real(container + "/Data/broken"),withDestinationPath:f.disk.real("/missing"))
        let row = try #require(f.engine.preview(f.app).items.first { $0.path == container })
        #expect(row.canChoose && row.warnings.isEmpty)
        let outcome = f.disk.remove(Request(change:.remove,item:row,mode:mode,selected:f.app))
        #expect(outcome.ok)
        #expect(!f.disk.safe(container))
        #expect(f.disk.safe("/Users/test/Desktop/keep"))
        if mode == .trash {
            let link = f.disk.real(outcome.value + "/Data/Desktop")
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath:link) == target)
        }
    }
    @Test func shieldAppliesToRootOnly() throws {
        let f = try Fixture()
        try sample(f)
        try f.dir(container + "/Data/Library/DifferentialPrivacy")
        let row = try #require(f.engine.preview(f.app).items.first { $0.path == container })
        #expect(row.canChoose && !row.protected)
        #expect(f.disk.remove(Request(change:.remove,item:row,mode:.erase,selected:f.app)).ok)
        #expect(f.disk.missing(container))
        #expect(!f.disk.allows("/Users/test/Library/DifferentialPrivacy"))
    }
    @Test func unreadableFileOptIn() throws {
        let f = try Fixture()
        try sample(f)
        let marker = container + "/.com.apple.containermanagerd.metadata.plist"
        try f.file(f.app + "/Contents/private.dat")
        for path in [marker,f.app + "/Contents/private.dat"] {
            try #require(chmod(f.disk.real(path),0) == 0)
        }
        let report = f.engine.preview(f.app)
        for path in [container,f.app] {
            let row = try #require(report.items.first { $0.path == path })
            #expect(!row.shared && row.unverified && row.canChoose)
            #expect(!report.recommended.contains(row.id))
            #expect(row.warnings.first?.contains(path) == true)
            #expect(row.issues.first?.reason == "Okuma izni yok (13)")
        }
        let row = try #require(report.items.first { $0.path == container })
        #expect(row.warnings.first?.contains(marker) == true)
        let result = f.engine.execute(report,ids:Set(report.items.filter(\.canChoose).map(\.id)),mode:.trash) { _,_ in }
        #expect(!result.interrupted)
        #expect(!f.disk.safe(f.app))
        #expect(!f.disk.safe(container))
    }
    @Test func inaccessibleTreeCannotBypassShield() throws {
        let f = try Fixture()
        try sample(f)
        let folder = container + "/Data/Held"
        try f.dir(folder + "/SESStorage")
        try #require(chmod(f.disk.real(folder),0) == 0)
        defer { chmod(f.disk.real(folder),0o700) }
        let report = f.engine.preview(f.app)
        let row = try #require(report.items.first { $0.path == container })
        #expect(row.unverified && row.canChoose && !row.shared)
        #expect(!report.recommended.contains(row.id))
        #expect(row.warnings.first?.contains(folder) == true)
        let result = f.engine.execute(report,ids:report.recommended.union([row.id]),mode:.erase) { _,_ in }
        #expect(result.interrupted)
        #expect(!f.fake.calls.contains { ["tccutil","launchctl","lsregister"].contains($0.0) })
        #expect(f.disk.safe(f.app) && f.disk.safe(container))
    }
    @Test func volumeBoundaryAfterPreview() throws {
        let f = try Fixture()
        try sample(f)
        let nested = container + "/Data/Disk"
        try f.file(nested + "/keep")
        let before = try #require(f.engine.preview(f.app).items.first { $0.path == container })
        var disk = f.disk
        disk.mountedPaths = { [f.disk.real(nested)] }
        let mounted = disk.examined(before)
        #expect(!mounted.canChoose && !mounted.shared)
        #expect(mounted.issues.first?.kind == .mount)
        #expect(disk.inspect(nested + "/keep").issues.first?.kind == .mount)
        for mode in Mode.allCases {
            #expect(!disk.remove(Request(change:.remove,item:before,mode:mode,selected:f.app)).ok)
            #expect(disk.safe(nested + "/keep"))
        }
    }
    @Test func activePackageIsProtectedWithoutSharedLabel() throws {
        let f = try Fixture()
        try f.file("/opt/bin/tool")
        f.fake.packages = ["org.orchard.tools":["/opt/bin/tool"]]
        let row = try #require(f.engine.hunt("orchard").items.first)
        #expect(!row.shared && row.protected && !row.canChoose)
    }
}
