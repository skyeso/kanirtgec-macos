import Foundation
import Security

extension String {
    var componentID: Bool { identifier && !Shield.blocked(self) && !lowercased().hasSuffix(".resources") }
}

struct BundleData {
    var owner: Owner
    var systemExtension = false
    var uninstallers = [String]()
    var embedded = [String:String]()
}
extension Disk {
    func metadata(_ path: String) -> [String:Any]? {
        plist(path + "/Contents/Info.plist") ?? plist(path + "/Info.plist")
    }
    func signature(_ path: String) -> (developer:String, team:String, groups:[String]) {
        guard root.isEmpty, safe(path) else { return ("","",[]) }
        var code: SecStaticCode?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath:path) as CFURL,[],&code) == errSecSuccess,
              let code, SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&info) == errSecSuccess,
              let dict = info as? [String:Any] else { return ("","",[]) }
        let ent = dict[kSecCodeInfoEntitlementsDict as String] as? [String:Any]
        let groups = ent?["com.apple.security.application-groups"] as? [String] ?? []
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String ?? ""
        var name = ""
        if let cert = (dict[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first {
            name = (SecCertificateCopySubjectSummary(cert) as String?) ?? ""
            name = name.components(separatedBy:": ").last?.components(separatedBy:" (").first ?? ""
        }
        return (name,team,groups.filter { !Shield.blocked($0) })
    }
    func codeID(_ path:String) -> String? {
        guard root.isEmpty,safe(path) else { return nil }
        var code: SecStaticCode?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath:path) as CFURL,[],&code) == errSecSuccess,let code,
              SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&info) == errSecSuccess,
              let dict = info as? [String:Any],let id = dict[kSecCodeInfoIdentifier as String] as? String,
              id.componentID else { return nil }
        return id
    }
    func bundle(_ path: String, full: Bool = true) -> BundleData? {
        guard let dict = metadata(path), let id = dict["CFBundleIdentifier"] as? String else { return nil }
        let name = dict["CFBundleDisplayName"] as? String ?? dict["CFBundleName"] as? String ?? path.leaf.stem
        var b = BundleData(owner:Owner(path:path,id:id,name:name))
        for key in ["CFBundleExecutable","CFBundleName"] {
            if let n = dict[key] as? String { b.owner.names.insert(n) }
        }
        if let helpers = dict["SMPrivilegedExecutables"] as? [String:Any] {
            b.owner.ids.formUnion(helpers.keys.filter(\.componentID))
        }
        if let help = dict["CFBundleHelpBookName"] as? String,help.identifier,!Shield.blocked(help) {
            b.owner.helpIDs.insert(help.lowercased())
        }
        guard full else { return b }
        let sig = signature(path)
        b.owner.team = sig.team
        b.owner.groups = Set(sig.groups)
        b.owner.developer = sig.developer
        let types = ["app","appex","xpc","systemextension","dext","plugin","bundle","qlgenerator","mdimporter","service","prefpane","saver","appexplugin"]
        func explore(_ dir: String,_ depth: Int) {
            guard depth <= 10 else { return }
            for file in list(dir) ?? [] {
                let ext = (file as NSString).pathExtension.lowercased()
                let lower = file.leaf.folded
                if lower.contains("uninstall") || lower.contains("kaldır") { b.uninstallers.append(file) }
                if ["systemextension","dext"].contains(ext) { b.systemExtension = true }
                if ext == "help", let help = metadata(file)?["CFBundleIdentifier"] as? String,
                   help.identifier,!Shield.blocked(help) { b.owner.helpIDs.insert(help.lowercased()) }
                if types.contains(ext),let info = metadata(file),let subID = info["CFBundleIdentifier"] as? String {
                    let resources = ext == "bundle" && (lower.hasSuffix(".resources.bundle") || info["CFBundleExecutable"] == nil)
                    if subID.componentID && !resources {
                        if ["app","appex","xpc"].contains(ext), info["CFBundlePackageType"] as? String != "BNDL" {
                            b.owner.privacyIDs.insert(subID)
                        }
                        b.owner.ids.insert(subID)
                        b.owner.helperNames.insert(file.leaf.stem)
                        for key in ["CFBundleName","CFBundleDisplayName","CFBundleExecutable"] {
                            if let n = info[key] as? String { b.owner.helperNames.insert(n) }
                        }
                        b.embedded[file] = subID
                        b.owner.groups.formUnion(signature(file).groups)
                    }
                    explore(file + "/Contents",depth+1)
                } else if (["frameworks","helpers","library","spotlight","quicklook","loginitems","launchservices","plugins","plug-ins","xpcservices","systemextensions","extensions","versions","services","a","b","resources"].contains(lower) || ext == "framework" || dir.leaf == "Versions") && directory(file) {
                    if lower == "resources" && depth > 2 { continue }
                    explore(file,depth+1)
                } else if ["Helpers","LaunchServices","MacOS"].contains(dir.leaf), safe(file),
                          let st = info(file), st.st_mode & S_IFMT == S_IFREG,
                          let helperID = codeID(file) ?? (file.leaf.identifier && dir.leaf == "LaunchServices" ? file.leaf : nil),
                          helperID != id, helperID.componentID {
                    b.owner.ids.insert(helperID)
                    b.embedded[file] = helperID
                }
            }
        }
        explore(path + "/Contents",0)
        return b
    }
}

