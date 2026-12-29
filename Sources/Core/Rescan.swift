import Foundation

extension Engine {
    func clearDomain(_ item:Item,owner:Owner?,index:Index,journal:Journal) {
        let p = item.path, prefs = disk.home + "/Library/Preferences"
        guard p.hasSuffix(".plist"),disk.missing(p),p.parent == prefs || p.parent == prefs + "/ByHost" else { return }
        let host = p.parent != prefs
        var domain = p.leaf.stem
        if host {
            guard let last = domain.split(separator:".").last, UUID(uuidString:String(last)) != nil else { return }
            domain = domain.stem
        }
        guard domain.identifier, !Shield.blocked(domain), !index.shared(domain,target:owner),
              (owner == nil || owner?.reason(domain) != nil) else { return }
        let args = (host ? ["-currentHost"] : []) + ["delete",domain]
        let r = runner.run("/usr/bin/defaults",args)
        journal.note("Tercih alanını temizle · " + domain + (r.ok ? "" : " · kayıt yok veya temizlenemedi"))
    }
    func rescan(_ report:Report,batch:[Item],journal:Journal) {
        let chosen = Set(batch.map(\.id))
        func kept(_ item:Item) -> Bool {
            let reason: String
            if item.shared { reason = "Paylaşılan" }
            else if item.protected { reason = item.warnings.first ?? "Korumalı" }
            else if !chosen.contains(item.id) && report.items.contains(where:{ $0.id == item.id }) { reason = "Seçilmedi" }
            else { return false }
            journal.keep(item.path + " · " + reason)
            return true
        }
        if let query = report.query {
            let again = hunt(query)
            journal.summary.report = again
            for item in again.items where !kept(item) {
                journal.summary.left.append(item.path + " · " + item.reason)
            }
            return
        }
        guard let a = report.owner else { return }
        var seen = Set<String>()
        func left(_ path:String,_ reason:String) {
            if seen.insert(path).inserted { journal.summary.left.append(path + " · " + reason) }
        }
        var notes = [String]()
        let packages = receipts(&notes)
        let records = backgroundCache.records ?? []
        let remainingKeys = keys(a,index(records:records),notes:&notes)
        for item in report.items {
            let present: Bool
            switch item.kind {
            case .receipt: present = packages.contains { $0.id == item.path }
            case .key: present = remainingKeys.contains { $0.id == item.id }
            case .login: continue
            default: present = !disk.missing(item.path)
            }
            if present {
                if kept(item) { seen.insert(item.path) }
                else { left(item.path,item.warnings.first ?? "Kaldırılamadı veya yeniden oluştu") }
            }
        }
        for (_,p) in disk.candidates(notes:&notes) where a.reason(p) != nil { left(p,"Yeniden taramada bulundu") }
        for (path,_) in disk.reportFiles(a,notes:&notes) { left(path,"Yeniden taramada bulunan rapor veya son belgeler kaydı") }
        if records.contains(where: { $0.path.inside(a.path) || a.allIDs.contains($0.id) }) {
            journal.note("Arka plan kayıtları oturum önbelleğinde. Kaldırma sonrası durumları yeniden sorgulanmadı.")
        }
        for text in permissions(a) where !text.contains("kayıt yok") {
            if text.hasSuffix("· bilinmiyor") { journal.note(text) }
            else { left(text,"İzin denetimi") }
        }
        for text in notes { journal.note(text) }
    }
}
