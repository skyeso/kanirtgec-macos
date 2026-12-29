import Foundation
import Darwin

struct InspectionIssue: Codable, Equatable {
    enum Kind: String, Codable { case file, directory, entry, shield, mount }
    let kind: Kind
    let path: String
    let reason: String
    var blocks: Bool { kind == .shield || kind == .mount }
    var incomplete: Bool { kind == .entry || kind == .directory }
    var description: String { (blocks ? "Korumalı" : "Doğrulanamadı") + " · " + path + " · " + reason }
    static func failure(_ kind:Kind, _ path:String, _ code:Int32) -> Self {
        let reason = [EACCES:"Okuma izni yok", EPERM:"macOS erişime izin vermedi", ENOENT:"Öğe bulunamadı",
                      EIO:"Giriş/çıkış hatası",ELOOP:"Bağlantı izlenemiyor",ENOTDIR:"Klasör değil",
                      EMFILE:"Açık dosya sınırına ulaşıldı",ESTALE:"Dosya değişti"][code] ?? "Okuma hatası"
        return Self(kind:kind,path:path,reason:reason + " (\(code))")
    }
}

struct Inspection {
    var mark: Stamp?
    var needsTreeWriteAccess = false
    var issues = [InspectionIssue]()
    var complete: Bool { !issues.contains { $0.blocks || $0.incomplete } }
    mutating func block(_ path:String, _ reason:String, mount:Bool = false) {
        issues.append(InspectionIssue(kind:mount ? .mount : .shield,path:path,reason:reason))
    }
}

extension Disk {
    private func allocated(_ p:String, _ s:stat) -> Int64 {
        let type = s.st_mode & S_IFMT
        if type == S_IFREG {
            let url = URL(fileURLWithPath:real(p),isDirectory:false)
            if let bytes = try? url.resourceValues(forKeys:[.totalFileAllocatedSizeKey]).totalFileAllocatedSize {
                return Int64(bytes)
            }
        }
        return type == S_IFREG || type == S_IFLNK ? Int64(s.st_blocks) * 512 : 0
    }

