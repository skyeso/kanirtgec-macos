import Testing
import Foundation
@testable import Core

struct ShieldTests {
    @Test func testHome() {
        #expect(homeDirectory(501) == getpwuid(501).map { String(cString: $0.pointee.pw_dir) })
        #expect(homeDirectory(501) != "/Users/501")
    }
    @Test func testBlocked() {
        for path in ["DifferentialPrivacy","SESStorage","com.apple.Finder.plist","group.com.apple.Mail","Mail","../evil"] {
            #expect(!Shield.allows("/Library/" + path))
        }
        #expect(!Shield.allows("/usr/local/bin/a"))
        #expect(Shield.allows("/usr/local/bin/a",ownReceipt: true))
        #expect(!Shield.allows("/System/Applications/Notes.app"))
        let selected = "/Users/test/Desktop/Drop.app"
        #expect(Shield.allows(selected,selected: selected,home:"/Users/test"))
        #expect(!Shield.allows(selected + "/data",selected: selected,home:"/Users/test"))
    }
    @Test func testVendors() {
        let brave = Owner(path:"/Applications/Brave Browser.app",id:"com.brave.Browser",name:"Brave Browser")
        #expect(brave.matches("BraveSoftware"))
        var second = brave
        second.path = "/Applications/Brave Beta.app"
        let index = Index(owners:[brave,second])
        #expect(index.matches("BraveSoftware",except:brave.path).count == 1)
        #expect(Owner(path:"/Applications/Visual Studio Code.app",id:"com.microsoft.VSCode",name:"Visual Studio Code").matches("Code"))
    }
    @Test func testLink() throws {
        let root = URL(fileURLWithPath:"/private/tmp").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        try FileManager.default.createSymbolicLink(atPath:root.path+"/link",withDestinationPath:"/")
        #expect(!Disk(root:root.path).safe("/link/Applications"))
    }
}
