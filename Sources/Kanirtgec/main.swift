import AppKit
import SwiftUI
import Core

let args = CommandLine.arguments
if args.contains("--scan") {
    print(Kanirtgec.hunt().text)
    exit(0)
}
if args.dropFirst().first == "--yonetici" {
    Kanirtgec.privileged(args)
    exit(0)
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let model = Model()
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        func section(_ title:String,_ items:[(String,Selector,String)]) {
            let parent = menu.addItem(withTitle:title,action:nil,keyEquivalent:"")
            let child = NSMenu(title:title)
            parent.submenu = child
            for item in items { child.addItem(withTitle:item.0,action:item.1,keyEquivalent:item.2) }
        }
        section("Kanırtgeç",[("Kanırtgeç’i Gizle",#selector(NSApplication.hide(_:)),"h"),("Kanırtgeç’ten Çık",#selector(NSApplication.terminate(_:)),"q")])
        section("Dosya",[("Uygulama Seç…",#selector(browse),"o"),("Pencereyi Kapat",#selector(NSWindow.performClose(_:)),"w")])
        section("Düzen",[("Geri Al",Selector(("undo:")),"z"),("Kes",#selector(NSText.cut(_:)),"x"),("Kopyala",#selector(NSText.copy(_:)),"c"),("Yapıştır",#selector(NSText.paste(_:)),"v"),("Tümünü Seç",#selector(NSText.selectAll(_:)),"a")])
        NSApp.mainMenu = menu
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:1060,height:736),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title = "Kanırtgeç"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView:MainView(model:model))
        window.contentMinSize = NSSize(width:910,height:590)
        window.center()
        window.setFrameAutosaveName("Kanirtgec")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        Kanirtgec.prepareLog()
        model.checkPermissions(onLaunch:true)
        model.refresh()
    }
    @objc func browse() { model.choose() }
    func windowShouldClose(_ sender:NSWindow) -> Bool { !model.running }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply { model.running ? .terminateCancel : .terminateNow }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
