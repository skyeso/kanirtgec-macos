import SwiftUI
import UniformTypeIdentifiers
import Core

extension Color {
    static let paper = Color(nsColor:.controlBackgroundColor)
    static let canvas = Color(nsColor:.windowBackgroundColor)
    static let line = Color.primary.opacity(0.095)
    static let brand = Color(nsColor: NSColor(name:nil) { look in
        look.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ?
            NSColor(srgbRed:0.21,green:0.81,blue:0.73,alpha:1) :
            NSColor(srgbRed:0.025,green:0.47,blue:0.43,alpha:1)
    })
}
extension View {
    func surface(_ radius:CGFloat = 14) -> some View {
        background(Color.paper,in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(Color.line))
    }
}
struct Action:ButtonStyle {
    var danger = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.semibold)).foregroundStyle(.white)
            .padding(.horizontal,17).frame(height:35)
            .background(danger ? Color.red : Color(red:0.015,green:0.48,blue:0.43),in:RoundedRectangle(cornerRadius:9))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.38)
    }
}
struct MainView:View {
    @ObservedObject var model:Model
    var body:some View {
        ZStack {
            VStack(spacing:0) {
                HStack(spacing:10) {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:32,height:32)
                    Text("Kanırtgeç").font(.system(size:18,weight:.bold))
                    Spacer()
                    Picker("",selection:$model.hunter) {
                        Text("Uygulama Kaldır").tag(false)
                        Text("Eski Kalıntı Avcısı").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width:330).controlSize(.large)
                    Spacer()
                    Button { model.showLog = true } label: { Label("İşlem Günlüğü",systemImage:"clock.arrow.circlepath") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).disabled(model.result == nil)
                }.padding(.leading,80).padding(.trailing,23).frame(height:62)
                Divider()
                if !model.fullAccess || model.automationAllowed == false {
                    HStack(spacing:10) {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment:.leading,spacing:3) {
                            if !model.fullAccess { Text("Tam Disk Erişimi eksik. Bazı öğeler görünmeyebilir.") }
                            if model.automationAllowed == false { Text("Otomasyon (System Events) izni yok. Oturum açma kayıtlarına erişilemiyor.") }
                        }.font(.callout)
                        Spacer()
                        if !model.fullAccess {
                            Button("Tam Disk Erişimini Aç") { model.settings("com.apple.preference.security?Privacy_AllFiles") }
                        }
                        if model.automationAllowed == false {
                            Button("Otomasyonu Aç") { model.settings("com.apple.preference.security?Privacy_Automation") }
                        }
                        Button("Yeniden Denetle") { model.checkPermissions() }
                    }.padding(.horizontal,21).padding(.vertical,10).background(.orange.opacity(0.09))
                    Divider()
                }
                HStack(spacing:10) {
                    if let count = model.backgroundCount {
                        Label("Arka plan kayıtları · Bu oturumda \(count) kayıt okundu",systemImage:"checkmark.circle")
                            .foregroundStyle(Color.brand)
                    } else {
                        Text(model.backgroundFailed ? "Kayıtlar okunamadı. İzin verilmemiş olabilir." : "Arka plan kayıtları isteğe bağlıdır.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Arka Plan Kayıtlarını Tara (parola ister)") { model.scanBackground() }
                        .disabled(model.backgroundCount != nil)
                }.font(.callout).padding(.horizontal,21).frame(height:39)
                Divider()
                HStack(spacing:0) {
                    if !model.hunter { Sidebar(model:model).frame(width:294); Divider() }
                    VStack(spacing:0) {
                        if model.hunter { HuntControls(model:model); Divider() }
                        if let report = model.report {
                            Review(model:model,report:report).id(report.path ?? report.title)
                        } else if model.message.isEmpty {
                            Start(model:model)
                        } else { Spacer() }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.paper.opacity(0.47))
                }
            }.disabled(!model.message.isEmpty)
            if model.dropping {
                RoundedRectangle(cornerRadius:20).strokeBorder(Color.brand,style:StrokeStyle(lineWidth:3,dash:[10,6])).background(Color.brand.opacity(0.12)).padding(10)
            }
            if !model.message.isEmpty { Activity(model:model) }
        }
        .frame(minWidth:910,minHeight:590).background(Color.canvas).tint(Color.brand)
        .ignoresSafeArea(.container,edges:.top)
        .onDrop(of:[UTType.fileURL],isTargeted:$model.dropping) { providers in
            guard let first = providers.first, model.message.isEmpty else { return false }
            first.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier) { data,_ in
                guard let data, let url = URL(dataRepresentation:data,relativeTo:nil),url.isFileURL else { return }
                DispatchQueue.main.async { model.inspect(url.path) }
            }
            return true
        }
        .sheet(isPresented:$model.showResult) { Results(model:model,logOnly:false) }
        .sheet(isPresented:$model.showLog) { Results(model:model,logOnly:true) }
    }
}

