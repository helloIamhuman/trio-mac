import AppKit
import ApplicationServices

/// Subscriptions are installed on the placement queue. Only the source on the
/// main run loop calls back. No process polling or event tap is involved.
final class WindowEvents {
    let observer:AXObserver
    let pid:pid_t
    let window:AXUIElement
    private let source:CFRunLoopSource
    init?(_ handle:WindowHandle) {
        var ref:AXObserver?
        let status=AXObserverCreate(handle.pid,{ observer,element,event,_ in
            Original.shared.notice(from:observer,element:element,event:event as String)
        },&ref)
        guard status == .success,let ref else{return nil}
        self.observer=ref;pid=handle.pid;window=handle.window
        source=AXObserverGetRunLoopSource(ref)
        let alerts=[kAXMovedNotification,kAXResizedNotification,kAXWindowMovedNotification,
                    kAXWindowResizedNotification,kAXWindowMiniaturizedNotification,
                    kAXWindowDeminiaturizedNotification,kAXUIElementDestroyedNotification]
        for name in alerts {
            let result=AXObserverAddNotification(ref,handle.window,name as CFString,nil)
            if result == .cannotComplete || result == .invalidUIElement {break}
        }
        let app=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.25)
        AXObserverAddNotification(ref,app,kAXFocusedWindowChangedNotification as CFString,nil)
    }
    func start(){CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)}
    func stop(){CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes)}
    deinit {stop()}
}

extension WindowHandle {
    /// Only hide inactive tabs that are the sole standard window of their
    /// application. Additional documents and dialogs stay under user control.
    var soleWindow:Bool {
        let app=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.22)
        guard let list=Self.value(app,kAXWindowsAttribute) as? [AXUIElement] else{return false}
        return list.count==1 && CFEqual(list[0],window)
    }
    var foreground:Bool {
        let app=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.22)
        guard let focused=Self.value(app,kAXFocusedWindowAttribute),CFGetTypeID(focused)==AXUIElementGetTypeID() else{return true}
        return CFEqual(focused,window)
    }
}