    static func mounts() -> Set<String> {
        var buffer:UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&buffer,MNT_NOWAIT)
        guard count > 0,let buffer else { return [] }
        defer { free(buffer) }
        return Set((0..<Int(count)).map { i in
            withUnsafeBytes(of:buffer[i].f_mntonname) { String(cString:$0.baseAddress!.assumingMemoryBound(to:CChar.self)) }
        })
    }

    func examined(_ item: Item) -> Item {
        var row = item
        let check = inspect(item.path,shallow:item.kind == .receiptDir,app:item.kind == .bundle,ownReceipt:item.isReceiptFile,evidence:item.evidence)
        row.mark = check.mark
        row.needsTreeWriteAccess = check.needsTreeWriteAccess
        row.issues += check.issues
        return row
    }

    func stamp(_ path:String,shallow:Bool = false,app:Bool = false) -> Stamp? {
        let result = inspect(path,shallow:shallow,app:app)
        return result.complete ? result.mark : nil
    }

    func inspect(_ path:String,shallow:Bool = false,app:Bool = false,ownReceipt:Bool = false,evidence:ReportFile? = nil,prior:[InspectionIssue] = []) -> Inspection {
        var result = Inspection()
        guard allows(path,selected:app ? path : nil,ownReceipt:ownReceipt,evidence:evidence) else {
            result.block(path,"Korunan yol")
            return result
        }
        let container = [home + "/Library","/Library"].contains(path.parent.parent) &&
            ["Containers","Group Containers","Daemon Containers"].contains(path.parent.leaf)
        let documents = path + "/Data/Documents"
        let mounts = mountedPaths()
        let candidate = real(path).folded
        if let mounted = mounts.first(where:{ $0 != "/" && ($0.folded.inside(candidate) || candidate.inside($0.folded)) }) {
            result.block(mounted,"Bağlı disk sınırı",mount:true)
            return result
        }
        guard safe(path.parent) else {
            result.block(path.parent,"Üst klasör doğrulanamadı veya bağlantı")
            return result
        }
        let fd = open(real(path.parent),O_SEARCH | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { result.issues.append(.failure(.entry,path.parent,errno)); return result }
        defer { close(fd) }
        var base = stat()
        guard fstat(fd,&base) == 0 else { result.issues.append(.failure(.entry,path.parent,errno)); return result }
        let unknown = Set(prior.filter { $0.kind == .entry }.map(\.path))
        let hidden = Set(prior.filter { $0.kind == .directory }.map(\.path))
        func visit(_ parent:Int32, _ name:String, _ p:String, record:Bool) {
            var s = stat()
            guard fstatat(parent,name,&s,AT_SYMLINK_NOFOLLOW) == 0 else {
                result.issues.append(.failure(.entry,p,errno)); return
            }
            let type = s.st_mode & S_IFMT
            if s.st_dev != base.st_dev { result.block(p,"Bağlı disk sınırı",mount:true); return }
            if p == path {
                guard type == S_IFDIR || type == S_IFREG || (type == S_IFLNK && !app && !shallow && evidence == nil) else { result.block(p,"Geçersiz öğe türü"); return }
                result.mark = Stamp(device:s.st_dev,inode:s.st_ino,link:type == S_IFLNK)
                if shallow { return }
            }
            let visible = record && !unknown.contains(p)
            if visible { result.mark?.record(s,p,allocated:allocated(p,s)) }
            if type == S_IFLNK { return }
            if type == S_IFREG {
                if visible && container && p.lowercased().hasPrefix(documents.lowercased() + "/") { result.mark?.documents += 1 }
                if faccessat(parent,name,R_OK,AT_SYMLINK_NOFOLLOW) != 0 {
                    result.issues.append(.failure(.file,p,errno))
                } else if container && p == path + "/.com.apple.containermanagerd.metadata.plist" {
                    let file = openat(parent,name,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                    if file < 0 { result.issues.append(.failure(.file,p,errno)) } else { close(file) }
                }
                return
            }
            guard type == S_IFDIR else { return }
            let child = openat(parent,name,O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { result.issues.append(.failure(.directory,p,errno)); return }
            defer { close(child) }
            var check = stat()
            guard fstat(child,&check) == 0, check.st_dev == base.st_dev, check.st_ino == s.st_ino else {
                result.block(p,"Disk veya klasör değişti"); return
            }
            let names: [String]
            do { names = try directoryEntries(child) }
            catch let error as POSIXError { result.issues.append(.failure(.directory,p,error.code.rawValue)); return }
            catch { result.issues.append(.failure(.directory,p,EIO)); return }
            if !names.isEmpty && faccessat(child,".",W_OK | X_OK,0) != 0 && faccessat(child,".",_RMFILE_OK,0) != 0 {
                result.needsTreeWriteAccess = true
            }
            for entry in names {
                visit(child,entry,p + "/" + entry,record:visible && !hidden.contains(p))
                if result.issues.last?.blocks == true { return }
            }
        }
        visit(fd,path.leaf,path,record:true)
        return result
    }

    func directoryEntries(_ fd:Int32) throws -> [String] {
        let copy = dup(fd)
        guard copy >= 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
        guard let dir = fdopendir(copy) else {
            let code = errno
            close(copy)
            throw POSIXError(POSIXErrorCode(rawValue:code) ?? .EIO)
        }
        defer { closedir(dir) }
        var names = [String]()
        while true {
            errno = 0
            guard let e = readdir(dir) else {
                if errno != 0 { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
                break
            }
            let length = Int(e.pointee.d_namlen)
            guard let name = withUnsafeBytes(of:e.pointee.d_name,{ String(bytes:$0.prefix(length),encoding:.utf8) }) else { throw POSIXError(.EILSEQ) }
            if name != "." && name != ".." { names.append(name) }
        }
        return names.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    }
}
