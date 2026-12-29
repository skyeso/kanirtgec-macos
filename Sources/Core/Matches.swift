import Foundation

struct AppMatch {
    let reason: String
    var grade: Grade = .target
    init(_ reason:String, _ grade:Grade = .target) { self.reason = reason; self.grade = grade }
}

extension Owner {
    var exactNames:Set<String> {
        Set(names.union([name,path.leaf.stem]).map { $0.lowercased() }.filter { !$0.isEmpty })
    }
    func match(_ path:String) -> AppMatch? {
        let name = path.leaf.lowercased()
        if groups.contains(where:{ $0.lowercased() == name }) { return AppMatch("Uygulama grubu") }
        if let id = allIDs.sorted(by: { $0.count > $1.count }).first(where:{ id in
            let key = id.lowercased()
            return name == key || name.hasPrefix(key + ".") || name.hasPrefix(key + "-") ||
                name.hasSuffix("." + key) || name == key + ".lockfile"
        }) {
            return AppMatch((id == self.id ? "Paket kimliği · " : "Yardımcı kimliği · ") + id)
        }
        if !team.isEmpty && ["Group Containers","Application Scripts"].contains(path.parent.leaf) {
            let prefix = team.lowercased()
            if name == prefix || name.hasPrefix(prefix + ".") || name.hasPrefix("group." + prefix + ".") {
                return AppMatch("Takım kimliği · " + team,.orange)
            }
        }
        let suffixes = ["plist","savedstate","log","binarycookies","prefpane","qlgenerator","plugin","service","bundle","framework","cache","bundledata","sqlite","db","lockfile"]
        let base = suffixes.contains((name as NSString).pathExtension) ? name.stem : name
        if exactNames.contains(base) || exactNames.contains(name) { return AppMatch("Tam ad eşleşmesi",.orange) }
        var product = self
        product.ids = []
        product.helperNames = []
        if base.key.count >= 4 && !exactNames.contains(where:{ $0.key == base.key }) && product.keys.contains(base.key) {
            return AppMatch("Üretici veya ürün klasörü",.orange)
        }
        return nil
    }
    func reason(_ path:String) -> String? { match(path)?.reason }
}
