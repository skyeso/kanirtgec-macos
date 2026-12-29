import Foundation
import Testing
@testable import Core

struct AppleEntryTests {
    let caches = "/Users/test/Library/Caches"
    var root:String { caches + "/com.apple.helpd/Generated" }
    var target:String { root + "/org.garden.Foxtrot.help*1.7.20" }

    @Test(arguments:[Mode.trash,Mode.erase])
    func exactEntryOnly(_ mode:Mode) throws {
        let f = try Fixture()
        try f.setup()
        try f.file(target + "/en.cshelpindex")
        let sibling = root + "/org.garden.FoxtrotPro.help*1.7.20"
        let others = [sibling, root + "/org.garden.Foxtrot.other*1",root + "/com.apple.Foxtrot.help*1"]
        for path in others { try f.file(path + "/keep") }
        let report = f.engine.preview(f.app)
        let rows = report.items.filter { $0.path.inside(root) }
        #expect(rows.map(\.path) == [target])
        let item = try #require(rows.first)
        #expect(report.recommended.contains(item.id))
        #expect(!f.disk.allows(root))
        var forged = item
        for path in [root,root.parent,sibling,target + "/en.cshelpindex"] {
            forged.path = path
            #expect(!f.disk.unchanged(forged,selected:f.app))
        }
        let manual = f.engine.hunt("foxtrot")
        let live = try #require(manual.items.first { $0.path == target })
        #expect(live.shared && !live.canChoose)
        #expect(!f.engine.hunt().items.contains { $0.path == target })
        let result = f.engine.execute(report,ids:report.recommended,mode:mode) { _,_ in }
        #expect(!result.interrupted)
        #expect(f.disk.missing(target) && f.disk.directory(root))
        #expect(others.allSatisfy { f.disk.safe($0 + "/keep") })
    }

    @Test func orphanAndReinstalledOwner() throws {
        let f = try Fixture()
        try f.file(target + "/index")
        let sibling = root + "/org.pantry.Basil.help*2"
        try f.file(sibling + "/keep")
        let auto = f.engine.hunt()
        let item = try #require(auto.items.first { $0.path == target })
        #expect(item.grade == .orange && item.canChoose)
        let manual = f.engine.hunt("org.garden.Foxtrot")
        #expect(manual.items.map(\.path) == [target])
        try f.setup()
        _ = f.engine.execute(auto,ids:[item.id],mode:.erase) { _,_ in }
        #expect(f.disk.safe(target + "/index"))
        let another = try #require(auto.items.first { $0.path == sibling })
        _ = f.engine.execute(auto,ids:[another.id],mode:.erase) { _,_ in }
        #expect(f.disk.missing(sibling) && f.disk.safe(target))
    }

    @Test func cacheNamesLinksAndMounts() throws {
        let f = try Fixture()
        try f.setup()
        let direct = caches + "/com.apple.example/org.garden.Foxtrot"
        try f.file(direct + "/data")
        try f.file(target + "/index")
        try f.file("/Users/test/Desktop/keep")
        try FileManager.default.createSymbolicLink(atPath:f.disk.real(root + "/org.garden.Foxtrot*2"),withDestinationPath:f.disk.real("/Users/test/Desktop"))
        let report = f.engine.preview(f.app)
        #expect(report.items.contains { $0.path == direct })
        #expect(!report.items.contains { $0.path == root + "/org.garden.Foxtrot*2" })
        let item = try #require(report.items.first { $0.path == target })
        var disk = f.disk
        disk.mountedPaths = { [f.disk.real(target + "/mount")] }
        #expect(!disk.remove(Request(change:.remove,item:item,mode:.erase,selected:f.app)).ok)
        #expect(f.disk.safe(target) && f.disk.safe("/Users/test/Desktop/keep"))
    }

    @Test func sparseFileUsesAllocation() throws {
        let f = try Fixture()
        let path = caches + "/org.garden.Foxtrot"
        try f.dir(path)
        let url = URL(fileURLWithPath:f.disk.real(path + "/sparse"))
        try Data([1]).write(to:url)
        let h = try FileHandle(forWritingTo:url)
        try h.seek(toOffset:32 * 1024 * 1024)
        try h.write(contentsOf:Data([2]))
        try h.close()
        let values = try url.resourceValues(forKeys:[.totalFileAllocatedSizeKey,.fileSizeKey])
        let expected = try #require(values.totalFileAllocatedSize)
        #expect(expected < (values.fileSize ?? 0))
        #expect(f.disk.stamp(path)?.size == Int64(expected))
    }
}

extension AppleEntryTests {
    @Test func exactIdentifiersInOtherProtectedFolders() throws {
        let f = try Fixture()
        try f.setup()
        let parent = "/Users/test/Library/Application Support/com.apple.example"
        let child = parent + "/org.garden.Foxtrot.Tool"
        let similar = child + "box"
        try f.file(child + "/payload")
        try f.file(similar + "/keep")
        let preview = f.engine.preview(f.app)
        #expect(preview.items.filter { $0.path.inside(parent) }.map(\.path) == [child])
        #expect(!f.disk.allows(parent))
        #expect(f.engine.hunt("org.garden.foxtrot.tool").items.first { $0.path == child }?.shared == true)
    }
}
