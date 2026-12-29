import Foundation
import Darwin

enum Change: String, Codable { case validate, boot, forget, remove }
struct Request: Codable {
    var change: Change
    var item: Item
    var mode: Mode
    var selected: String?
}
struct Outcome: Codable {
    var ok: Bool
    var value = ""
    var measured: Stamp?
    static let failed = Outcome(ok:false)
}
extension Disk {
    func requiresElevation(_ item:Item,mode:Mode) -> Bool {
        guard item.canChoose else { return false }
        if item.kind == .receipt || item.incomplete { return true }
        if item.kind == .agent && item.path.parent == "/Library/LaunchDaemons" { return true }
        guard let mark = item.mark, safe(item.path.parent), let s = info(item.path),
              s.st_ino == mark.inode, s.st_dev == mark.device else { return false }
        if mode == .erase && item.needsTreeWriteAccess { return true }
        let parent = real(item.path.parent)
        if let directory = info(item.path.parent), directory.st_mode & S_ISVTX != 0,
           directory.st_uid != getuid(), s.st_uid != getuid() { return true }
        if access(parent,W_OK | X_OK) == 0 { return false }
        if access(parent,_RMFILE_OK) == 0 && access(parent,X_OK) == 0 { return false }
        return faccessat(AT_FDCWD,real(item.path),_DELETE_OK,AT_SYMLINK_NOFOLLOW) != 0
    }

    func validationError(_ item:Item, selected:String?, pending:Bool = false) -> String? {
        let p = item.path
        guard item.canChoose, allows(p,selected:selected,ownReceipt:item.isReceiptFile,evidence:item.evidence), (item.mark?.link == true ? leafExists(p) : safe(p)) else {
            return p + " · Yol korunuyor veya artık erişilemiyor"
        }
        if item.kind == .bundle {
            guard selected == p, let id = metadata(p)?["CFBundleIdentifier"] as? String, !Shield.blocked(id) else { return p + " · Paket kimliği doğrulanamadı" }
        }
        if item.kind == .agent && service(p) == nil { return p + " · Servis doğrulanamadı" }
        if item.kind == .receiptDir && list(p)?.isEmpty != true { return p + " · Klasör boş değil veya okunamadı" }
        let fresh = inspect(p,shallow:item.kind == .receiptDir,app:item.isBundle,ownReceipt:item.isReceiptFile,evidence:item.evidence,prior:item.issues)
        for issue in fresh.issues {
            if issue.blocks || (issue.incomplete && !pending) || !item.issues.contains(issue) { return issue.description }
        }
        guard let stamp = item.mark, fresh.mark == stamp else { return p + " · Önizlemeden sonra değişti veya kimliği doğrulanamadı" }
        return nil
    }
    func unchanged(_ item:Item, selected:String?, pending:Bool = false) -> Bool {
        validationError(item,selected:selected,pending:pending) == nil
    }

