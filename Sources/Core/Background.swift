import Foundation

struct Background {
    let id: String
    let path: String
    let plist: String?
    var missingAtScan = false
}
final class BackgroundCache {
    private let lock = NSLock()
    private var stored: [Background]?

    var records: [Background]? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func loadOnce(_ fetch: () -> [Background]?) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        if stored == nil { stored = fetch() }
        return stored?.count
    }
}

extension Engine {
    func scanBackgroundOnRequest() -> Int? {
        backgroundCache.loadOnce {
            let out = runner.run("/usr/bin/sfltool",["dumpbtm"])
            guard out.ok, out.text.contains("UID"), !out.text.contains("authorization failed") else { return nil }
            return parseBTM(out.text).map { record in
                var entry = record
                entry.missingAtScan = disk.missing(entry.path)
                return entry
            }
        }
    }

    func cachedRecords(_ report:inout Report) -> [Background] {
        guard let entries = backgroundCache.records else {
            report.details.append("Arka plan kayıtları bu oturumda taranmadı.")
            return []
        }
        report.details.append("Arka plan kayıtları · Oturum önbelleği (\(entries.count))")
        return entries
    }
    func parseBTM(_ text: String) -> [Background] {
        var records = [Background](), current = [String:String](), home: String?
        func finish() {
            func path(_ raw: String?) -> String? {
                guard var p = raw else { return nil }
                if p.hasPrefix("file:") {
                    guard let url = URL(string:p), url.isFileURL, (url.host ?? "").isEmpty || url.host == "localhost" else { return nil }
                    p = url.path
                }
                if p.hasPrefix("/Users/"), let value = p.split(separator:"/").dropFirst().first, value.allSatisfy(\.isNumber) {
                    guard let uid = uid_t(value), let resolved = homeDirectory(uid) else { return nil }
                    p = resolved + p.dropFirst("/Users/".count + value.count)
                }
                if let home, p.hasPrefix("~/") { p = home + String(p.dropFirst()) }
                if p.hasSuffix("/") { p.removeLast() }
                return Shield.valid(p) ? p : nil
            }
            let url = path(current["url"])
            guard let id = current["identifier"], !Shield.blocked(id),
                  let target = path(current["executable path"]) ?? url, disk.allows(target) else { return }
            let plist = url?.hasSuffix(".plist") == true ? url : nil
            records.append(Background(id:id,path:target,plist:plist))
        }
        for raw in text.components(separatedBy:.newlines) {
            let line = raw.trimmingCharacters(in:.whitespaces)
            if let r = line.range(of:"UID ",options:.caseInsensitive), line.lowercased().contains("records") {
                finish(); current = [:]
                let uid = line[r.upperBound...].prefix { $0.isNumber }
                home = UInt32(uid).flatMap(homeDirectory)
            } else if line.hasPrefix("#") || line.hasPrefix("UUID:") && current["identifier"] != nil {
                finish(); current = [:]
            } else if let c = line.firstIndex(of:":") {
                current[line[..<c].lowercased()] = line[line.index(after:c)...].trimmingCharacters(in:.whitespaces)
            }
        }
        finish()
        return records
    }
}
