import Foundation

public struct ResultSummary {
    public var log = [String]()
    public var left = [String]()
    public var kept = [String]()
    public var failures = [String]()
    public var failedServices = Set<String>()
    public var tccFailed: Bool { !failedServices.isEmpty }
    public var loginFailed = false
    public var noClassicLogin = false
    public var report: Report?
    public var interrupted = false
}

extension Disk {
    var logPath: String { home + "/Library/Logs/Kanirtgec.log" }

    func openLog() -> Int32 {
        let base = open(real(home),O_DIRECTORY | O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard base >= 0 else { return -1 }
        var dir = base
        defer { close(dir) }
        for part in ["Library","Logs"] {
            guard mkdirat(dir,part,0o700) == 0 || errno == EEXIST else { return -1 }
            let child = openat(dir,part,O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { return -1 }
            close(dir)
            dir = child
        }
        let flags = O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC
        func valid(_ st:stat) -> Bool {
            st.st_mode & S_IFMT == S_IFREG && st.st_uid == geteuid() && st.st_nlink == 1
        }
        var before = stat()
        let exists = fstatat(dir,logPath.leaf,&before,AT_SYMLINK_NOFOLLOW) == 0
        if exists {
            guard valid(before) else { errno = EPERM; return -1 }
            if before.st_mode & 0o7777 == 0o110 {
                guard fchmodat(dir,logPath.leaf,0o600,AT_SYMLINK_NOFOLLOW) == 0 else { return -1 }
            }
        } else if errno != ENOENT { return -1 }
        let create = exists ? 0 : O_CREAT | O_EXCL
        let fd = openat(dir,logPath.leaf,flags | O_WRONLY | create | O_APPEND,0o600)
        guard fd >= 0 else { return -1 }
        var after = stat()
        guard fstat(fd,&after) == 0, valid(after),
              !exists || (before.st_dev == after.st_dev && before.st_ino == after.st_ino),
              after.st_mode & 0o7777 == 0o600 || fchmod(fd,0o600) == 0 else {
            close(fd)
            errno = EPERM
            return -1
        }
        return fd
    }
}

extension Kanirtgec {
    public static func prepareLog() {
        let fd = session.disk.openLog()
        if fd >= 0 { close(fd) }
    }
}

final class Journal {
    var summary = ResultSummary()
    let emit: (Int,String) -> Void
    private var fd: Int32
    var phase = 0

    init(_ disk:Disk, emit: @escaping (Int,String)->Void) {
        self.emit = emit
        fd = disk.openLog()
        if fd < 0 {
            let reason = String(cString:strerror(errno))
            note("Günlük açılamadı · \(disk.logPath) · \(reason)",failed:true)
        }
    }
    deinit { if fd >= 0 { close(fd) } }
    func keep(_ message:String) {
        if !summary.kept.contains(message) {
            summary.kept.append(message)
            note("Bilerek bırakıldı · " + message)
        }
    }
    func note(_ text:String, failed:Bool = false) {
        let clean = text.components(separatedBy:.newlines).joined(separator:" ")
        let msg = (failed ? "Başarısız · " : "") + clean
        summary.log.append(msg)
        if failed { summary.failures.append(clean) }
        emit(phase,msg)
        guard fd >= 0 else { return }
        let bytes = Array("\(Date())  \(msg)\n".utf8)
        bytes.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let n = write(fd,buffer.baseAddress! + offset,buffer.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else {
                    let reason = String(cString:strerror(errno))
                    close(fd)
                    fd = -1
                    note("Günlüğe yazılamadı · " + reason,failed:true)
                    return
                }
                offset += n
            }
        }
    }
    func step(_ number:Int, _ message:String) { phase = number; note(message) }
}
