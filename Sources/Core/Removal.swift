import Foundation
import Security
import LocalAuthentication

extension Engine {
    func execute(_ report:Report, ids:Set<String>, mode:Mode, confirmSize:([Item])->Bool = { _ in false }, emit:@escaping (Int,String)->Void) -> ResultSummary {
        let journal = Journal(disk,emit:emit)
        let batch = report.items.filter { ids.contains($0.id) && $0.canChoose }
        let owner = report.owner
        let selected = owner?.path
        func stop(_ reason:String) -> ResultSummary {
            journal.note(reason,failed:true)
            journal.summary.interrupted = true
            if journal.phase > 0 {
                journal.step(5,"İşlem sonrasında kalanlar taranıyor")
                rescan(report,batch:batch,journal:journal)
            }
            return journal.summary
        }
        guard !batch.isEmpty else { return stop("İşlem için öğe seçilmedi.") }
        if let a = owner {
            guard batch.contains(where:{ $0.kind == .bundle && $0.path == a.path && disk.unchanged($0,selected:selected,pending:true) }),
                  disk.bundle(a.path)?.owner.id == a.id else { return stop("Paket değişti veya korunuyor. Önizlemeyi yenileyin.") }
        }
        journal.note("\(mode.rawValue) · \(batch.count) öğe")
        let admin = Admin()
        let privileged = batch.filter { needsAdmin($0,mode:mode) }
        let adminIDs = Set(privileged.map(\.id))
        if !privileged.isEmpty {
            let plan = privileged.flatMap { item -> [Request] in
                let changes: [Change] = item.kind == .agent ? [.boot,.remove] : item.kind == .receipt ? [.forget] : [.remove]
                return ((item.incomplete ? [Change.validate] : []) + changes).map { Request(change:$0,item:item,mode:mode,selected:selected) }
            }
            journal.note("Yönetici izni bekleniyor…")
            guard admin.authorize(plan) else { return stop("Yönetici izni alınamadı. İşlem başlamadı.") }
        }
        defer { admin.finish() }
        var remeasured = batch
        for i in batch.indices where batch[i].incomplete {
            let item = batch[i]
            let request = Request(change:.validate,item:item,mode:mode,selected:selected)
            let outcome = adminIDs.contains(item.id) ? admin.run(request) : perform(request)
            guard outcome.ok else { return stop(outcome.value.isEmpty ? item.path + " · İçerik denetlenemedi" : outcome.value) }
            guard let measured = outcome.measured else { return stop("Boyut doğrulanamadı · " + item.path) }
            remeasured[i].mark = measured
            remeasured[i].issues.removeAll(where: \.incomplete)
            journal.note("İçerik yeniden doğrulandı · " + item.path + " · " + String(measured.size) + " bayt")
        }
        if batch.contains(where: \.incomplete) && !confirmSize(remeasured) { return stop("Güncel boyut onaylanmadı.") }
        var index = index(records:backgroundCache.records ?? [])
        var notes = [String]()
        let receipts = receipts(&notes)
        guard notes.isEmpty, Set(receipts.map(\.id)) == Set(report.receipts.map(\.id)),
              receipts.allSatisfy({ report.receipts.contains($0) }) else { return stop("Makbuzlar değişti veya okunamadı. Yeniden tarayın.") }
        if let owner {
            let ownFiles = Set(receipts.filter { $0.belongs(owner) }.flatMap(\.files))
            index = Index(owners:index.owners.filter { !($0.path.hasPrefix("/usr/local/bin/") && ownFiles.contains($0.path)) })
        }
        let duplicate = owner.map { a in index.owners.contains { $0.path != a.path && $0.allIDs.contains(a.id) } } ?? false
        let others = receipts.filter { r in !(owner.map { r.belongs($0) } ?? false) || r.apps.contains { app in !app.inside(selected ?? "") && disk.safe(app) } }
        var protected = Set<String>()
        for r in others {
            for path in r.files {
                var p = path
                while p.count > 1 && protected.insert(p).inserted { p = p.parent }
            }
        }
        func allowed(_ item: Item) -> Bool {
            let p = item.path
            guard !item.shared,!protected.contains(p),!index.uses(p,except:selected) else { return false }
            if let proof = item.evidence {
                guard item.kind == .file, !index.owners.contains(where:{ $0.path != selected && proof.belongs(to:$0) }) else { return false }
                if let owner {
                    guard proof.belongs(to:owner) else { return false }
                } else {
                    guard report.query != nil, proof.source != .crash, !proof.ownerID.isEmpty,
                          index.matches(proof.ownerID).isEmpty else { return false }
                }
                return disk.unchanged(item,selected:selected,pending:adminIDs.contains(item.id))
            }
            guard !Shield.blocked(p) else { return false }
            if item.kind == .bundle { return selected == p && disk.unchanged(item,selected:selected,pending:adminIDs.contains(item.id)) }
            guard !duplicate, !index.shared(p.leaf,target:owner) else { return false }
            if item.kind == .receipt {
                guard let r = receipts.first(where:{ $0.id == p }) else { return false }
                if let a = owner { return r.belongs(a) && !others.contains(r) }
                return r.layer(disk) != nil
            }
            if item.kind == .key { return owner != nil }
            if item.grade == .red && item.kind == .agent && disk.service(p)?.broken != true { return false }
            return disk.unchanged(item,selected:selected,pending:adminIDs.contains(item.id))
        }
        func act(_ change:Change,_ item:Item) -> Outcome {
            guard allowed(item) else {
                journal.note(item.path + " · değişti, paylaşılıyor, dolu veya korunuyor",failed:true)
                return .failed
            }
            let req = Request(change:change,item:item,mode:mode,selected:selected)
            let result = adminIDs.contains(item.id) ? admin.run(req) : perform(req)
            let verb = change == .boot ? "Servisi durdur" : change == .forget ? "Makbuzu unut" : mode.rawValue
            let why = result.value.isEmpty ? (result.ok ? "" : " · yetki veya erişim hatası") : " · " + result.value
            journal.note(verb + " · " + item.path + why,failed:!result.ok)
            return result
        }

        journal.step(1,"Uygulama ve arka plan servisleri kapatılıyor")
        let helpers = batch.filter { $0.kind == .helper && allowed($0) }.map(\.path)
        func targets() -> [(pid:Int32,path:String)] {
            processes().filter { proc in
                proc.pid > 1 && proc.pid != getpid() && (owner.map { proc.path.inside($0.path) } == true || helpers.contains(proc.path))
            }
        }
        for proc in targets() {
            guard report.processes.contains(String(proc.pid) + "|" + proc.path) else { continue }
            guard targets().contains(where:{ $0.pid == proc.pid && $0.path == proc.path }) else { continue }
            let ok = runner.run("/bin/kill",["-TERM",String(proc.pid)]).ok
            journal.note("Kapat · " + proc.path,failed:!ok)
        }
        for item in batch where item.kind == .agent {
            _ = act(.boot,item)
            _ = act(.remove,item)
        }
        for item in batch where item.kind == .helper { _ = act(.remove,item) }
        if disk.root.isEmpty {
            for _ in 0..<12 {
                if targets().isEmpty { break }
                Thread.sleep(forTimeInterval:0.25)
            }
        }
        guard targets().isEmpty else { return stop("Kapanmayan işlem var. Uygulamayı kapatıp yeniden tarayın.") }
        if let a = owner {
            guard let app = batch.first(where:{ $0.kind == .bundle }),allowed(app) else { return stop("Paket artık doğrulanamıyor.") }
            removeLogins(a,index:index,preview:report.items,batch:batch,journal:journal)
        }
        journal.step(2,"Gizlilik izinleri sıfırlanıyor")
        if let a = owner {
            guard let app = batch.first(where:{ $0.kind == .bundle }),allowed(app),
                  let checked = disk.bundle(a.path)?.owner, checked.id == a.id,
                  checked.resetIDs == a.resetIDs else { return stop("Paket artık doğrulanamıyor.") }
            for id in a.resetIDs {
                guard !index.owners.contains(where:{ $0.path != selected && $0.allIDs.contains(id) }) else {
                    journal.keep("Paylaşılan izin · " + id)
                    continue
                }
                for (service,label) in [("All","Tümü"),("Accessibility","Erişilebilirlik"),("ListenEvent","Giriş İzleme")] {
                    guard disk.safe(a.path), disk.metadata(a.path)?["CFBundleIdentifier"] as? String == a.id else { return stop("Paket artık doğrulanamıyor.") }
                    let r = runner.run("/usr/bin/tccutil",["reset",service,id])
                    if !r.ok { journal.summary.failedServices.insert(service) }
                    journal.note("İzinleri sıfırla · " + label + " · " + id + (r.ok ? "" : " · kod " + String(r.status)),failed:!r.ok)
                }
            }
        }
        journal.step(3,"Seçilen dosyalar ve makbuzlar işleniyor")
        var trash: String?, removed = false
        if let app = batch.first(where:{ $0.kind == .bundle }) {
            let result = act(.remove,app)
            guard result.ok else { return stop("Uygulama paketi kaldırılamadı. Veri dosyaları korundu.") }
            removed = true
            if mode == .trash && !result.value.isEmpty { trash = result.value }
        }
        for item in batch where item.kind == .file {
            let result = act(.remove,item)
            if result.ok { clearDomain(item,owner:owner,index:index,journal:journal) }
        }
        for dir in batch.filter({ $0.kind == .receiptDir }).sorted(by:{ $0.path.count > $1.path.count }) { _ = act(.remove,dir) }
        for item in batch where item.kind == .receipt { _ = act(.forget,item) }
        for item in batch where item.kind == .key && allowed(item) {
            guard disk.root.isEmpty,let data = Data(base64Encoded:item.extra) else { continue }
            let auth = LAContext()
            auth.interactionNotAllowed = true
            let result = SecItemDelete([kSecValuePersistentRef:data,kSecUseAuthenticationContext:auth] as CFDictionary)
            journal.note("Anahtar zincirinden kalıcı sil · " + item.path,failed:result != errSecSuccess)
        }
        journal.step(4,"Uygulama kaydı kaldırılıyor")
        if removed, let path = selected {
            for p in [path,trash].compactMap({ $0 }) {
                let binary = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
                let r = runner.run(binary,["-u",p])
                let status = r.ok ? "" : " · işlem kodu " + String(r.status)
                journal.note("Uygulama kaydını kaldır · " + p + status,failed:!r.ok && p == path)
            }
        }
        admin.finish()
        journal.step(5,"Kalan öğeler yeniden taranıyor")
        rescan(report,batch:batch,journal:journal)
        journal.note("Yeniden tarama tamamlandı")
        return journal.summary
    }
}
extension Kanirtgec {
    public static func remove(_ report:Report, ids:Set<String>, mode:Mode, confirmSize:([Item])->Bool = { _ in false }, progress:@escaping (Int,String)->Void) -> ResultSummary {
        session.execute(report,ids:ids,mode:mode,confirmSize:confirmSize,emit:progress)
    }
}
