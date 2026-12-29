import Foundation

struct Receipt: Equatable {
    let id: String
    var files: Set<String>
    var dirs: Set<String>
    var apps: Set<String> {
        Set(files.union(dirs).compactMap { path in
            guard let r = (path + "/").range(of:".app/") else { return nil }
            return String((path + "/")[...r.lowerBound]) + "app"
        })
    }
    func layer(_ disk: Disk) -> Grade? {
        guard !files.isEmpty else { return nil }
        if files.allSatisfy(disk.missing) { return .red }
        if !apps.isEmpty && apps.allSatisfy(disk.missing) { return .orange }
        return nil
    }
    func belongs(_ owner: Owner) -> Bool {
        apps.contains(owner.path) || owner.allIDs.contains(id) || owner.allIDs.contains { id.hasPrefix($0 + ".") }
    }
    func item(_ grade: Grade) -> Item {
        let reason = grade == .red ? "Kayıtlı dosyaların hiçbiri yok" : grade == .orange ? "Uygulama eksik, paketin dosyaları var" : "Yükleyici kaydı"
        return Item(kind:.receipt,path:id,category:"Paket makbuzu",reason:reason + " · Yalnızca kaydı unut",grade:grade)
    }
}

extension Engine {
    func receipts(_ notes: inout [String]) -> [Receipt] {
        let pkg = "/usr/sbin/pkgutil"
        let ids = runner.run(pkg,["--pkgs"])
        guard ids.ok else { notes.append("Paket makbuzları okunamadı."); return [] }
        return ids.lines.compactMap { id in
            guard id.identifier, !Shield.blocked(id) else { return nil }
            let result = runner.run(pkg,["--pkg-info-plist",id])
            guard result.ok, let dict = try? PropertyListSerialization.propertyList(from:Data(result.text.utf8),format:nil) as? [String:Any],
                  let volume = dict["volume"] as? String, volume == "/",
                  let location = dict["install-location"] as? String else { notes.append("Makbuz okunamadı · " + id); return nil }
            let root = location.split(separator:"/").filter { $0 != "." }.joined(separator:"/")
            func manifest(_ flag: String) -> Set<String>? {
                let output = runner.run(pkg,[flag,"--files",id])
                guard output.ok else { return nil }
                var paths = Set<String>()
                for line in output.lines {
                    let p = "/" + [root,line].filter { !$0.isEmpty }.joined(separator:"/").split(separator:"/").filter { $0 != "." }.joined(separator:"/")
                    guard Shield.valid(p) else { return nil }
                    if p != "/" { paths.insert(p) }
                }
                return paths
            }
            guard let files = manifest("--only-files"), let dirs = manifest("--only-dirs") else {
                notes.append("Paket içeriği belirsiz · " + id); return nil
            }
            return Receipt(id:id,files:files,dirs:dirs)
        }
    }
}