extension Engine {
    func catalog() -> [String] {
        var paths = Set<String>()
        func walk(_ root: String, _ depth: Int) {
            guard depth >= 0 else { return }
            for p in disk.list(root) ?? [] where !p.leaf.hasPrefix(".") {
                if p.folded.hasSuffix(".app") { paths.insert(p) }
                else if disk.directory(p) && !["Users","Library","System","node_modules",".git"].contains(p.leaf) { walk(p,depth-1) }
            }
        }
        for dir in ["/Applications",disk.home + "/Applications","/System/Applications","/System/Library/CoreServices"] { walk(dir,4) }
        for dir in ["/opt/homebrew/Caskroom","/opt/homebrew/Cellar"] { walk(dir,5) }
        for dir in disk.list("/Volumes") ?? [] where disk.directory(dir) {
            walk(dir,1)
            walk(dir + "/Applications",4)
        }
        let found = runner.run("/usr/bin/mdfind",["kMDItemContentType == 'com.apple.application-bundle'"])
        for p in found.lines where p.hasSuffix(".app") && !p.contains("/.Trash") && !p.contains(".app/") { paths.insert(p) }
        for (_,p) in processes() {
            if let range = p.range(of:".app/") { paths.insert(String(p[..<range.lowerBound]) + ".app") }
        }
        return paths.sorted()
    }
    func programs() -> [Program] {
        catalog().compactMap { p in
            guard disk.allows(p), let a = disk.bundle(p,full:false)?.owner, a.id.identifier,
                  !Shield.blocked(a.id), !Shield.blocked(a.name) else { return nil }
            return Program(path:p,name:p.leaf.stem,bundleID:a.id)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    func index(_ paths: [String]? = nil, records:[Background] = []) -> Index {
        var inventory = Set(paths ?? catalog())
        for record in records {
            let candidate = record.path + "/"
            guard let r = candidate.range(of:".app/") else { continue }
            let bundle = String(candidate[..<r.lowerBound]) + ".app"
            if !inventory.contains(bundle) && disk.directory(bundle) { inventory.insert(bundle) }
        }
        for base in ["Desktop","Downloads","Documents"] {
            for p in disk.list(disk.home + "/" + base) ?? [] where p.hasSuffix(".app") && disk.directory(p) { inventory.insert(p) }
        }
        var owners = inventory.compactMap { p -> Owner? in
            let system = p.hasPrefix("/System/") || p.hasPrefix("/Library/Apple/")
            return disk.bundle(p,full:!system)?.owner ?? Owner(path:p,id:"",name:p.leaf.stem)
        }
        for (pid,p) in processes() where !p.contains(".app/") && !p.hasPrefix("/System/") {
            owners.append(Owner(path:p + "#\(pid)",id:"",name:p.leaf))
        }
        for dir in ["/opt/homebrew/Caskroom","/opt/homebrew/Cellar"] {
            for p in disk.list(dir) ?? [] { owners.append(Owner(path:p,id:"",name:p.leaf)) }
        }
        for path in ["/Library/Developer/CommandLineTools/usr/bin/swift-package","/Applications/Xcode.app"] where disk.safe(path) {
            owners.append(Owner(path:path,id:"org.swift.swiftpm",name:"Swift Package Manager"))
        }
        for dir in ["/opt/homebrew/bin","/usr/local/bin"] {
            for p in disk.list(dir) ?? [] where p.leaf.count > 3 && disk.safe(p) { owners.append(Owner(path:p,id:"",name:p.leaf)) }
        }
        return Index(owners:owners)
    }
}
