import Foundation

struct Owner {
    var path: String
    var id: String
    var name: String
    var developer = ""
    var groups = Set<String>()
    var team = ""
    var ids = Set<String>()
    var privacyIDs = Set<String>()
    var resetIDs: [String] {
        ([id] + privacyIDs.subtracting([id]).sorted()).filter(\.componentID)
    }
    var names = Set<String>()
    var helperNames = Set<String>()
    var helpIDs = Set<String>()
    var allIDs: Set<String> { ids.union([id]).filter { !$0.isEmpty } }
    var keys: Set<String> {
        var words = names.union(helperNames).union([name, path.leaf.stem, developer])
        if !developer.isEmpty { words.insert(String(developer.split(separator: " ").first ?? "")) }
        for identifier in allIDs {
            words.insert(identifier)
            for part in identifier.split(separator: ".").dropFirst() {
                words.insert(String(part))
                for sub in part.split(separator: "-") { words.insert(String(sub)) }
            }
        }
        var keys = Set(words.map(\.key)).subtracting(["","app","helper","inc","ltd","mac","macos","desktop","group","client","service","agent","framework","application","browser","renderer","plugin","xpc","extension"])
        for (needle, aliases) in Self.aliases where keys.contains(where: { $0.contains(needle) }) {
            keys.formUnion(aliases)
        }
        return keys
    }
    static let aliases = ["brave":["bravesoftware","brave"], "chrome":["google","chromium"],
        "visualstudiocode":["code","vscode","microsoft"],"jetbrains":["jetbrains","intellijidea","pycharm","webstorm","goland","clion","rider","datagrip","rubymine","phpstorm","androidstudio"],
        "chatgpt":["openai"],"claude":["anthropic"],"firefox":["mozilla"],"telegram":["telegram","telegra"],"vscode":["code","microsoft"]]
    func matches(_ text: String) -> Bool {
        let f = text.folded, compact = f.key
        if groups.contains(where: { $0.folded == f }) || (!team.isEmpty && f.contains(team.folded)) { return true }
        let parts = Set(f.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        return keys.contains { parts.contains($0) || compact == $0 || ($0.count >= 4 && compact.contains($0)) }
    }
}

struct Index {
    let owners: [Owner]
    private var tokens = [String:Set<Int>]()
    private var prefixes = [String:Set<String>]()
    init(owners: [Owner]) {
        self.owners = owners
        for (n,owner) in owners.enumerated() {
            var words = owner.keys.union(owner.groups.map(\.key))
            if !owner.team.isEmpty { words.insert(owner.team.key) }
            for word in words where word.count >= 2 {
                tokens[word,default:[]].insert(n)
                if word.count >= 4 && !["software","signing","support","tools","group","labs","update","system","apple","applications"].contains(word) { prefixes[String(word.prefix(4)),default:[]].insert(word) }
            }
        }
    }
    func matches(_ text: String, except: String? = nil) -> [Owner] {
        let f = text.folded, key = f.key
        var indices = tokens[key] ?? []
        for part in f.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if let ids = tokens[String(part)] { indices.formUnion(ids) }
        }
        for start in key.indices {
            let chunk = key[start...]
            if let candidates = prefixes[String(chunk.prefix(4))] {
                for word in candidates where chunk.hasPrefix(word) { indices.formUnion(tokens[word] ?? []) }
            }
        }
        return indices.map { owners[$0] }.filter { $0.path != except }
    }
    func uses(_ path: String, except: String? = nil) -> Bool {
        owners.contains { $0.path != except && ($0.path.inside(path) || path.inside($0.path)) }
    }
}

extension Index {
    func shared(_ name:String, target:Owner?) -> Bool {
        guard let a = target else { return !matches(name).isEmpty }
        let others = matches(name,except:a.path)
        if others.isEmpty { return false }
        let value = name.folded
        if a.groups.contains(where:{ $0.folded == value }) {
            return others.contains { $0.groups.contains(where:{ $0.folded == value }) }
        }
        let domain = a.allIDs.sorted(by:{ $0.count > $1.count }).first { value == $0.folded || value.hasPrefix($0.folded + ".") }
        if let domain, !a.groups.contains(name) {
            return others.contains { other in
                other.groups.contains(name) || other.allIDs.contains { id in
                    domain.folded == id.folded || value == id.folded || value.hasPrefix(id.folded + ".")
                }
            }
        }
        return true
    }
}

extension Index {
    func identifiedOwner(_ value:String, except:String? = nil) -> Bool {
        let name = value.folded
        let base = name.hasSuffix(".plist") ? name.stem : name
        return matches(value,except:except).contains { other in
            guard !other.id.isEmpty else { return false }
            return other.groups.contains(where:{ $0.folded == name }) ||
                other.allIDs.contains { name == $0.folded || name.hasPrefix($0.folded + ".") } ||
                other.keys.contains(base.key)
        }
    }
}
