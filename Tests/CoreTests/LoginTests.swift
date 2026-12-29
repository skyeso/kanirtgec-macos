import Foundation
import Testing
@testable import Core

struct LoginTests {
    @Test @MainActor func passesNamesAndPathsAsData() throws {
        let mock = try #require(NSAppleScript(source:"""
        on manageentries(shouldRemove, wantedName, wantedPath)
            if not shouldRemove then return {}
            return {{wantedName, wantedPath}}
        end manageentries
        """))
        let entry = LoginEntry(name:"\"Deneme\" ・ Ç",path:"/Applications/A\nB's.app")
        let rows = try SystemRunner.runLoginScript(mock,removing:entry)
        #expect(rows == [entry])
        let empty = try SystemRunner.runLoginScript(mock,removing:nil)
        #expect(empty.isEmpty)
    }

    @Test func verifiesExactMatchesWhileBundleExists() throws {
        let f = try Fixture()
        try f.setup()
        let byPath = LoginEntry(name:"Başka ad",path:f.app)
        let byName = LoginEntry(name:"FOXtroT.app",path:"/Applications/Old/Foxtrot.app")
        let noPath = LoginEntry(name:"Foxtrot",path:"")
        let untouched = [LoginEntry(name:"Foxtrot",path:"/Applications/Unrelated.app"),
                         LoginEntry(name:"Foxtrot Pro",path:""),LoginEntry(name:"Foxtrot",path:"/System/Applications/Example.app")]
        f.fake.entries = untouched + [byPath,byName,noPath,byPath]
        let report = f.engine.preview(f.app)
        let rows = report.items.filter { $0.kind == .login }
        #expect(Set(rows.compactMap(\.login)) == [byPath,byName,noPath])
        #expect(rows.allSatisfy { report.recommended.contains($0.id) })
        var events = [String]()
        f.fake.check = { [unowned f] tool,args in
            if tool == "System Events" {
                #expect(f.disk.safe(f.app))
                events.append(args[0])
            }
            if tool == "tccutil" { #expect(events.last == "list" && f.fake.entries == untouched) }
        }
        let result = f.engine.execute(report,ids:report.recommended,mode:.trash) { _,_ in }
        #expect(events == ["list","delete","delete","delete","list"])
        #expect(result.log.contains { $0.contains("Yeniden listelendi") && $0.hasSuffix("0") })
        #expect(!result.loginFailed)
        #expect(result.failures.isEmpty)
        #expect(f.fake.entries == untouched)
    }

    @Test func failedVerificationAndDeniedAutomation() throws {
        for denied in [true,false] {
            let f = try Fixture()
            try f.setup()
            f.fake.loginDenied = denied
            f.fake.loginStuck = true
            f.fake.entries = [LoginEntry(name:"Foxtrot",path:f.app)]
            let report = f.engine.preview(f.app)
            #expect(report.loginReadFailed == denied)
            let result = f.engine.execute(report,ids:report.recommended,mode:.trash) { _,_ in }
            #expect(result.loginFailed)
            #expect(result.failures.contains { $0.contains(denied ? "-1743" : "kaydı duruyor") })
            #expect(!result.interrupted && !result.tccFailed)
        }
    }

    @Test func respectsPreviewSelectionAndAmbiguity() throws {
        let f = try Fixture()
        try f.setup()
        try f.file("/Applications/Other/Foxtrot.app/Contents/Info.plist",["CFBundleIdentifier":"net.second.Second"])
        let direct = LoginEntry(name:"Foxtrot",path:f.app)
        let ambiguous = LoginEntry(name:"Foxtrot",path:"")
        f.fake.entries = [direct,ambiguous]
        let report = f.engine.preview(f.app)
        let rows = report.items.filter { $0.kind == .login }
        #expect(rows.compactMap(\.login) == [direct])
        let row = try #require(rows.first)
        let late = LoginEntry(name:"Bar",path:f.app + "/Contents/Library/LoginItems/Bar.app")
        f.fake.entries.append(late)
        let result = f.engine.execute(report,ids:report.recommended.subtracting([row.id]),mode:.erase) { _,_ in }
        #expect(f.fake.entries == [direct,ambiguous,late])
        #expect(!f.fake.calls.contains { $0.0 == "System Events" && $0.1.first == "delete" })
        #expect(result.kept.contains { $0.contains("seçilmedi") })
        #expect(result.loginFailed && result.failures.contains { $0.contains(late.path) })
    }
}
