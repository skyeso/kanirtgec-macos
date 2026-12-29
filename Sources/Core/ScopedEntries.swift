import Foundation

extension ReportFile {
    var ownerID:String {
        let key = id?.lowercased() ?? ""
        return source == .help && key.hasSuffix(".help") ? String(key.dropLast(5)) : key
    }

    static func entryRoots(_ home:String) -> [String:Source] {
        let base = home + "/Library/"
        return [base + "Caches":.cache, "/Library/Caches":.cache, base + "Application Support":.data,
                base + "HTTPStorages":.data, base + "WebKit":.data, base + "Logs":.data,
                base + "Saved Application State":.data]
    }

    static func entrySource(_ path:String, home:String) -> Source? {
        guard path.leaf.hasPrefix("com.apple."),path.leaf.identifier,
              !["com.apple.TCC","com.apple.sharedfilelist","com.apple.CrashReporter"].contains(path.leaf) else { return nil }
        return entryRoots(home)[path.parent]
    }

    static func parseEntry(_ path:String,home:String) -> Self? {
        let name = path.leaf, parent = path.parent
        guard Shield.valid(path), !Shield.blocked(name), !name.hasPrefix(".") else { return nil }
        let source:Source
        let id:String
        if let type = directories(home)[parent] {
            source = type
            switch type {
            case .help:
                let parts = name.split(separator:"*",omittingEmptySubsequences:false)
                guard parts.count == 1 || (parts.count == 2 && parts[1].wholeMatch(of:#/[0-9][a-zA-Z0-9.+_-]*/#) != nil) else { return nil }
                id = String(parts[0])
            case .recent:
                guard (name as NSString).pathExtension.lowercased().wholeMatch(of:#/sfl[0-9]*/#) != nil else { return nil }
                id = name.stem
            default: return nil
            }
        } else if let type = entrySource(parent,home:home) {
            source = type
            id = name
        } else { return nil }
        guard id.identifier,!id.hasSuffix("."),!Shield.blocked(id) else { return nil }
        return Self(source:source,name:name,id:id.lowercased())
    }

    func matchesSearch(_ q:String, owners:[Owner]) -> Bool {
        guard !q.isEmpty else { return true }
        return ownerID.folded == q || id?.folded == q || ownerID.folded.split(separator:".").last.map(String.init) == q ||
            owners.contains { $0.exactNames.contains(where:{ $0.folded == q }) }
    }
}

extension Disk {
    func scopedEntries(owners:[Owner], query:String?, notes:inout [String]) -> [(String,ReportFile)] {
        var roots = ReportFile.directories(home).filter { $0.value != .crash }
        let mounts = mountedPaths()
        func accessible(_ path:String) -> Bool {
            !mounts.contains(where:{ $0 != "/" && real(path).inside($0) }) && safe(path)
        }
        for base in ReportFile.entryRoots(home).keys where accessible(base) {
            for p in list(base) ?? [] {
                guard let type = ReportFile.entrySource(p,home:home), accessible(p), directory(p) else { continue }
                roots[p] = type
            }
        }
        var found = [(String,ReportFile)]()
        for (dir,source) in roots where accessible(dir) {
            guard let parent = info(dir) else { continue }
            let paths:[String]
            if let listed = list(dir) {
                paths = listed
            } else if source == .recent {
                var ids = Set(owners.flatMap { $0.allIDs }.map { $0.lowercased() })
                if let q = query,q.identifier { ids.insert(q) }
                paths = ids.filter { $0.identifier && !Shield.blocked($0) }.flatMap { id in
                    ["sfl","sfl2","sfl3","sfl4"].map { dir + "/" + id + "." + $0 }
                }
                notes.append("Son belgeler dizini listelenemedi. Bilinen paket kimlikleri doğrudan denetlendi.")
            } else {
                if source == .help { notes.append("Yardım önbelleği okunamadı · " + dir) }
                continue
            }
            for path in paths {
                guard let entry = ReportFile.parseEntry(path,home:home),
                      accessible(path),info(path)?.st_dev == parent.st_dev,entry.valid(path,on:self) else { continue }
                found.append((path,entry))
            }
        }
        return found
    }
}
