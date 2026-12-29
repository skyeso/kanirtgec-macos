import Foundation
import Darwin

public func homeDirectory(_ uid: uid_t) -> String? {
    var pw = passwd(), result: UnsafeMutablePointer<passwd>?
    var buf = [CChar](repeating: 0, count: 16384)
    return buf.withUnsafeMutableBufferPointer {
        guard getpwuid_r(uid, &pw, $0.baseAddress!, $0.count, &result) == 0, result != nil,
              let dir = pw.pw_dir else { return nil }
        return String(cString: dir)
    }
}

extension String {
    var leaf: String { (self as NSString).lastPathComponent }
    var parent: String { (self as NSString).deletingLastPathComponent }
    var stem: String { (self as NSString).deletingPathExtension }
    var folded: String { folding(options: [.caseInsensitive,.diacriticInsensitive,.widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased() }
    var key: String { folded.filter { $0.isLetter || $0.isNumber } }
    func inside(_ base: String) -> Bool { self == base || hasPrefix(base + "/") }
    var identifier: Bool {
        count < 256 && contains(".") && !contains("..") && !hasPrefix("-") &&
        first?.isLetter == true && allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }
}

struct Shield {
    static let folders = Set("""
    DifferentialPrivacy SESStorage CloudDocs CallHistoryDB CallHistoryTransactions Knowledge AddressBook Dock HomeKit Spotlight CoreData Metadata MobileSync FileProvider Biome CoreFollowUp CrashReporter FamilyCircle IdentityServices Intents Mail Messages PassKit Reminders Safari SiriTTS Suggestions SyncedPreferences Trial
    """.lowercased().split(separator: " ").map(String.init))
    static func blocked(_ value: String) -> Bool {
        let name = value.folded
        return name.contains("com.apple.") || name == "com.apple" || name == "group.com.apple" ||
            name.hasPrefix("apple.") || name.hasPrefix("com.apple-") || folders.contains(name) ||
            name.hasPrefix("com.skyeso.kanirtgec")
    }
    static func valid(_ path: String) -> Bool {
        path.first == "/" && !path.contains("//") && !path.contains("\0") &&
        !path.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }
    static let currentHome = homeDirectory(getuid()) ?? NSHomeDirectory()
    static func allows(_ path:String, selected:String? = nil, ownReceipt:Bool = false, home:String = currentHome) -> Bool {
        guard valid(path), path != "/", !path.hasSuffix("/") else { return false }
        let lower = path.folded
        if ["/library","/applications","/users","/private","/opt","/volumes","/usr/local","/private/var","/private/var/folders"].contains(lower) { return false }
        if ["/system","/bin","/sbin","/dev","/private/etc","/private/var/db","/library/apple","/cores","/etc"].contains(where: { lower.inside($0) }) { return false }
        if lower.hasPrefix("/volumes/") && lower.split(separator:"/").count == 2 { return false }
        if lower.inside("/usr") && !(ownReceipt && lower.hasPrefix("/usr/local/")) { return false }
        let base = home.folded
        let cloudRoots = ["/library/mobile documents","/icloud drive","/iclouddrive","/library/cloudstorage/icloud drive","/library/cloudstorage/iclouddrive"]
        if lower.inside(base + "/library/logs/diagnosticreports") || lower.inside("/library/logs/diagnosticreports") { return false }
        if cloudRoots.contains(where: { lower.inside(base + $0) || (base + $0).inside(lower) }) ||
            lower.hasPrefix(base + "/library/cloudstorage/icloud") { return false }
        let picked = selected == path && lower.hasSuffix(".app")
        if !picked && ["/documents","/desktop","/downloads"].contains(where:{ lower.inside(base + $0) }) { return false }
        for part in lower.split(separator: "/").map(String.init) {
            if blocked(part) || [".trash",".trashes"].contains(part) { return false }
        }
        return true
    }
}

struct Disk {
    let root: String
    let home: String
    var mountedPaths: () -> Set<String> = Disk.mounts
    init(root: String = "", home: String = homeDirectory(getuid()) ?? NSHomeDirectory()) {
        self.root = root
        self.home = home
    }
    func allows(_ path:String, selected:String? = nil, ownReceipt:Bool = false, evidence:ReportFile? = nil) -> Bool {
        if let evidence { return evidence.valid(path,on:self) }
        return Shield.allows(path,selected:selected,ownReceipt:ownReceipt,home:home)
    }
    func leafExists(_ path:String) -> Bool { safe(path.parent) && info(path) != nil }
    func real(_ path: String) -> String { root + path }
    func info(_ path: String) -> stat? {
        guard Shield.valid(path) else { return nil }
        var s = stat()
        return lstat(real(path), &s) == 0 ? s : nil
    }
    func safe(_ path: String) -> Bool {
        guard Shield.valid(path) else { return false }
        var prefix = root
        for part in path.split(separator: "/") {
            prefix += "/" + part
            var s = stat()
            guard lstat(prefix, &s) == 0, s.st_mode & S_IFMT != S_IFLNK else { return false }
        }
        return true
    }
    func directory(_ path: String) -> Bool { safe(path) && (info(path)?.st_mode ?? 0) & S_IFMT == S_IFDIR }
    func list(_ path: String) -> [String]? {
        guard safe(path) else { return nil }
        return try? FileManager.default.contentsOfDirectory(atPath: real(path)).map { path + "/" + $0 }
    }
    func data(_ path: String) -> Data? {
        guard safe(path) else { return nil }
        return try? Data(contentsOf: URL(fileURLWithPath: real(path)))
    }
    func plist(_ path: String) -> [String:Any]? {
        guard let bytes = data(path) else { return nil }
        return try? PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String:Any]
    }
}
