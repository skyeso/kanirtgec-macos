import Foundation
import SQLite3
import LocalAuthentication
import Security

extension Kanirtgec {
    public static var fullAccess: Bool {
        let db = "/Library/Application Support/com.apple.TCC/TCC.db"
        guard Disk().safe(db) else { return false }
        let fd = open(db,O_RDONLY | O_NOFOLLOW)
        if fd < 0 { return false }
        close(fd)
        return true
    }
}

extension Engine {
    func permissions(_ owner: Owner) -> [String] {
        var result = [String]()
        for (name,prefix) in [("Kullanıcı",disk.home),("Sistem","")] {
            let path = prefix + "/Library/Application Support/com.apple.TCC/TCC.db"
            let unknown = name + " izinleri · bilinmiyor"
            guard disk.safe(path) else { result.append(unknown); continue }
            var db: OpaquePointer?, stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt); sqlite3_close(db) }
            guard sqlite3_open_v2(disk.real(path),&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK,
                  sqlite3_prepare_v2(db,"SELECT service, client, auth_value FROM access",-1,&stmt,nil) == SQLITE_OK else {
                result.append(unknown); continue
            }
            var status = sqlite3_step(stmt), hits = [String]()
            while status == SQLITE_ROW {
                guard let rawClient = sqlite3_column_text(stmt,1), sqlite3_column_text(stmt,0) != nil else { status = sqlite3_step(stmt); continue }
                let client = String(cString:rawClient)
                if owner.allIDs.contains(client) || client.inside(owner.path) {
                    let raw = String(cString:sqlite3_column_text(stmt,0)).replacingOccurrences(of:"kTCCService",with:"")
                    let service = ["Accessibility":"Erişilebilirlik","ListenEvent":"Giriş İzleme","SystemPolicyAllFiles":"Tam Disk Erişimi","Microphone":"Mikrofon","Camera":"Kamera","ScreenCapture":"Ekran Kaydı","AppleEvents":"Otomasyon","SystemPolicyDocumentsFolder":"Belgeler","SystemPolicyDesktopFolder":"Masaüstü","SystemPolicyDownloadsFolder":"İndirilenler","PostEvent":"Olay gönderme"][raw] ?? raw
                    let auth = [0:"reddedildi",2:"izinli",3:"sınırlı"][Int(sqlite3_column_int(stmt,2))] ?? "bilinmiyor"
                    hits.append("\(service) · \(auth) · \(client)")
                }
                status = sqlite3_step(stmt)
            }
            if status != SQLITE_DONE { result.append(unknown) }
            else { result.append(name + " izinleri · " + (hits.isEmpty ? "kayıt yok" : hits.joined(separator:", "))) }
        }
        return result
    }

    func keys(_ owner: Owner, _ index: Index, notes: inout [String]) -> [Item] {
        guard disk.root.isEmpty else { return [] }
        var rows = [Item]()
        let auth = LAContext()
        auth.interactionNotAllowed = true
        for type in [kSecClassGenericPassword,kSecClassInternetPassword] {
            let q: [CFString:Any] = [kSecClass:type,kSecMatchLimit:kSecMatchLimitAll,kSecReturnAttributes:true,kSecReturnPersistentRef:true,kSecUseAuthenticationContext:auth]
            var result: CFTypeRef?
            let status = SecItemCopyMatching(q as CFDictionary,&result)
            if status == errSecItemNotFound { continue }
            guard status == errSecSuccess, let list = result as? [[String:Any]] else {
                notes.append("Bazı anahtar zinciri kayıtları okunamadı."); continue
            }
            for record in list {
                let labels = [kSecAttrService,kSecAttrLabel,kSecAttrServer].compactMap { record[$0 as String] as? String }
                guard let label = labels.first(where: { name in
                    owner.allIDs.contains { name == $0 || name.hasPrefix($0 + ".") } || name.folded == owner.name.folded
                }), !Shield.blocked(label), let ref = record[kSecValuePersistentRef as String] as? Data else { continue }
                let account = record[kSecAttrAccount as String] as? String ?? ""
                var row = Item(kind:.key,path:label,category:"Anahtar zinciri",reason:"Kalıcı silinir · " + account,
                               shared:index.identifiedOwner(label,except:owner.path),extra:ref.base64EncodedString())
                if !row.shared && !index.matches(label,except:owner.path).isEmpty { row.lock("Olası sahip eşleşmesi") }
                rows.append(row)
            }
        }
        return rows
    }
}
