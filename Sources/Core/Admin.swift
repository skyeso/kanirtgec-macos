import Darwin
import CryptoKit
import Foundation

private func endpoint(_ path: String, server: Bool) -> Int32 {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    addr.sun_len = UInt8(size)
    guard path.utf8.count < MemoryLayout.size(ofValue:addr.sun_path) else { return -1 }
    withUnsafeMutableBytes(of:&addr.sun_path) { $0.copyBytes(from: Array(path.utf8) + [0]) }
    let fd = socket(AF_UNIX,SOCK_STREAM,0)
    let rc = withUnsafePointer(to:&addr) {
        $0.withMemoryRebound(to:sockaddr.self,capacity:1) {
            server ? bind(fd,$0,size) : connect(fd,$0,size)
        }
    }
    if rc != 0 || (server && listen(fd,1) != 0) { close(fd); return -1 }
    return fd
}

private final class Channel {
    let fd: Int32
    init?(_ fd: Int32, peer: uid_t) {
        self.fd = fd
        var uid: uid_t = 0, gid: gid_t = 0, on: Int32 = 1
        guard fd >= 0, getpeereid(fd,&uid,&gid) == 0, uid == peer else { return nil }
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&on,4)
        var timeout = timeval(tv_sec:300,tv_usec:0)
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
    }
    deinit { if fd >= 0 { close(fd) } }
    func send<T: Encodable>(_ obj:T) -> Bool {
        guard let data = try? JSONEncoder().encode(obj),data.count < 1048576 else { return false }
        var size = UInt32(data.count)
        guard write(fd,&size,4) == 4 else { return false }
        return data.withUnsafeBytes { write(fd,$0.baseAddress,data.count) == data.count }
    }
    func receive<T: Decodable>() -> T? {
        var size: UInt32 = 0
        guard recv(fd,&size,4,MSG_WAITALL) == 4,size > 0,size < 1048576 else { return nil }
        var data = Data(count:Int(size))
        guard data.withUnsafeMutableBytes({ recv(fd,$0.baseAddress,Int(size),MSG_WAITALL) }) == size else { return nil }
        return try? JSONDecoder().decode(T.self,from:data)
    }
}

private func fingerprint(_ items: [Request]) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(items) else { return "" }
    return Data(SHA256.hash(data:data)).base64EncodedString()
}

final class Admin {
    private var channel: Channel?
    func authorize(_ plan:[Request]) -> Bool {
        guard let executable = Bundle.main.executablePath else { return false }
        let signature = fingerprint(plan)
        guard !signature.isEmpty else { return false }
        let path = "/private/tmp/kanirtgec-" + UUID().uuidString
        let fd = endpoint(path,server:true)
        guard fd >= 0 else { return false }
        defer { close(fd); unlink(path) }
        chmod(path,0o600)
        let script = """
        on run argv
          set cmd to quoted form of (item 1 of argv) & " --yonetici " & quoted form of (item 2 of argv) & " " & quoted form of (item 3 of argv) & " " & quoted form of (item 4 of argv)
          do shell script cmd with administrator privileges
        end run
        """
        let done = DispatchSemaphore(value:0)
        DispatchQueue.global().async {
            _ = SystemRunner().run("/usr/bin/osascript",["-e",script,executable,path,String(getuid()),signature])
            done.signal()
        }
        var check = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
        while done.wait(timeout:.now()) == .timedOut {
            if poll(&check,1,200) > 0 {
                channel = Channel(accept(fd,nil,nil),peer:0)
                return channel?.send(plan) == true && channel?.receive() == true
            }
        }
        return false
    }
    func run(_ request: Request) -> Outcome {
        guard let channel, channel.send(request) else { return .failed }
        return channel.receive() ?? .failed
    }
    func finish() { channel = nil }
}

extension Kanirtgec {
    public static func privileged(_ args:[String]) {
        guard geteuid() == 0,args.count == 5, args[2].hasPrefix("/private/tmp/kanirtgec-"),
              args[2].parent == "/private/tmp", let uid = uid_t(args[3]),uid > 0,let home = homeDirectory(uid),
              let pipe = Channel(endpoint(args[2],server:false),peer:uid) else { return }
        guard let plan:[Request] = pipe.receive(), !plan.isEmpty, fingerprint(plan) == args[4], pipe.send(true) else { return }
        var permitted = Set(plan.map { fingerprint([$0]) })
        var inspected = [String:Stamp]()
        let engine = Engine(Disk(home:home))
        while let req: Request = pipe.receive() {
            guard permitted.remove(fingerprint([req])) != nil else { return }
            let p = req.item.path
            let allowed = req.change == .forget || p.hasPrefix("/Applications/") || p.hasPrefix("/Library/") ||
                p.hasPrefix(home + "/Library/") || p == req.selected || !req.item.extra.isEmpty
            var checked = req
            if req.item.incomplete && req.change != .validate {
                guard let stamp = inspected[req.item.id] else { return }
                checked.item.mark = stamp
                checked.item.issues.removeAll(where: \.incomplete)
            }
            let result: Outcome = allowed ? engine.perform(checked,admin:true,uid:uid) : .failed
            if let stamp = result.measured { inspected[req.item.id] = stamp }
            guard pipe.send(result) else { break }
        }
    }
}
