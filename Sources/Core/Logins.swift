import Foundation

extension Engine {
    func loginRows(_ owner:Owner, _ index:Index) throws -> [Item] {
        let entries = try runner.loginItems(removing:nil)
        let groups = Dictionary(grouping:entries,by:{ $0 })
        return groups.compactMap { entry, copies in
            let path = entry.path
            let name = entry.name.lowercased()
            let base = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            let direct = path.inside(owner.path)
            guard direct || (!base.isEmpty && owner.exactNames.contains(base)),
                  !Shield.blocked(name), !Shield.blocked(base),
                  path.isEmpty || disk.allows(path,selected:owner.path) else { return nil }
            if !direct {
                guard path.isEmpty || (disk.missing(path) && !index.uses(path,except:owner.path)),
                      !index.owners.contains(where:{
                          $0.path != owner.path && $0.path.lowercased().hasSuffix(".app") && $0.exactNames.contains(base)
                      }) else { return nil }
            }
            let reason = direct ? "Paket yolu" : "Tam uygulama adı"
            let count = copies.count > 1 ? " · \(copies.count) kayıt" : ""
            return Item(kind:.login,path:entry.label,category:"Oturum açma",reason:reason + " · " + entry.name + count,
                        login:entry,loginCount:copies.count)
        }
    }

    func removeLogins(_ owner:Owner,index:Index,preview:[Item],batch:[Item],journal:Journal) {
        let planned = preview.filter { $0.kind == .login }
        let chosen = Set(batch.filter { $0.kind == .login }.map(\.id))
        func fail(_ reason:String) {
            journal.summary.loginFailed = true
            journal.note("System Events · " + reason,failed:true)
        }
        do {
            let before = try loginRows(owner,index)
            journal.note("System Events · Kaldırma öncesi eşleşen kayıt sayısı \(before.reduce(0) { $0 + $1.loginCount })")
            for item in before where chosen.contains(item.id) {
                guard let entry = item.login, planned.contains(where:{ $0.login == entry && $0.loginCount >= item.loginCount }) else { continue }
                do {
                    _ = try runner.loginItems(removing:entry)
                    journal.note("Oturum açma kaydını kaldır · " + item.path)
                } catch {
                    fail("Oturum açma kaydı kaldırılamadı · \(item.path) · kod \((error as NSError).code)")
                }
            }
            let after = try loginRows(owner,index)
            journal.summary.noClassicLogin = before.isEmpty && after.isEmpty
            for row in after {
                if chosen.contains(row.id) {
                    fail("Oturum açma kaydı duruyor · " + row.path)
                } else if planned.contains(where:{ $0.id == row.id }) {
                    journal.keep(row.path + " · Oturum açma kaydı seçilmedi")
                } else {
                    fail("Önizlemeden sonra değişen oturum açma kaydı korundu · " + row.path)
                }
            }
            journal.note("System Events · Yeniden listelendi · Kalan kayıt sayısı \(after.reduce(0) { $0 + $1.loginCount })")
        } catch {
            fail("Oturum açma kayıtları doğrulanamadı · kod \((error as NSError).code)")
        }
    }
}