struct SearchBox:View {
    @Binding var value:String
    var hint:String
    var body:some View {
        HStack {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField(hint,text:$value).textFieldStyle(.plain)
            if !value.isEmpty {
                Button { value = "" } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.tertiary) }.buttonStyle(.plain)
            }
        }.padding(.horizontal,10).frame(height:33).surface(9)
    }
}
struct Sidebar:View {
    @ObservedObject var model:Model
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Uygulamalar").font(.headline)
                Text("\(model.apps.count)").foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button { model.refresh() } label: { Image(systemName:"arrow.clockwise") }.help("Yenile")
            }.buttonStyle(.plain).padding(.horizontal,17).padding(.top,18)
            SearchBox(value:$model.search,hint:"Ad veya paket kimliği").padding(.horizontal,14)
            HStack {
                Button { model.bySize = false } label: { Text("Ad" + (!model.bySize ? " ↑" : "")) }
                Spacer()
                Button { model.bySize = true } label: { Text("Diskte" + (model.bySize ? " ↓" : "")) }
            }.font(.caption.weight(.medium)).buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal,20)
            if model.loading { ProgressView().controlSize(.small).frame(maxWidth:.infinity); Spacer() }
            else if model.apps.isEmpty { Text("Uygulama bulunamadı.").foregroundStyle(.secondary).padding(); Spacer() }
            else {
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(model.apps) { app in
                            Button { model.inspect(app.path) } label: {
                                HStack(spacing:10) {
                                    Image(nsImage:NSWorkspace.shared.icon(forFile:app.path)).resizable().frame(width:33,height:33)
                                    Text(app.name).lineLimit(1).truncationMode(.tail)
                                    Spacer(minLength:3)
                                    Text(model.sizes[app.path].map(sizeText) ?? (model.sizeUnavailable.contains(app.path) ? "Bilinmiyor" : "…")).font(.caption).foregroundStyle(.secondary).fixedSize()
                                }.padding(.horizontal,10).frame(height:47).contentShape(Rectangle())
                                    .background(model.selectedApp == app.path ? Color.brand.opacity(0.15) : .clear,in:RoundedRectangle(cornerRadius:9))
                            }.buttonStyle(.plain).help(app.path)
                        }
                    }.padding(.horizontal,9).padding(.bottom,10)
                }
            }
        }.frame(maxHeight:.infinity)
    }
}
struct HuntControls:View {
    @ObservedObject var model:Model
    var valid:Bool { model.query.trimmingCharacters(in:.whitespacesAndNewlines).count >= 3 }
    var body:some View {
        HStack(spacing:12) {
            Button { model.query = ""; model.hunt("") } label: { Label("Otomatik Tara",systemImage:"scope") }.buttonStyle(Action())
            Divider().frame(height:24).padding(.horizontal,5)
            SearchBox(value:$model.query,hint:"Uygulama adıyla ara · En az 3 karakter")
                .onSubmit { if valid { model.hunt(model.query) } }
            Button("Elle Ara") { model.hunt(model.query) }.controlSize(.large).disabled(!valid)
        }.padding(.vertical,17).padding(.horizontal,24)
    }
}
