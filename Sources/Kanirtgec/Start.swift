import SwiftUI

struct Start:View {
    @ObservedObject var model:Model
    var body:some View {
        VStack(spacing:0) {
            Spacer()
            ZStack {
                Circle().fill(Color.brand.opacity(0.045)).frame(width:172,height:172)
                Circle().strokeBorder(Color.brand.opacity(0.3),style:StrokeStyle(lineWidth:1.2,dash:[3,6])).frame(width:158,height:158)
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:102,height:102).shadow(color:.black.opacity(0.08),radius:10,y:8)
                Image(systemName:model.hunter ? "magnifyingglass" : "arrow.down")
                    .font(.system(size:19,weight:.bold)).foregroundStyle(Color.brand).frame(width:39,height:39)
                    .background(Color.paper,in:Circle()).shadow(color:.black.opacity(0.1),radius:4,y:2).offset(x:41,y:35)
            }
            Text(model.hunter ? "Eski kalıntıları bulun" : "Bir uygulama seçin").font(.system(size:25,weight:.bold)).padding(.top,24)
            Text(model.hunter ? "Otomatik taramayı başlatın veya kaldırdığınız uygulamanın adını arayın." : "Soldaki listeden seçin veya bir .app paketini\nbu pencereye sürükleyin.")
                .font(.system(size:14)).multilineTextAlignment(.center).lineSpacing(4).foregroundStyle(.secondary).padding(.top,10)
            if model.hunter {
                HStack(spacing:24) {
                    Label("Kesin",systemImage:"circle.fill").foregroundStyle(.red)
                    Label("Şüpheli",systemImage:"circle.fill").foregroundStyle(.orange)
                    Label("Elle arama",systemImage:"magnifyingglass").foregroundStyle(Color.brand)
                }.font(.callout.weight(.semibold)).padding(.top,26)
            } else {
                Button { model.choose() } label: { Label("Finder’dan Seç",systemImage:"folder") }.buttonStyle(Action()).padding(.top,25)
            }
            Spacer()
            Label(model.hunter ? "Hiçbir öğe önceden seçilmez. Tümünü Seç yalnızca kesin sonuçları seçer." : "Önizleme sırasında hiçbir dosya değiştirilmez.",systemImage:"checkmark.shield")
                .font(.callout).foregroundStyle(.secondary).padding(.bottom,25)
        }.padding(.horizontal,25).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct Activity:View {
    @ObservedObject var model:Model
    var body:some View {
        ZStack {
            Color.black.opacity(0.16)
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(model.running ? (model.step == 5 ? "Yeniden taranıyor" : "İşlem sürüyor") : "Salt okunur tarama").font(.headline)
                }
                if model.running {
                    ProgressView(value:Double(model.step),total:5)
                    HStack { ForEach(Array(["Kapat","İzinler","Kaldır","Kayıt","Denetle"].enumerated()),id:\.offset) { i,title in
                        Text(title).font(.caption).foregroundStyle(i < model.step ? Color.brand : Color.secondary)
                        if i < 4 { Spacer() }
                    } }
                }
                Text(model.message).foregroundStyle(.secondary).lineLimit(3).truncationMode(.middle)
            }.padding(24).frame(width:420,alignment:.leading).surface().shadow(color:.black.opacity(0.13),radius:20,y:8)
        }
    }
}
