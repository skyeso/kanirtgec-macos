import Foundation
import Testing
@testable import Core

struct RemovalFixTests {
    @Test func repairsOldLogWithoutTruncating() throws {
        let f = try Fixture()
        try f.dir(f.disk.logPath.parent)
        let path = f.disk.real(f.disk.logPath)
        try Data("önceki kayıt\n".utf8).write(to:URL(fileURLWithPath:path))
        #expect(chmod(path,0o110) == 0)
        let journal = Journal(f.disk) { _,_ in }
        journal.note("yeni kayıt")
        #expect(journal.summary.failures.isEmpty)
        let info = try #require(f.disk.info(f.disk.logPath))
        #expect(info.st_mode & 0o777 == 0o600)
        let log = try String(contentsOfFile:path,encoding:.utf8)
        #expect(log.hasPrefix("önceki kayıt\n") && log.hasSuffix("yeni kayıt\n"))
    }

    @Test func rejectsLinkedLogs() throws {
        for symbolic in [true,false] {
            let f = try Fixture()
            try f.dir(f.disk.logPath.parent)
            try f.file("/protected")
            let destination = f.disk.real("/protected")
            let path = f.disk.real(f.disk.logPath)
            #expect(chmod(destination,0o400) == 0)
            if symbolic { try FileManager.default.createSymbolicLink(atPath:path,withDestinationPath:destination) }
            else { try FileManager.default.linkItem(atPath:destination,toPath:path) }
            let journal = Journal(f.disk) { _,_ in }
            #expect(journal.summary.failures.contains { $0.contains(f.disk.logPath) })
            let original = try #require(f.disk.info("/protected"))
            #expect(original.st_mode & 0o777 == 0o400)
        }
    }

    @Test func resetOnlyAppExtensionXPCAndLoginItem() throws {
        let f = try Fixture()
        try f.setup()
        try f.file(f.app + "/Contents/Info.plist",["CFBundleIdentifier":"org.garden.Foxtrot","SMPrivilegedExecutables":["org.garden.Daemon":"foo"]])
        for (file,suffix) in [("Resources/Text.bundle","resources"),("Resources/Extra.resources.bundle","Extra"),
                            ("PlugIns/Misc.plugin","Plugin"),("XPCServices/Helper.xpc","Worker"),
                            ("Library/LoginItems/Runner.app","Login"),("PlugIns/Fake.appex","Resources")] {
            try f.file(f.app + "/Contents/" + file + "/Contents/Info.plist",["CFBundleIdentifier":"org.garden." + suffix])
        }
        let report = f.engine.preview(f.app)
        #expect(!report.details.contains { $0.lowercased().hasSuffix(".resources") || $0.hasSuffix(".Extra") })
        _ = f.engine.execute(report,ids:report.recommended,mode:.trash) { _,_ in }
        let calls = f.fake.calls.filter { $0.0 == "tccutil" }.map { $0.1 }
        let expected = ["Foxtrot","Foxtrot.Tool","Login","Worker"].flatMap { name in
            ["All","Accessibility","ListenEvent"].map { ["reset",$0,"org.garden." + name] }
        }
        #expect(calls == expected)
    }

    @Test func sharedExtensionPermissionsAreKept() throws {
        let f = try Fixture()
        try f.setup()
        try f.file("/Applications/Unrelated.app/Contents/PlugIns/Same.appex/Contents/Info.plist",
                   ["CFBundleIdentifier":"org.garden.Foxtrot.Tool"])
        let report = f.engine.preview(f.app)
        let result = f.engine.execute(report,ids:report.recommended,mode:.erase) { _,_ in }
        #expect(result.noClassicLogin && !result.loginFailed && !result.tccFailed)
        #expect(result.kept.contains { $0.hasSuffix("org.garden.Foxtrot.Tool") })
        #expect(!f.fake.calls.contains { $0.0 == "tccutil" && $0.1.last == "org.garden.Foxtrot.Tool" })
    }

    @Test func distinguishesFailuresFromTrashAndSharedData() throws {
        for originalFails in [false,true] {
            let f = try Fixture()
            try f.setup()
            try f.file("/Applications/Other.app/Contents/Info.plist",["CFBundleIdentifier":"org.garden.Other"])
            let vendor = f.disk.home + "/Library/Application Support/Garden"
            try f.dir(vendor)
            let trash = f.disk.home + "/.Trash/Foxtrot.app"
            f.fake.failedRegistrations = originalFails ? [f.app,trash] : [trash]
            let report = f.engine.preview(f.app)
            let result = f.engine.execute(report,ids:report.recommended,mode:.trash) { _,_ in }
            #expect(result.failures.count == (originalFails ? 1 : 0))
            #expect(result.log.contains { $0.contains(trash) && $0.contains("işlem kodu 1") })
            #expect(result.kept.contains { $0.contains(vendor) && $0.contains("Paylaşılan") })
            #expect(!result.left.contains { $0.contains(vendor) || $0.contains(trash) })
            #expect(f.disk.safe(vendor))
        }
    }
}
