import Foundation
import Testing
@testable import Core

struct SessionTests {
    @Test func ordinaryActionsNeverRequestAuthorization() throws {
        let f = try Fixture()
        try f.setup()
        let engine = f.engine
        _ = engine.programs()
        _ = engine.hunt()
        _ = engine.hunt("fox")
        let report = engine.preview(f.app)
        let items = report.items.filter { $0.isBundle || $0.path == f.prefs }
        #expect(items.count == 2)
        for item in items {
            #expect(!f.disk.requiresElevation(item,mode:.trash))
            #expect(!f.disk.requiresElevation(item,mode:.erase))
        }
        let result = engine.execute(report,ids:Set(items.map(\.id)),mode:.trash) { _,_ in }
        #expect(!result.interrupted)
        #expect(!result.log.contains { $0.contains("Yönetici izni") })
        #expect(!f.fake.calls.contains { $0.0 == "sfltool" || $0.1.joined().contains("administrator privileges") })
    }

    @Test func oneManualReadPerSession() throws {
        let f = try Fixture()
        try f.setup()
        f.fake.background = Response(status:0,text:"Records for UID 501 : x\n#1:\nIdentifier: org.garden.Foxtrot\nURL: /Applications/Foxtrot.app\n#2:\nIdentifier: org.lost.Basil\nURL: /Applications/Basil.app")
        let engine = f.engine
        #expect(!engine.hunt().items.contains { $0.isGhost })
        #expect(!f.fake.calls.contains { $0.0 == "sfltool" })
        #expect(engine.scanBackgroundOnRequest() == 2)
        #expect(engine.scanBackgroundOnRequest() == 2)
        #expect(engine.hunt().items.contains { $0.isGhost && $0.path.hasSuffix("Basil.app") })
        let report = engine.preview(f.app)
        #expect(report.details.contains { $0.contains("Arka plan · org.garden.Foxtrot") })
        let result = engine.execute(report,ids:report.recommended,mode:.erase) { _,_ in }
        #expect(!result.interrupted)
        #expect(!engine.hunt().items.contains { $0.isGhost && $0.path == f.app })
        #expect(f.fake.calls.filter { $0.0 == "sfltool" }.map { $0.1 } == [["dumpbtm"]])
        #expect(f.engine.backgroundCache.records == nil)
    }

    @Test func canceledReadIsNeverRetriedAutomatically() throws {
        let f = try Fixture()
        let engine = f.engine
        f.fake.background = Response(status:1,text:"authorization failed")
        #expect(engine.scanBackgroundOnRequest() == nil)
        _ = engine.hunt()
        _ = engine.hunt("basil")
        #expect(f.fake.calls.filter { $0.0 == "sfltool" }.count == 1)
    }

    @Test func writableSystemLocationDoesNotImplyElevation() throws {
        let f = try Fixture()
        for path in ["/Library/Caches/org.example.app","/usr/local/bin/example"] {
            try f.file(path)
            let row = f.disk.examined(Item(kind:.file,path:path,category:"",reason:"",extra:"org.example.app"))
            #expect(row.mark != nil)
            #expect(!f.disk.requiresElevation(row,mode:.trash))
            #expect(!f.disk.requiresElevation(row,mode:.erase))
        }
        #expect(f.disk.requiresElevation(Item(kind:.agent,path:f.service,category:"",reason:""),mode:.trash))
        #expect(f.disk.requiresElevation(Item(kind:.receipt,path:"org.example.app",category:"",reason:""),mode:.trash))
    }
}
