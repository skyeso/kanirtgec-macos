import Foundation

public enum Grade: String, Codable { case red = "Kesin", orange = "Şüpheli", manual = "Elle", target = "Uygulama" }
public enum Mode: String, CaseIterable, Codable { case trash = "Çöp Sepeti'ne Taşı", erase = "Kökten Sil" }
enum Kind: String, Codable { case file, bundle, agent, helper, receipt, receiptDir, ghost, key, login, process, permission }
public struct Item: Identifiable, Codable {
    var kind: Kind
    public var path: String
    public var category: String
    public var reason: String
    public var grade: Grade = .target
    public var shared = false
    var extra = ""
    var login: LoginEntry?
    var loginCount = 0
    var mark: Stamp?
    var needsTreeWriteAccess = false
    var evidence: ReportFile?
    public var documentCount: Int { mark?.documents ?? 0 }
    public var documentWarning: String? {
        documentCount > 0 ? "Dikkat! \(path)/Data/Documents içinde \(documentCount) gerçek dosya var. Bunlar da kaldırılacak." : nil
    }
    var issues = [InspectionIssue]()
    var isReceiptFile: Bool { !extra.isEmpty && [.file,.receiptDir].contains(kind) }
    public var incomplete: Bool { issues.contains { $0.incomplete } }
    mutating func lock(_ reason:String) {
        issues.append(InspectionIssue(kind:.shield,path:path,reason:reason))
    }
    public var warnings: [String] { (documentWarning.map { [$0] } ?? []) + issues.map(\.description) }
    public var unverified: Bool { issues.contains { !$0.blocks } }
    public var protected: Bool { issues.contains { $0.blocks } }
    public var selectableByDefault: Bool { canChoose && !unverified && !isKey && documentCount == 0 && grade != .orange }
    public var hasFileSize: Bool { mark != nil }
    public var size: Int64 { mark?.size ?? 0 }
    public var id: String {
        if let login { return "login:\(login.name.utf8.count):\(login.name):\(login.path)" }
        return kind.rawValue + ":" + path + (kind == .key ? extra : "")
    }
    public var title: String { path.hasPrefix("/") ? path.leaf : path }
    public var isKey: Bool { kind == .key }
    public var isBundle: Bool { kind == .bundle }
    public var isGhost: Bool { kind == .ghost }
    public var canChoose: Bool { !shared && !protected && ![.process,.ghost,.permission].contains(kind) }
}
public struct Program: Identifiable {
    public let path: String
    public var id: String { path }
    public let name: String
    public let bundleID: String
    public var size: Int64?
}
public struct Report {
    public var items = [Item]()
    public var notes = [String]()
    public var details = [String]()
    public var loginReadFailed = false
    public var title = ""
    public var path: String?
    var owner: Owner?
    var receipts = [Receipt]()
    public internal(set) var query: String?
    var processes = [String]()
    public init() {}
    public var recommended: Set<String> {
        Set(items.filter { $0.selectableByDefault && $0.grade == .target }.map(\.id))
    }
    public var text: String {
        var lines = [title] + details + notes
        for item in items {
            lines.append([item.grade.rawValue, item.category, item.path,
                          "\(item.size) bayt",
                          item.shared ? "Paylaşılan" : item.reason].joined(separator:"  ·  "))
            lines += item.warnings
        }
        return lines.joined(separator:"\n")
    }
}

struct Stamp: Codable, Equatable {
    var device: Int32
    var inode: UInt64
    var size: Int64 = 0
    var digest: UInt64 = 7
    var documents = 0
    var link = false
    mutating func record(_ s: stat, _ name: String, allocated:Int64) {
        for byte in name.utf8 { digest = (digest ^ UInt64(byte)) &* 1099511628211 }
        for value in [s.st_ino,UInt64(s.st_mode),UInt64(bitPattern:s.st_size),UInt64(bitPattern:Int64(s.st_mtimespec.tv_sec)),UInt64(s.st_mtimespec.tv_nsec)] {
            digest = (digest ^ value) &* 1099511628211
        }
        size += allocated
    }
}
extension Disk {
    func missing(_ path: String) -> Bool {
        guard Shield.valid(path), !path.contains("$"), !path.contains("~") else { return false }
        var part = ""
        for component in path.split(separator:"/") {
            part += "/" + component
            if let s = info(part) {
                if s.st_mode & S_IFMT == S_IFLNK { return false }
                if part.parent == "/Volumes", root.isEmpty, s.st_dev == info("/Volumes")?.st_dev { return false }
            } else { return errno == ENOENT && part != "/Volumes" && part.parent != "/Volumes" }
        }
        return false
    }
}
