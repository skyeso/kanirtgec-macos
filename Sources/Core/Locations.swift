import Foundation

struct Location {
    var path: String
    var category: String
    var kind: Kind = .file
}
extension Disk {
    var locations: [Location] {
        var rows = [Location]()
        let groups = [
            "Uygulama desteği":["Application Support"],
            "Önbellek":["Caches","HTTPStorages","WebKit","Cookies","WebCaches"],
            "Tercihler":["Preferences","Preferences/ByHost"],
            "Kapsayıcı":["Containers","Daemon Containers"],"Grup kapsayıcısı":["Group Containers"],
            "Kayıtlı durum":["Saved Application State"],"Günlük":["Logs","Logs/DiagnosticReports"],
            "Betik":["Application Scripts","Scripts"],"Servis":["Services"],"Hızlı Bakış":["QuickLook"],
            "Tercih paneli":["PreferencePanes"], "Eklenti":["Internet Plug-Ins","Plug-Ins","Plugins","Audio/Plug-Ins/Components","Audio/Plug-Ins/VST","Audio/Plug-Ins/VST3","Audio/Plug-Ins/HAL","Input Methods","Spotlight Importers","Screen Savers","ColorPickers","Contextual Menu Items","Graphics/Quartz Composer Plug-Ins","QuickTime","Extensions","Frameworks","Application Support/Audio/Plug-Ins"]]
        for base in [home + "/Library","/Library"] {
            for (category,paths) in groups {
                for suffix in paths { rows.append(Location(path:base + "/" + suffix,category:category)) }
            }
            rows.append(Location(path:base + "/LaunchAgents",category:"Açılış ajanı",kind:.agent))
        }
        rows.append(Location(path:"/Library/LaunchDaemons",category:"Arka plan servisi",kind:.agent))
        rows.append(Location(path:"/Library/PrivilegedHelperTools",category:"Yetkili yardımcı",kind:.helper))
        for a in list("/private/var/folders") ?? [] where !a.leaf.hasPrefix(".") {
            for b in list(a) ?? [] where info(b)?.st_uid == getuid() {
                for leaf in ["C","T","0"] { rows.append(Location(path:b + "/" + leaf,category:"Geçici önbellek")) }
            }
        }
        return rows
    }
    func candidates(manual: Bool = false, notes: inout [String]) -> [(Location,String)] {
        var result = [(Location,String)]()
        var seen = Set<String>()
        var roots = locations
        if manual {
            for base in [home + "/Library","/Library"] {
                roots.append(Location(path:base,category:"Kitaplık"))
                for p in list(base) ?? [] where allows(p) && directory(p) && !roots.contains(where:{ $0.path == p }) && !["Keychains","CloudStorage","Mobile Documents","Mail","Developer","Accounts","Security","Apple","Fonts"].contains(p.leaf) {
                    roots.append(Location(path:p,category:"Kitaplık"))
                }
            }
        }
        var unreadable = [String]()
        let special = Set(ReportFile.directories(home).keys)
        let bases = Set(roots.map(\.path)).union(special)
        for root in roots where allows(root.path) || root.path == "/Library" || root.path == home + "/Library" {
            if special.contains(root.path) { continue }
            guard let paths = list(root.path) else {
                let code = errno
                if !missing(root.path) {
                    if safe(root.path) {
                        let fd = open(real(root.path), O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY)
                        let cause = fd < 0 ? errno : (code == 0 ? EIO : code)
                        if fd >= 0 { close(fd) }
                        unreadable.append(InspectionIssue.failure(.directory,root.path,cause).description)
                    } else { unreadable.append("Bağlantı veya geçersiz yol · " + root.path) }
                }
                continue
            }
            for path in paths where !bases.contains(path) && allows(path) && !path.leaf.hasPrefix(".") && seen.insert(path).inserted && leafExists(path) {
                if (root.path == "/Library" || root.path == home + "/Library") && !path.leaf.identifier { continue }
                if path.hasSuffix(".app") || ["Keychains","CloudStorage","Mobile Documents","Developer","Accounts","Security","Apple"].contains(path.leaf) { continue }
                result.append((root,path))
                if ["Uygulama desteği","Önbellek","Günlük"].contains(root.category) && directory(path) && !path.hasSuffix(".app") {
                    for child in list(path) ?? [] where allows(child) && !child.leaf.hasPrefix(".") && seen.insert(child).inserted && leafExists(child) {
                        if !bases.contains(child) { result.append((root,child)) }
                    }
                }
            }
        }
        notes += unreadable.sorted()
        return result
    }
    func service(_ path: String) -> (label:String, target:String, broken:Bool)? {
        guard let d = plist(path), let label = d["Label"] as? String, !Shield.blocked(label),
              let cmd = d["Program"] as? String ?? (d["ProgramArguments"] as? [String])?.first,
              !cmd.isEmpty, !Shield.blocked(cmd) else { return nil }
        if cmd.hasPrefix("/") { return (label,cmd,missing(cmd)) }
        if cmd.contains("/") {
            guard let dir = d["WorkingDirectory"] as? String, dir.hasPrefix("/") else { return nil }
            return (label,dir+"/"+cmd,missing(dir+"/"+cmd))
        }
        let env = d["EnvironmentVariables"] as? [String:String]
        let pathEnv = env?["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
        let options = pathEnv.components(separatedBy:":").map { $0 + "/" + cmd }
        guard !pathEnv.contains("::"), !pathEnv.hasSuffix(":"), !pathEnv.hasPrefix(":"), options.allSatisfy({ $0.hasPrefix("/") }) else { return nil }
        if let live = options.first(where: { !missing($0) }) { return (label,live,false) }
        return (label,cmd,true)
    }
}
