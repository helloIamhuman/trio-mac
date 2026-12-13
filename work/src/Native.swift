import SwiftUI
import AppKit
import ApplicationServices

// macOS keeps ownership of each provider's windows. Only touch window frames,
// minimization and stacking, never app contents, keystrokes or app data.
final class WindowHandle:TileWindow {
    var frame:CGRect? {Self.bounds(window)}
    var minimized:Bool {Self.value(window,kAXMinimizedAttribute) as? Bool == true}
    var invalid:Bool {
        var value:CFTypeRef?
        return AXUIElementCopyAttributeValue(window,kAXRoleAttribute as CFString,&value) == .invalidUIElement
    }
    let window:AXUIElement
    let pid:pid_t
    let original:CGRect
    let minimizeOnExit:Bool
    var minimum=CGSize(width:80,height:80)
    init(_ window:AXUIElement,pid:pid_t,rect:CGRect,minimized:Bool){
        self.window=window;self.pid=pid;original=rect;minimizeOnExit=minimized
    }
    static func value(_ obj:AXUIElement,_ attr:String)->CFTypeRef?{
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(obj,attr as CFString,&value) == .success else{return nil}
        return value
    }
    private static func unpack(_ p:CFTypeRef,_ s:CFTypeRef)->CGRect?{
        guard CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else{return nil}
        var xy=CGPoint.zero,wh=CGSize.zero
        guard AXValueGetValue(p as! AXValue,.cgPoint,&xy),AXValueGetValue(s as! AXValue,.cgSize,&wh),
              xy.x.isFinite,xy.y.isFinite,wh.width.isFinite,wh.height.isFinite,wh.width>0,wh.height>0 else{return nil}
        return CGRect(origin:xy,size:wh)
    }
    private static func batch(_ element:AXUIElement,_ keys:[String])->[AnyObject]?{
        var raw:CFArray?
        let status=AXUIElementCopyMultipleAttributeValues(element,keys as CFArray,[],&raw)
        guard status == .success,let values=raw as? [AnyObject],values.count==keys.count else{return nil}
        return values
    }
    static func bounds(_ element:AXUIElement)->CGRect?{
        if let values=batch(element,[kAXPositionAttribute,kAXSizeAttribute]),
           let frame=unpack(values[0],values[1]) {return frame}
        guard let p=value(element,kAXPositionAttribute),let s=value(element,kAXSizeAttribute) else{return nil}
        return unpack(p,s)
    }
    // One cross-process request in the common case. Some apps cannot batch
    // optional attributes, so keep the individual geometry path as a fallback.
    func snapshot()->TileState?{
        if let values=Self.batch(window,[kAXPositionAttribute,kAXSizeAttribute,"AXFullScreen",kAXMinimizedAttribute]),
           let f=Self.unpack(values[0],values[1]) {
            return TileState(frame:f,fullscreen:(values[2] as? Bool) ?? fullscreen,
                             minimized:(values[3] as? Bool) ?? minimized)
        }
        guard let frame else{return nil}
        return TileState(frame:frame,fullscreen:fullscreen,minimized:minimized)
    }
    static func find(pid:pid_t,fresh:Bool)throws ->WindowHandle? {
        try locate(pid:pid,fresh:fresh,regularOnly:false)
    }
    static func usable(pid:pid_t,fresh:Bool)throws ->WindowHandle? {
        try locate(pid:pid,fresh:fresh,regularOnly:true)
    }
    private static func locate(pid:pid_t,fresh:Bool,regularOnly:Bool)throws ->WindowHandle? {
        let app=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.35)
        let all=(value(app,kAXWindowsAttribute) as? [AXUIElement]) ?? []
        let candidates=all.filter {e in
            let role=value(e,kAXSubroleAttribute) as? String
            if regularOnly {
                guard let r=bounds(e),r.width>=450,r.height>=285 else{return false}
                if value(e,kAXModalAttribute) as? Bool == true {return false}
            }
            return role == nil || role == kAXStandardWindowSubrole || role == "AXUnknown"
        }
        guard let w=candidates.first(where:{value($0,kAXMainAttribute) as? Bool==true})
                ?? candidates.first(where:{value($0,kAXMinimizedAttribute) as? Bool != true})
                ?? candidates.first else{return nil}
        AXUIElementSetMessagingTimeout(w,0.38)
        if value(w,"AXFullScreen") as? Bool == true {throw Failure("Exit full screen in the selected app, then try again.")}
        guard let r=bounds(w),r.width>70,r.height>70 else{return nil}
        let mini=value(w,kAXMinimizedAttribute) as? Bool==true
        return WindowHandle(w,pid:pid,rect:r,minimized:fresh || mini)
    }
    func mini(_ state:Bool){
        if Self.value(window,kAXMinimizedAttribute) as? Bool != state {
            AXUIElementSetAttributeValue(window,kAXMinimizedAttribute as CFString,(state ? kCFBooleanTrue:kCFBooleanFalse))
        }
    }
    func raise(){AXUIElementPerformAction(window,kAXRaiseAction as CFString)}
    var fullscreen:Bool {Self.value(window,"AXFullScreen") as? Bool==true}
    func put(_ rect:CGRect,force:Bool=false)->CGRect?{
        let before=Self.bounds(window)
        guard let before else{return nil}
        if OriginalGeometry.aligned(before,rect){return before}
        var point=rect.origin,wh=rect.size
        guard let pos=AXValueCreate(.cgPoint,&point),let sz=AXValueCreate(.cgSize,&wh) else{return nil}
        let sizeChanged=force || before.size != wh
        if sizeChanged {AXUIElementSetAttributeValue(window,kAXSizeAttribute as CFString,sz)}
        if force || before.origin != point || sizeChanged {AXUIElementSetAttributeValue(window,kAXPositionAttribute as CFString,pos)}
        // A second resize is only useful when the first pass hit a display
        // boundary or the receiving app reported an outdated minimum.
        if sizeChanged && force {AXUIElementSetAttributeValue(window,kAXSizeAttribute as CFString,sz)}
        return Self.bounds(window)
    }
    func restore(){
        guard !fullscreen else{return}
        guard !invalid else{return}
        let keepMini=minimizeOnExit || minimized
        _=put(original,force:true)
        if keepMini {mini(true)}
    }
}
final class Stage:ObservableObject {
    static let shared=Stage()
    @Published var arrangement:Arrangement
    @Published var note=""
    @Published var setupNeeded = !AXIsProcessTrusted()
    @Published private(set) var lastSplit=Arrangement()
    init(){
        func read(_ key:String)->Arrangement?{
            guard let data=UserDefaults.standard.data(forKey:key),let value=try? JSONDecoder().decode(Arrangement.self,from:data),
               value.order.count==names.count,Set(value.order)==Set(names),value.a>0,value.a<1,value.b>0,value.b<1 else{return nil}
            return value
        }
        let current=read("arrangement") ?? Arrangement()
        arrangement=current
        lastSplit=current.kind.count>1 ? current : read("lastSplit") ?? Arrangement()
    }
    func persist(){
        guard let data=try? JSONEncoder().encode(arrangement) else{return}
        UserDefaults.standard.set(data,forKey:"arrangement")
        if arrangement.kind.count>1 {
            lastSplit=arrangement;UserDefaults.standard.set(data,forKey:"lastSplit")
        }
    }
    func single(_ name:String){
        if arrangement.kind != .single {persist()}
        arrangement.assign(name,to:0)
        arrangement.layout(.single)
        change()
    }
    func resumeSplit(){
        arrangement=lastSplit;change()
    }
    func choose(_ kind:SplitKind) {
        if arrangement.kind != kind {arrangement.layout(kind);change()}
    }
    func change(){
        note="";persist()
    }
    func drag(_ grip:Grip,from start:Arrangement,delta:CGSize,size:CGSize){
        var a=start
        a.adjust(grip:grip.id,amount:grip.vertical ? delta.width/max(1,size.width) : delta.height/max(1,size.height))
        arrangement=a
    }
    func finishDrag(){persist()}
    func access(){
        let key=kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        setupNeeded = !AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        if setupNeeded {NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)}
    }
}
