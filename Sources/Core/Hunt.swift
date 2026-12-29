import Foundation

extension Engine {
    func hunt(_ query: String = "", progress: (String)->Void = { _ in }) -> Report {
        var report = Report()
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines).folded
        let manual = !q.isEmpty
        report.query = q
        report.title = manual ? "Elle arama · " + query : "Eski Kalıntı Avcısı"
        if manual && q.count < 3 { report.notes = ["En az üç karakter girin."]; return report }
        progress("Yüklü uygulamalar ve yardımcılar dizinleniyor…")
        let records = cachedRecords(&report)
        let index = index(records:records)
        if !runner.run("/bin/ps",["-p",String(getpid()),"-o","pid="]).ok {
            report.notes.append("Çalışan işlemlerin listesi okunamadı.")
        }
        report.details.append("\(index.owners.count) uygulama, paket ve işlem koruma dizininde.")
        progress("Paket makbuzları karşılaştırılıyor…")
        let packages = receipts(&report.notes)
        report.receipts = packages
        var protected = Set<String>()
        for package in packages {
            for path in package.files {
                var current = path
                while current.count > 1 && protected.insert(current).inserted { current = current.parent }
            }
            let matched = !index.matches(package.id).isEmpty || package.apps.contains { index.uses($0) }
            if manual {
                if package.id.folded.contains(q) || package.apps.contains(where: { $0.leaf.folded.contains(q) }) {
                    var item = package.item(.manual)
                    item.shared = index.identifiedOwner(package.id) || package.apps.contains { index.uses($0) }
                    if !item.shared && (matched || package.layer(disk) == nil) {
                        item.lock("Paketin sahipsiz olduğu doğrulanmadı")
                    }
                    report.items.append(item)
                }
            } else if !matched, let grade = package.layer(disk) {
                report.items.append(package.item(grade))
            }
        }
        progress("Kitaplıklar ve açılış servisleri denetleniyor…")
        let files = disk.candidates(manual:manual,notes:&report.notes)
        let agents = files.filter { $0.0.kind == .agent }
        func shared(_ path: String) -> Bool {
            if protected.contains(path) || index.uses(path) || !index.matches(path.leaf).isEmpty { return true }
            if let root = files.first(where:{ $0.1 == path })?.0.path, path.parent != root && !index.matches(path.parent.leaf).isEmpty { return true }
            return false
        }
        let dns = #/^(com|org|io|net|app|dev|co|me|ai|xyz|de|fr|uk|us|cn|ru|br|eu|info|tv|cc|ch|it|jp|at|se|no|au|ca|nl|tech|software|cloud|pro|one|is|im|fm|gg|sh|to|moe|biz|edu|in|site|tools|design|studio|systems|tr)\.[a-z0-9_-]+\.[a-z0-9_.-]+$/#
        for (path,proof) in disk.scopedEntries(owners:index.owners,query:q,notes:&report.notes) {
            let owners = index.owners.filter { proof.belongs(to:$0) }
            let used = !owners.isEmpty || index.uses(path)
            guard proof.matchesSearch(q,owners:owners) else { continue }
            let recognized = proof.ownerID.wholeMatch(of:dns) != nil &&
                (proof.source != .data || disk.directory(path) || q == proof.ownerID)
            let plausible = recognized && !protected.contains(path) && index.matches(proof.ownerID).isEmpty
            if !manual && (used || !plausible) { continue }
            var row = disk.examined(Item(kind:.file,path:path,category:proof.category,reason:proof.reason,
                                        grade:manual ? .manual : .orange,shared:used,evidence:proof))
            if !used && !plausible { row.lock("Sahipsiz olduğu doğrulanamadı") }
            if !row.protected || manual { report.items.append(row) }
        }
        var listed = Set<String>()
        for (loc,path) in files {
            let name = path.leaf.folded
            var grade = Grade.manual, reason = "Ad eşleşmesi"
            if manual {
                guard name.contains(q) else { continue }
            } else if loc.kind == .agent {
                guard let service = disk.service(path), service.broken, disk.allows("/" + service.label),
                      index.matches(service.label).isEmpty, index.matches(service.target.leaf).isEmpty else { continue }
                grade = .red; reason = "KESİN BOZUK SERVİS · " + service.target
            } else {
                guard name.wholeMatch(of:dns) != nil, disk.directory(path) || name.hasSuffix(".plist") else { continue }
                grade = .orange; reason = "Yüklü sahibi bulunamadı"
            }
            if loc.kind == .agent && disk.service(path) == nil { continue }
            if listed.contains(path.parent) { continue }
            let used = shared(path)
            if !manual && used { continue }
            if grade == .red, let svc = disk.service(path), svc.target.hasPrefix("/"), !disk.allows(svc.target) { reason = "KESİN BOZUK SERVİS · Hedef bulunamadı" }
            let confirmed = used && (index.uses(path) || index.identifiedOwner(path.leaf) ||
                (path.parent != loc.path && index.identifiedOwner(path.parent.leaf)))
            var row = disk.examined(Item(kind:loc.kind,path:path,category:loc.category,reason:reason,grade:grade,shared:confirmed))
            if used && !confirmed { row.lock(protected.contains(path) ? "Paket makbuzunda kayıtlı" : "Olası sahip eşleşmesi") }
            if row.protected && !manual { continue }
            report.items.append(row)
            listed.insert(path)
        }
        if !manual && !records.isEmpty {
            progress("Önbellekteki arka plan kayıtları denetleniyor…")
            for b in records where b.missingAtScan && disk.missing(b.path) && index.matches(b.id).isEmpty && index.matches(b.path.leaf).isEmpty {
                let related = agents.first { _,p in
                    guard let svc = disk.service(p), svc.broken else { return false }
                    return p == b.plist || svc.label == b.id || svc.target == b.path
                }?.1
                if let p = related, !shared(p) {
                    if let i = report.items.firstIndex(where: { $0.path == p }) { report.items[i].reason += " · HAYALET BTM" }
                    else { report.items.append(disk.examined(Item(kind:.agent,path:p,category:"Arka plan",reason:"HAYALET BTM · " + b.path,grade:.red))) }
                } else if listed.insert(b.path).inserted {
                    report.items.append(Item(kind:.ghost,path:b.path,category:"Arka plan",reason:"HAYALET BTM · Ayarlardan denetleyin",grade:.red))
                }
            }
        }
        report.items.sort { ($0.grade == .red ? 0 : 1,$0.path) < ($1.grade == .red ? 0 : 1,$1.path) }
        return report
    }
}

public enum Kanirtgec {
    static let session = Engine()
    public static func scanBackgroundOnRequest() -> Int? { session.scanBackgroundOnRequest() }
    public static func hunt(_ term: String = "", progress: (String)->Void = { _ in }) -> Report { session.hunt(term,progress:progress) }
    public static func programs() -> [Program] { session.programs() }
    public static func bytes(_ path: String) -> Int64? { Disk().stamp(path,app:true)?.size }
}
