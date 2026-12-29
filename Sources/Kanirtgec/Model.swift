import SwiftUI
import UniformTypeIdentifiers
import Core

func sizeText(_ n:Int64) -> String {
    let units = ["bayt","KB","MB","GB","TB"]
    var count = Double(n), i = 0
    while count >= 1000 && i < units.count-1 { count /= 1000; i += 1 }
    let format = FloatingPointFormatStyle<Double>.number.locale(Locale(identifier:"tr_TR")).precision(.fractionLength(0...(i > 1 ? 1 : 0)))
    return count.formatted(format) + " " + units[i]
}

func selectionSize(_ items:[Item]) -> String {
    let size = sizeText(items.reduce(0) { $0 + $1.size })
    return items.contains(where: \.incomplete) ? "En az " + size : size
}

final class Model:ObservableObject {
    @Published var hunter = false
    @Published var dropping = false
    @Published var expanded = false
    @Published var logs = false
    @Published var programs = [Program]()
    @Published var sizeUnavailable = Set<String>()
    @Published var sizes = [String:Int64]()
    @Published var search = ""
    @Published var query = ""
    @Published var bySize = false
    @Published var selectedApp: String?
    @Published var preview: Report?
    @Published var found: Report?
    @Published var selection = Set<String>()
    @Published var leftoverIDs = Set<String>()
    @Published var fullAccess = Kanirtgec.fullAccess
    @Published var automationAllowed: Bool?
    var checkingAutomation = false
    @Published var message = ""
    @Published var loading = false
    @Published var running = false
    @Published var backgroundCount: Int?
    @Published var backgroundFailed = false
    @Published var step = 0
    @Published var mode = Mode.trash
    @Published var result: ResultSummary?
    @Published var showResult = false
    @Published var showLog = false
    private var generation = UUID()
    var report:Report? { hunter ? found : preview }
    var ids:Set<String> {
        get { hunter ? leftoverIDs : selection }
        set { if hunter { leftoverIDs = newValue } else { selection = newValue } }
    }
    var picked:[Item] { report?.items.filter { ids.contains($0.id) && $0.canChoose } ?? [] }
    var canRun:Bool { !running && message.isEmpty && !picked.isEmpty && (hunter || picked.contains(where:\.isBundle)) }
    var apps:[Program] {
        let q = search.trimmingCharacters(in:.whitespaces)
        let rows = programs.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) || $0.bundleID.localizedCaseInsensitiveContains(q) }
        return bySize ? rows.sorted { sizes[$0.path,default:0] > sizes[$1.path,default:0] } : rows
    }
    func refresh() {
        guard !running,!loading else { return }
        loading = true
        generation = UUID()
        let current = generation
        DispatchQueue.global(qos:.userInitiated).async {
            let list = Kanirtgec.programs()
            DispatchQueue.main.async { self.programs = list; self.loading = false }
            for app in list {
                guard DispatchQueue.main.sync(execute:{ self.generation == current }) else { break }
                let size = Kanirtgec.bytes(app.path)
                DispatchQueue.main.async { self.sizes[app.path] = size
                    if size == nil { self.sizeUnavailable.insert(app.path) } else { self.sizeUnavailable.remove(app.path) } }
            }
        }
    }
    func scanBackground() {
        guard !running, message.isEmpty, backgroundCount == nil else { return }
        message = "Arka plan kayıtları okunuyor…"
        backgroundFailed = false
        let path = selectedApp, term = found?.query ?? "", isHunter = hunter
        let previous = ids
        DispatchQueue.global(qos:.userInitiated).async {
            let count = Kanirtgec.scanBackgroundOnRequest()
            DispatchQueue.main.async {
                self.backgroundCount = count
                self.message = ""
                guard count != nil else { self.backgroundFailed = true; return }
                self.preview = nil
                self.found = nil
                self.selection = []
                self.leftoverIDs = []
                self.selectedApp = nil
                if isHunter || path == nil {
                    self.hunter = true
                    self.query = term
                    self.hunt(term)
                } else if let path {
                    self.selectedApp = path
                    self.scan(preserve:previous) { progress in Kanirtgec.preview(path,progress:progress) }
                }
            }
        }
    }
    func choose() {
        guard !running, message.isEmpty else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.directoryURL = URL(fileURLWithPath:"/Applications")
        picker.prompt = "Seç"
        picker.title = "Kaldırılacak uygulamayı seçin"
        if picker.runModal() == .OK, let url = picker.url { inspect(url.path) }
    }
    func inspect(_ path:String) {
        guard !running,message.isEmpty else { return }
        hunter = false
        selectedApp = path
        preview = nil
        selection = []
        scan { progress in Kanirtgec.preview(path,progress:progress) }
    }
    func hunt(_ term:String) {
        guard !running,message.isEmpty else { return }
        found = nil
        leftoverIDs = []
        scan { progress in Kanirtgec.hunt(term,progress:progress) }
    }
    func scan(preserve:Set<String>? = nil, _ block:@escaping (@escaping (String)->Void)->Report) {
        message = "Hazırlanıyor…"
        let isHunter = hunter
        DispatchQueue.global(qos:.userInitiated).async {
            let value = block { note in DispatchQueue.main.async { self.message = note } }
            DispatchQueue.main.async {
                if isHunter { self.found = value }
                else {
                    self.preview = value
                    self.selection = preserve?.intersection(value.items.filter(\.canChoose).map(\.id)) ?? value.recommended
                }
                self.message = ""
            }
        }
    }
    func confirm() {
        guard canRun,let report else { return }
        let selected = picked, choice = mode, selection = ids
        let info = "\(selected.count) öğe  ·  \(selectionSize(selected))  ·  \(choice.rawValue)"
        let uncertain = selected.filter(\.unverified)
        let warning = uncertain.isEmpty ? "" : "\n\nDikkat! \(uncertain.count) öğe tam doğrulanamadı. Boyut eksik olabilir. Koruma denetimi başarısız olursa işlem engellenir.\n" + uncertain.flatMap(\.warnings).prefix(3).joined(separator:"\n")
        let documents = selected.compactMap(\.documentWarning)
        let documentNotice = documents.isEmpty ? "" : "\n\n" + documents.joined(separator:"\n")
        let permanent = selected.contains(where:\.isKey) ? "\nSeçili anahtar zinciri kayıtları kalıcı olarak silinecek." : ""
        let notice = hunter ? "Seçilen makbuzlar varsa yalnızca kayıtları unutulacak." : "Uygulama kapatılacak. İzinler sıfırlanacak ve seçili makbuzlar unutulacak."
        func ask(_ title:String,_ action:String,extra:Bool = false) -> Bool {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = info + "\n\n" + (extra ? "Bu işlem geri alınamaz." : notice) + permanent + documentNotice + warning
            alert.alertStyle = extra ? .critical : .warning
            alert.addButton(withTitle:"Vazgeç")
            alert.addButton(withTitle:action).hasDestructiveAction = true
            return alert.runModal() == .alertSecondButtonReturn
        }
        guard ask(hunter ? "Seçilen öğeler temizlensin mi?" : "\(report.title) kaldırılsın mı?",choice == .erase ? "Devam Et" : choice.rawValue) else { return }
        if choice == .erase && !ask("Kalıcı silmeyi onaylıyor musunuz?","Kökten Sil",extra:true) { return }
        running = true; step = 0; message = "Son güvenlik denetimi…"
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Kanirtgec.remove(report,ids:selection,mode:choice,confirmSize:{ checked in
                DispatchQueue.main.sync {
                    let alert = NSAlert()
                    alert.messageText = "Güncel boyutu onaylıyor musunuz?"
                    let count = "\(checked.count) öğe · \(selectionSize(checked)) · \(choice.rawValue)"
                    alert.informativeText = ([count] + checked.compactMap(\.documentWarning)).joined(separator:"\n") + permanent
                    alert.alertStyle = .warning
                    alert.addButton(withTitle:"Vazgeç")
                    alert.addButton(withTitle:choice.rawValue).hasDestructiveAction = true
                    return alert.runModal() == .alertSecondButtonReturn
                }
            }) { n,note in
                DispatchQueue.main.async { self.step = n; self.message = note }
            }
            DispatchQueue.main.async {
                self.running = false; self.message = ""; self.result = result; self.logs = false; self.showResult = true
                self.preview = nil; self.selectedApp = nil; self.found = result.report
                self.selection = []; self.leftoverIDs = []; self.mode = .trash
                self.refresh()
            }
        }
    }
    func settings(_ section:String) {
        if let url = URL(string:"x-apple.systempreferences:" + section) { NSWorkspace.shared.open(url) }
    }
}
