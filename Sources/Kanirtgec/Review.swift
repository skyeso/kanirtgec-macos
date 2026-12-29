import SwiftUI
import Core

struct Review:View {
    @ObservedObject var model:Model
    let report:Report
    var body:some View {
        VStack(spacing:0) {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:14) {
                    if !report.title.isEmpty {
                        HStack(spacing:14) {
                            if let path = report.path {
                                Image(nsImage:NSWorkspace.shared.icon(forFile:path)).resizable().frame(width:57,height:57)
                            } else { Image(systemName:"scope").font(.largeTitle).foregroundStyle(Color.brand) }
                            VStack(alignment:.leading,spacing:4) {
                                Text(report.title).font(.system(size:21,weight:.bold))
                                Text(report.path ?? "\(report.items.count) sonuç · Önceden seçilen öğe yok")
                                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            Spacer()
                            if let path = report.path {
                                Button("Yeniden Tara") { model.inspect(path) }
                            } else {
                                Button("Tümünü Seç") { model.leftoverIDs = Set(report.items.filter { $0.selectableByDefault && $0.grade == .red }.map(\.id)) }
                                    .disabled(!report.items.contains { $0.selectableByDefault && $0.grade == .red }).help("Yalnızca kesin sonuçları seçer")
                            }
                        }
                    }
                    if !report.details.isEmpty {
                        DisclosureGroup(isExpanded:$model.expanded) {
                            VStack(alignment:.leading,spacing:7) {
                                ForEach(Array(report.details.enumerated()),id:\.offset) { _,text in Text(text).textSelection(.enabled) }
                            }.font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).padding(.top,7)
                        } label: { Text(model.hunter ? "Tarama bilgisi" : "Kimlik, işlemler ve izinler").fontWeight(.medium) }
                        .padding(13).surface(10)
                    }
                    if !report.notes.isEmpty {
                        VStack(alignment:.leading,spacing:6) {
                            ForEach(Array(report.notes.enumerated()),id:\.offset) { _,note in
                                Label(note,systemImage:"info.circle").font(.callout).textSelection(.enabled)
                            }
                            if report.loginReadFailed {
                                Button("Oturum Açma Öğeleri") { model.settings("com.apple.LoginItems-Settings.extension") }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(Color.line,in:RoundedRectangle(cornerRadius:10))
                    }
                    if report.items.isEmpty && model.hunter { Label("Bu taramada eşleşme bulunamadı.",systemImage:"checkmark.circle").foregroundStyle(.secondary).padding(.vertical) }
                    let groups = Dictionary(grouping:report.items,by:{ $0.category })
                    ForEach(groups.keys.sorted(by:{ order($0) < order($1) }),id:\.self) { key in
                        let items = groups[key] ?? []
                        VStack(alignment:.leading,spacing:0) {
                            HStack {
                                Text(key).font(.headline)
                                Text("\(items.count)").foregroundStyle(.secondary)
                                Spacer()
                                if items.first?.isKey == true { Text("Kalıcı silinir").foregroundStyle(.red) }
                                else { Text(selectionSize(items)).foregroundStyle(.secondary).font(.callout) }
                            }.padding(.vertical,13).padding(.horizontal,15)
                            ForEach(items) { item in
                                Divider()
                                ReviewRow(model:model,item:item)
                            }
                        }.surface(12)
                    }
                }.padding(23)
            }
            Divider()
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:3) {
                    Text("\(model.picked.count) öğe").fontWeight(.semibold)
                    Text(selectionSize(model.picked)).font(.callout).foregroundStyle(.secondary)
                }.fixedSize()
                Spacer()
                if model.hunter { Button("Seçimi Kaldır") { model.leftoverIDs = [] }.disabled(model.ids.isEmpty) }
                Picker("Yöntem",selection:$model.mode) {
                    ForEach(Mode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width:174)
                Button { model.confirm() } label: {
                    Label(model.hunter ? "Seçilenleri Temizle" : "Kaldır",systemImage:"trash")
                }.buttonStyle(Action(danger:model.mode == .erase)).disabled(!model.canRun)
            }.padding(.horizontal,22).frame(height:68).background(Color.canvas)
        }
    }
    func order(_ s:String) -> String { s == "Uygulama" ? "0" : s == "Anahtar zinciri" ? "2" : "1" + s }
}
struct ReviewRow:View {
    @ObservedObject var model:Model
    let item:Item
    var body:some View {
        HStack(spacing:11) {
            Toggle("",isOn:Binding(get:{ model.ids.contains(item.id) },set:{ value in
                if value { model.ids.insert(item.id) } else { model.ids.remove(item.id) }
            })).labelsHidden().toggleStyle(.checkbox).disabled(!item.canChoose)
                .accessibilityLabel(item.title)
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(item.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    if item.grade != .target {
                        let tint: Color = item.grade == .red ? .red : item.grade == .orange ? .orange : .brand
                        Text(item.grade.rawValue).font(.caption.bold()).foregroundStyle(tint).padding(.horizontal,7).padding(.vertical,2).background(tint.opacity(0.1),in:Capsule())
                    }
                    if item.shared { Label("Paylaşılan",systemImage:"lock.fill").font(.caption).foregroundStyle(.secondary) }
                }
                if item.path != item.title { Text(item.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(2).truncationMode(.middle) }
                ForEach(Array(item.warnings.enumerated()),id:\.offset) { _,warning in
                    Label(warning,systemImage:item.protected ? "lock.shield" : "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                }
                Text(item.reason).font(.caption).foregroundStyle(item.isKey ? Color.red : .secondary).textSelection(.enabled)
            }
            Spacer(minLength:4)
            if item.isGhost { Button("Oturum Açma Öğeleri") { model.settings("com.apple.LoginItems-Settings.extension") } }
            else if item.hasFileSize { Text(sizeText(item.size)).font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize() }
        }.padding(.horizontal,15).padding(.vertical,11).help(item.path)
    }
}

struct Results:View {
    @ObservedObject var model:Model
    let logOnly:Bool
    @Environment(\.dismiss) var dismiss
    func rows(_ lines:[String]) -> some View {
        ForEach(Array(lines.enumerated()),id:\.offset) { _,line in
            Text(line).textSelection(.enabled)
            Divider()
        }
    }
    var body:some View {
        if let result = model.result {
            VStack(alignment:.leading,spacing:16) {
                Text(logOnly ? "İşlem Günlüğü" : result.interrupted ? "İşlem durduruldu" : "Yeniden tarama tamamlandı").font(.title2.bold())
                if !logOnly {
                    Picker("",selection:$model.logs) {
                        Text("İşlem özeti").tag(false)
                        Text("İşlem günlüğü").tag(true)
                    }.pickerStyle(.segmented).labelsHidden()
                }
                ScrollView {
                    VStack(alignment:.leading,spacing:9) {
                        if model.logs || logOnly {
                            rows(result.log)
                        } else {
                            if !result.failures.isEmpty {
                                Label("Başarısız işlemler",systemImage:"exclamationmark.triangle.fill").font(.headline).foregroundStyle(.orange)
                                rows(result.failures)
                            }
                            if !result.left.isEmpty {
                                Text("Yeniden taramada bulunanlar").font(.headline)
                                rows(result.left)
                            } else if result.failures.isEmpty {
                                Label("Seçilen öğeler için hata bildirilmedi.",systemImage:"checkmark.circle").foregroundStyle(Color.brand)
                            }
                            if !result.kept.isEmpty {
                                Text("Bilerek bırakılanlar").font(.headline)
                                rows(result.kept)
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding()
                }.surface()
                if result.loginFailed || result.noClassicLogin {
                    HStack {
                        if result.loginFailed {
                            Text("Oturum açma kayıtlarını denetleyin.").foregroundStyle(.orange)
                        } else {
                            Text("System Events’te eşleşen klasik kayıt bulunmadı.").font(.callout).foregroundStyle(.secondary)
                        }
                        Button("Oturum Açma Öğeleri") { model.settings("com.apple.LoginItems-Settings.extension") }
                    }
                }
                if result.tccFailed {
                    Text("Bazı izinler sıfırlanamadı. Sistem Ayarları’nda denetleyin.").foregroundStyle(.orange)
                    HStack {
                        let all = result.failedServices.contains("All")
                        if all || result.failedServices.contains("Accessibility") {
                            Button("Erişilebilirlik") { model.settings("com.apple.preference.security?Privacy_Accessibility") }
                        }
                        if all || result.failedServices.contains("ListenEvent") {
                            Button("Giriş İzleme") { model.settings("com.apple.preference.security?Privacy_ListenEvent") }
                        }
                        if all { Button("Tam Disk Erişimi") { model.settings("com.apple.preference.security?Privacy_AllFiles") } }
                    }
                }
                HStack { Text("~/Library/Logs/Kanirtgec.log").font(.caption).foregroundStyle(.secondary); Spacer()
                    Button("Bitti") { dismiss() }.keyboardShortcut(.defaultAction) }
            }.padding(24).frame(width:630,height:510)
        }
    }
}
