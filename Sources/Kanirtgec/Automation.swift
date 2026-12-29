import AppKit
import CoreServices
import Core

extension Model {
    func checkPermissions(onLaunch:Bool = false) {
        fullAccess = Kanirtgec.fullAccess
        guard !checkingAutomation else { return }
        checkingAutomation = true
        let id = "com.apple.systemevents"
        func checkTarget() {
            DispatchQueue.global(qos:.userInitiated).async {
                let target = NSAppleEventDescriptor(bundleIdentifier:id)
                let status = AEDeterminePermissionToAutomateTarget(target.aeDesc,typeWildCard,typeWildCard,onLaunch)
                DispatchQueue.main.async {
                    self.automationAllowed = status == noErr
                    self.checkingAutomation = false
                }
            }
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty {
            checkTarget()
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        let url = URL(fileURLWithPath:"/System/Library/CoreServices/System Events.app")
        NSWorkspace.shared.openApplication(at:url,configuration:config) { app,_ in
            DispatchQueue.main.async {
                if app != nil { checkTarget() }
                else { self.automationAllowed = false; self.checkingAutomation = false }
            }
        }
    }
}
