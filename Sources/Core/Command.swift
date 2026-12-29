import Foundation

struct Response {
    let status: Int32
    var text = ""
    var ok: Bool { status == 0 }
    var lines: [String] { text.split(whereSeparator: \.isNewline).map(String.init) }
}
protocol Runner {
    func run(_ binary: String, _ args: [String]) -> Response
    func loginItems(removing target:LoginEntry?) throws -> [LoginEntry]
}
struct SystemRunner: Runner {
    func run(_ binary: String, _ args: [String]) -> Response {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath:binary)
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return Response(status: -1) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return Response(status:p.terminationStatus,text:String(decoding:data,as:UTF8.self))
    }
}
struct Engine {
    let disk: Disk
    let runner: Runner
    let backgroundCache = BackgroundCache()
    init(_ disk: Disk = Disk(), _ runner: Runner = SystemRunner()) {
        precondition(disk.root.isEmpty || !(runner is SystemRunner))
        self.disk = disk
        self.runner = runner
    }
    func processes() -> [(pid: Int32,path: String)] {
        runner.run("/bin/ps",["-axo","pid=,comm="]).lines.compactMap {
            let fields = $0.split(maxSplits:1,whereSeparator:\.isWhitespace)
            guard fields.count == 2, let n = Int32(fields[0]), fields[1].hasPrefix("/") else { return nil }
            return (n,String(fields[1]))
        }
    }
}
