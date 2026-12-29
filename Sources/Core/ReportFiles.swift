import Foundation

struct ReportFile: Codable {
    enum Source: String, Codable { case recent, crash, help, cache, data }
    let source: Source
    let name: String
    let id: String?
    var fileOnly: Bool { source == .recent || source == .crash }
    var category: String {
        switch source {
        case .recent: return "Son belgeler"
        case .crash: return "Çökme raporu"
        case .help: return "Yardım önbelleği"
        case .cache: return "Uygulama önbelleği"
        case .data: return "Uygulama verisi"
        }
    }
    var reason: String { id.map { "Paket kimliği · " + $0 } ?? "Rapor adı · " + name }
    var grade: Grade { id == nil ? .orange : .target }

    static func directories(_ home:String) -> [String:Source] {
        var paths = [String:Source]()
        for base in [home + "/Library","/Library"] {
            for dir in ["Logs/DiagnosticReports","Logs/DiagnosticReports/Retired","Logs/CrashReporter",
                        "Application Support/CrashReporter","Application Support/com.apple.CrashReporter"] {
                paths[base + "/" + dir] = .crash
            }
        }
        paths[home + "/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments"] = .recent
        paths[home + "/Library/Caches/com.apple.helpd/Generated"] = .help
        paths["/Library/Caches/com.apple.helpd/Generated"] = .help
        return paths
    }

    func belongs(to a:Owner) -> Bool {
        if let id {
            if source == .help && a.helpIDs.contains(id.lowercased()) { return true }
            return a.allIDs.contains { $0.lowercased() == id.lowercased() || $0.lowercased() == ownerID }
        }
        return a.exactNames.contains(name.lowercased())
    }
    func valid(_ path:String,on disk:Disk) -> Bool {
        guard Shield.valid(path),!Shield.blocked(path.leaf),!name.isEmpty,!Shield.blocked(name),
              disk.safe(path), let s = disk.info(path), s.st_mode & S_IFMT == S_IFREG ||
                (!fileOnly && s.st_mode & S_IFMT == S_IFDIR) else { return false }
        if source != .crash {
            guard let parsed = Self.parseEntry(path,home:disk.home) else { return false }
            return parsed.source == source && parsed.id == id && parsed.name == name
        }
        guard Self.directories(disk.home)[path.parent] == .crash else { return false }
        if let id, !id.identifier || Shield.blocked(id) { return false }
        return Self.matchesCrash(path,name:name) && disk.crashIdentifier(path)?.lowercased() == id?.lowercased()
    }
    static func matchesCrash(_ path:String, name:String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        let base = path.leaf.stem.lowercased(), prefix = name.lowercased()
        guard !prefix.isEmpty,base.hasPrefix(prefix) else { return false }
        let suffix = String(base.dropFirst(prefix.count))
        if ext == "plist" {
            return path.parent.leaf.lowercased().hasSuffix("crashreporter") &&
                suffix.wholeMatch(of:#/[_-][a-f0-9-]{8,}/#) != nil
        }
        guard ["crash","ips","hang","spin","diag","panic"].contains(ext) else { return false }
        return suffix.isEmpty || suffix.wholeMatch(of:#/[-_ ]\d{4}[-_]?[0-9]{2}[-_]?[0-9]{2}.*/#) != nil
    }
}

extension Disk {
    func crashIdentifier(_ path:String) -> String? {
        let fd = open(real(path),O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var bytes = [UInt8](repeating:0,count:16384)
        let count = read(fd,&bytes,bytes.count)
        guard count > 0 else { return nil }
        let data = Data(bytes.prefix(count))
        if let plist = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any] {
            return (plist["CFBundleIdentifier"] ?? plist["BundleIdentifier"] ?? plist["bundleID"]) as? String
        }
        let head = String(decoding:data,as:UTF8.self)
        if let line = head.split(whereSeparator:\.isNewline).first,
           let json = try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any],
           let id = (json["bundleID"] ?? json["bundleIdentifier"]) as? String { return id }
        for line in head.split(whereSeparator:\.isNewline) where line.hasPrefix("Identifier:") {
            return line.dropFirst("Identifier:".count).trimmingCharacters(in:.whitespaces)
        }
        return nil
    }

    func reportFiles(_ a:Owner, notes:inout [String]) -> [(String,ReportFile)] {
        var found = scopedEntries(owners:[a],query:nil,notes:&notes).filter { $0.1.belongs(to:a) }
        let mounts = mountedPaths()
        for (dir,source) in ReportFile.directories(home) where source == .crash {
            guard !mounts.contains(where:{ $0 != "/" && real(dir).inside($0) }) else { continue }
            guard let paths = list(dir) else {
                if !missing(dir) { notes.append("Dizin okunamadı · " + dir) }
                continue
            }
            let names = a.exactNames.union(a.allIDs).union(a.helperNames)
            for p in paths where !Shield.blocked(p.leaf) && safe(p) && !mounts.contains(real(p)) {
                guard let name = names.first(where:{ ReportFile.matchesCrash(p,name:$0) }),
                      let s = info(p),s.st_mode & S_IFMT == S_IFREG,s.st_dev == info(dir)?.st_dev else { continue }
                let report = ReportFile(source:.crash,name:name,id:crashIdentifier(p))
                if report.belongs(to:a) && report.valid(p,on:self) { found.append((p,report)) }
            }
        }
        return found
    }
}
