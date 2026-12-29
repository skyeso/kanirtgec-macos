import Foundation
import Carbon

struct LoginEntry: Hashable, Codable {
    let name: String
    let path: String
    var label: String { path.isEmpty ? name : path }
}

extension SystemRunner {
    static let loginScript = """
    on manageentries(shouldRemove, wantedName, wantedPath)
        set outputRows to {}
        tell application id "com.apple.systemevents"
            repeat with i from (count of login items) to 1 by -1
                set entryName to name of login item i
                if entryName is missing value then set entryName to ""
                set entryPath to ""
                try
                    set rawPath to path of login item i
                    if rawPath is not missing value then set entryPath to rawPath as text
                on error errText number errNum
                    if errNum is not -1728 then error errText number errNum
                end try
                if shouldRemove then
                    considering case, diacriticals, punctuation, white space and hyphens
                        if entryName is wantedName and entryPath is wantedPath then delete login item i
                    end considering
                else
                    set end of outputRows to {entryName, entryPath}
                end if
            end repeat
        end tell
        return outputRows
    end manageentries
    """

    func loginItems(removing target:LoginEntry?) throws -> [LoginEntry] {
        if !Thread.isMainThread { return try DispatchQueue.main.sync { try loginItems(removing:target) } }
        guard let script = NSAppleScript(source:Self.loginScript) else { throw CocoaError(.executableNotLoadable) }
        return try Self.runLoginScript(script,removing:target)
    }

    static func runLoginScript(_ script:NSAppleScript, removing target:LoginEntry?) throws -> [LoginEntry] {
        let event = NSAppleEventDescriptor(eventClass:AEEventClass(kASAppleScriptSuite),eventID:AEEventID(kASSubroutineEvent),
                                           targetDescriptor:nil,returnID:AEReturnID(kAutoGenerateReturnID),transactionID:AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string:"manageentries"),forKeyword:AEKeyword(keyASSubroutineName))
        let args = NSAppleEventDescriptor.list()
        args.insert(NSAppleEventDescriptor(boolean:target != nil),at:1)
        args.insert(NSAppleEventDescriptor(string:target?.name ?? ""),at:2)
        args.insert(NSAppleEventDescriptor(string:target?.path ?? ""),at:3)
        event.setParam(args,forKeyword:AEKeyword(keyDirectObject))
        var error: NSDictionary?
        let rows = script.executeAppleEvent(event,error:&error)
        if let error { throw NSError(domain:NSOSStatusErrorDomain,code:error[NSAppleScript.errorNumber] as? Int ?? -1) }
        guard rows.descriptorType == typeAEList else { throw CocoaError(.propertyListReadCorrupt) }
        return try (0..<rows.numberOfItems).map { i in
            guard let row = rows.atIndex(i+1), let name = row.atIndex(1)?.stringValue,
                  let path = row.atIndex(2)?.stringValue else { throw CocoaError(.propertyListReadCorrupt) }
            return LoginEntry(name:name,path:path)
        }
    }
}