    func remove(_ req: Request, admin: Bool = false, uid: uid_t = getuid()) -> Outcome {
        let item = req.item, p = item.path
        if let error = validationError(item,selected:req.selected) { return Outcome(ok:false,value:error) }
        guard let mark = item.mark else { return .failed }
        let parentFD = open(real(p.parent),O_DIRECTORY | O_SEARCH | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard parentFD >= 0 else { return Outcome(ok:false,value:"Üst klasör açılamadı (\(errno))") }
        defer { close(parentFD) }
        var s = stat()
        guard fstatat(parentFD,p.leaf,&s,AT_SYMLINK_NOFOLLOW) == 0, s.st_ino == mark.inode, s.st_dev == mark.device, (s.st_mode & S_IFMT == S_IFLNK) == mark.link else { return .failed }
        if item.evidence?.fileOnly == true && s.st_mode & S_IFMT != S_IFREG { return .failed }
        if req.mode == .erase {
            if item.evidence?.fileOnly == true || mark.link { return Outcome(ok:unlinkat(parentFD,p.leaf,0) == 0) }
            if item.kind == .receiptDir { return Outcome(ok:unlinkat(parentFD,p.leaf,AT_REMOVEDIR) == 0) }
            return Outcome(ok:erase(parentFD,p,s.st_dev,mountedPaths()))
        }
        if admin || !root.isEmpty || mark.link {
            let trash = home + "/.Trash"
            guard safe(trash), info(trash)?.st_uid == uid else { return Outcome(ok:false,value:"Çöp Sepeti erişilemiyor") }
            let dest = open(real(trash),O_DIRECTORY | O_RDONLY | O_NOFOLLOW_ANY)
            guard dest >= 0 else { return Outcome(ok:false,value:"Çöp Sepeti açılamadı (\(errno))") }
            defer { close(dest) }
            var name = p.leaf
            for _ in 0..<3 {
                if renameatx_np(parentFD,p.leaf,dest,name,UInt32(RENAME_EXCL)) == 0 {
                    return Outcome(ok:true,value:trash + "/" + name)
                }
                guard errno == EEXIST else { return Outcome(ok:false,value:"Taşınamadı (\(errno))") }
                name = UUID().uuidString + "-" + p.leaf
            }
            return .failed
        }
        do {
            var url: NSURL?
            try FileManager.default.trashItem(at:URL(fileURLWithPath:p),resultingItemURL:&url)
            return Outcome(ok:true,value:url?.path ?? "")
        } catch { return Outcome(ok:false,value:"Çöp Sepeti'ne taşınamadı (\((error as NSError).code))") }
    }

    private func erase(_ parent:Int32,_ path:String,_ device:dev_t,_ mounts:Set<String>) -> Bool {
        var s = stat()
        let name = path.leaf
        guard !mounts.contains(real(path)), fstatat(parent,name,&s,AT_SYMLINK_NOFOLLOW) == 0,
              s.st_dev == device else { return false }
        if s.st_mode & S_IFMT != S_IFDIR { return unlinkat(parent,name,0) == 0 }
        let fd = openat(parent,name,O_DIRECTORY | O_NOFOLLOW | O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var check = stat()
        guard fstat(fd,&check) == 0,check.st_dev == device,check.st_ino == s.st_ino,
              let entries = try? directoryEntries(fd) else { return false }
        for child in entries {
            if !erase(fd,path + "/" + child,device,mounts) { return false }
        }
        return unlinkat(parent,name,AT_REMOVEDIR) == 0
    }
}

extension Engine {
    func needsAdmin(_ item: Item, mode: Mode) -> Bool {
        disk.root.isEmpty && disk.requiresElevation(item,mode:mode)
    }
    func perform(_ req: Request, admin: Bool = false, uid: uid_t = getuid()) -> Outcome {
        let p = req.item.path
        guard !req.item.shared, req.item.canChoose else { return .failed }
        switch req.change {
        case .validate:
            if let error = disk.validationError(req.item,selected:req.selected) { return Outcome(ok:false,value:error) }
            let full = disk.inspect(p,shallow:req.item.kind == .receiptDir,app:req.item.isBundle,
                                    ownReceipt:req.item.isReceiptFile,evidence:req.item.evidence)
            guard full.complete, let measured = full.mark else {
                return Outcome(ok:false,value:full.issues.first?.description ?? "İçerik okunamadı")
            }
            return Outcome(ok:true,measured:measured)
        case .forget:
            guard req.item.kind == .receipt,p.identifier,!Shield.blocked(p) else { return .failed }
            return Outcome(ok:runner.run("/usr/sbin/pkgutil",["--forget",p]).ok)
        case .boot:
            guard req.item.kind == .agent, disk.unchanged(req.item,selected:nil) else { return .failed }
            let domain = p.parent == "/Library/LaunchDaemons" ? "system" : "gui/\(uid)"
            return Outcome(ok:runner.run("/bin/launchctl",["bootout",domain,p]).ok)
        case .remove:
            return disk.remove(req,admin:admin,uid:uid)
        }
    }
}
