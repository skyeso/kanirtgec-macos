import Foundation


extension Engine {
    func preview(_ path: String, progress: (String)->Void = { _ in }) -> Report {
        var out = Report()
        progress("Uygulama imzası ve gömülü bileşenler okunuyor…")
        guard path.lowercased().hasSuffix(".app"), disk.allows(path,selected:path), disk.safe(path) else {
            out.notes.append("Bu uygulama korumalı veya yol doğrulanamadı."); return out
        }
        guard let bundle = disk.bundle(path) else {
            let info = path + "/Contents/Info.plist"
            let fd = open(disk.real(info),O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK)
            if fd < 0 { out.notes.append(InspectionIssue.failure(.file,info,errno).description) }
            else { close(fd); out.notes.append(info + " · Geçerli paket kimliği okunamadı.") }
            return out
        }
        guard bundle.owner.id.identifier, !Shield.blocked(bundle.owner.id), !Shield.blocked(bundle.owner.name) else {
            out.notes.append("Paket kimliği geçersiz veya korumalı."); return out
        }
        var a = bundle.owner
        out.owner = a; out.path = path; out.title = a.name
        let unknown = "bilinmiyor"
        out.details = ["Paket kimliği · " + a.id, "Takım kimliği · " + (a.team.isEmpty ? unknown : a.team),
                       "Geliştirici · " + (a.developer.isEmpty ? unknown : a.developer),
                       "Uygulama grupları · " + (a.groups.isEmpty ? "saptanmadı" : a.groups.sorted().joined(separator:", "))]
        out.details += a.ids.sorted().map { "Yardımcı / uzantı · " + $0 }
        if bundle.systemExtension { out.notes.append("Sistem uzantısı var. Önce üreticinin kaldırma aracını kullanın.") }
        var removers = bundle.uninstallers
        for dir in [path.parent,"/Applications/Utilities","/Library/Application Support/" + a.name] {
            for file in disk.list(dir) ?? [] where disk.allows(file) && file.leaf.folded.contains("uninstall") && a.matches(file.leaf) { removers.append(file) }
        }
        if let tool = removers.first { out.notes.append("Üreticinin kaldırma aracı olabilir · " + tool) }
        progress("Ortak dosyalar ve paket makbuzları inceleniyor…")
        let records = cachedRecords(&out)
        var catalog = index(records:records)
        let packages = receipts(&out.notes)
        out.receipts = packages
        let mine = packages.filter { $0.belongs(a) }
        let receiptDirs = Set(mine.flatMap(\.dirs))
        let ownFiles = Set(mine.flatMap(\.files))
        if !ownFiles.isEmpty { catalog = Index(owners:catalog.owners.filter { !($0.path.hasPrefix("/usr/local/bin/") && ownFiles.contains($0.path)) }) }
        var otherFiles = Set<String>(), sharedReceipts = Set<String>()
        for r in packages {
            if !r.belongs(a) || r.apps.contains(where: { !$0.inside(path) && disk.safe($0) }) {
                otherFiles.formUnion(r.files)
                sharedReceipts.insert(r.id)
            }
        }
        let duplicate = catalog.owners.contains { $0.path != path && $0.allIDs.contains(a.id) }
        var included = Set<String>()
        func add(_ p: String, _ kind: Kind, _ category: String, _ reason: String, shared: Bool = false, extra: String = "", grade:Grade = .target, evidence:ReportFile? = nil) {
            guard disk.allows(p,selected:path,ownReceipt:!extra.isEmpty && [.file,.receiptDir].contains(kind),evidence:evidence),
                  (kind == .file ? disk.leafExists(p) : disk.safe(p)), !included.contains(p), !p.inside(path) || p == path else { return }
            var parent = p.parent
            while parent.count > 1 {
                if included.contains(parent) { return }
                parent = parent.parent
            }
            if kind != .bundle && p.lowercased().hasSuffix(".app") { return }
            if kind != .receiptDir && kind != .bundle && (receiptDirs.contains(p) || (disk.directory(p) && receiptDirs.contains(where:{ $0.inside(p) }))) { return }
            let used = catalog.uses(p,except:path) || otherFiles.contains(p) ||
                (disk.directory(p) && otherFiles.contains(where:{ $0.inside(p) }))
            let confirmed = shared && (evidence != nil || duplicate || sharedReceipts.contains(extra) ||
                catalog.identifiedOwner(p.leaf,except:path) || catalog.identifiedOwner(p.parent.leaf,except:path))
            var row = disk.examined(Item(kind:kind,path:p,category:category,reason:reason,grade:grade,shared:used || confirmed,extra:extra,evidence:evidence))
            if shared && !row.shared { row.lock("Başka bir uygulamayla olası eşleşme") }
            out.items.append(row)
            if kind != .receiptDir { included.insert(p) }
        }
        add(path,.bundle,"Uygulama","Seçilen uygulama paketi")
        if duplicate { out.notes.append("Aynı kimlikte başka uygulama var. Ortak izinler korunacak.") }
        progress("Servisler, tercihler ve kapsayıcılar taranıyor…")
        let candidates = disk.candidates(notes:&out.notes)
        var associated = Set<String>()
        for (loc,p) in candidates where loc.kind == .agent {
            guard let svc = disk.service(p) else { continue }
            let target = svc.target
            let direct = target.inside(path) || mine.contains(where: { $0.files.contains(p) })
            let match = a.match(svc.label) ?? a.match(p)
            guard direct || match != nil else { continue }
            let shared = duplicate || catalog.shared(svc.label,target:a) || catalog.uses(target,except:path)
            let grade:Grade = direct ? .target : match?.grade ?? .orange
            add(p,.agent,loc.category,"Servis · " + svc.label,shared:shared,grade:grade)
            if target.parent == "/Library/PrivilegedHelperTools" && !shared && grade == .target { associated.insert(target) }
        }
        for (loc,p) in candidates where loc.kind == .helper {
            if let id = disk.codeID(p), !a.allIDs.contains(id),
               associated.contains(p) || ownFiles.contains(p) || a.match(p)?.grade == .target {
                a.ids.insert(id)
                out.details.append("Yetkili yardımcı · " + id)
            }
        }
        out.owner = a
        for (loc,p) in candidates where loc.kind != .agent {
            let metadataID = ["Eklenti","Tercih paneli","Servis","Hızlı Bakış"].contains(loc.category) ? disk.metadata(p)?["CFBundleIdentifier"] as? String : nil
            if let id = metadataID, Shield.blocked(id) { continue }
            let proven = associated.contains(p) ? AppMatch("Servisin çalıştırdığı yardımcı") :
                (ownFiles.contains(p) ? AppMatch("Paket makbuzu") : nil)
            guard let match = proven ?? metadataID.flatMap({ a.match($0) }) ?? a.match(p) else { continue }
            let used = duplicate || catalog.shared(p.leaf,target:a) ||
                (p.parent != loc.path && !catalog.matches(p.parent.leaf,except:path).isEmpty)
            add(p,loc.kind,loc.category,match.reason,shared:used,grade:match.grade)
        }
        for (p,proof) in disk.reportFiles(a,notes:&out.notes) {
            let shared = catalog.owners.contains { $0.path != path && proof.belongs(to:$0) }
            add(p,.file,proof.category,proof.reason,shared:shared,grade:proof.grade,evidence:proof)
        }
        for r in mine {
            let shared = sharedReceipts.contains(r.id) || duplicate
            var item = r.item(.target)
            item.shared = shared
            out.items.append(item)
            let files = r.files.filter { !$0.inside(path) }
            for p in files.sorted() {
                let kind: Kind = ["/Library/LaunchAgents","/Library/LaunchDaemons",disk.home+"/Library/LaunchAgents"].contains(p.parent) ? .agent : p.parent == "/Library/PrivilegedHelperTools" ? .helper : .file
                if kind == .agent && disk.service(p) == nil { continue }
                if disk.directory(p) { continue }
                add(p,kind,"Paket dosyası",r.id,shared:shared || catalog.shared(p.leaf,target:a),extra:r.id)
            }
            for p in r.dirs.filter({ !$0.inside(path) && $0.split(separator:"/").count > 2 }).sorted() where disk.directory(p) {
                if ["/usr/local/bin","/usr/local/lib","/usr/local/share","/usr/local/etc","/Library/Application Support"].contains(p) { continue }
                add(p,.receiptDir,"Paket klasörü","Yalnızca boşsa · " + r.id,shared:shared || catalog.shared(p.leaf,target:a),extra:r.id)
            }
        }
        progress("Çalışan işlemler ve izinler okunuyor…")
        let helpers = out.items.filter { $0.kind == .helper && !$0.shared }.map(\.path)
        let running = processes().filter { $0.path.inside(path) || helpers.contains($0.path) }
        out.processes = running.map { String($0.pid) + "|" + $0.path }
        out.details += running.isEmpty ? ["Çalışan işlem yok"] : running.map { "İşlem · \($0.path.leaf) (\($0.pid))" }
        do { out.items += try loginRows(a,catalog) }
        catch {
            out.loginReadFailed = true
            out.notes.append("System Events oturum açma kayıtlarını okuyamadı · kod \((error as NSError).code)")
        }
        let bg = records.filter { $0.path.inside(path) || a.allIDs.contains($0.id) || associated.contains($0.path) }
        out.details += bg.map { "Arka plan · " + $0.id + " · " + $0.path }
        out.details += permissions(out.owner ?? a)
        out.items += keys(a,catalog,notes:&out.notes)
        out.items.sort { ($0.kind != .bundle ? 1 : 0,$0.category,$0.path) < ($1.kind != .bundle ? 1 : 0,$1.category,$1.path) }
        return out
    }
}
extension Kanirtgec {
    public static func preview(_ path:String, progress:(String)->Void = { _ in }) -> Report { session.preview(path,progress:progress) }
}
