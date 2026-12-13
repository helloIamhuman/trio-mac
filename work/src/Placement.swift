import Foundation
import CoreGraphics

// The fit loop is independent of Accessibility so it can be verified with
// delayed, minimum-size and unresponsive windows without controlling other apps.
struct TileState {
    let frame:CGRect
    let fullscreen:Bool
    let minimized:Bool
}
protocol TileWindow:AnyObject {
    func snapshot()->TileState?
    var pid:pid_t {get}
    var minimum:CGSize {get set}
    var fullscreen:Bool {get}
    var invalid:Bool {get}
    var minimized:Bool {get}
    var frame:CGRect? {get}
    func mini(_ state:Bool)
    func raise()
    func put(_ rect:CGRect,force:Bool)->CGRect?
    func restore()
}
extension TileWindow {
    func snapshot()->TileState?{
        guard let frame else{return nil}
        return TileState(frame:frame,fullscreen:fullscreen,minimized:minimized)
    }
    var invalid:Bool {false}
    var minimized:Bool {false}
}
enum Placement {
    case ready(Arrangement)
    case waiting(String)
    case busy(String)
    case error(String)
}
final class WindowGroup {
    private var windows=[String:TileWindow]()
    private let discover:(pid_t,Bool)throws->TileWindow?
    private let settle:()->Void
    init(discover:@escaping (pid_t,Bool)throws->TileWindow?, settle:@escaping ()->Void={ Thread.sleep(forTimeInterval:0.065) }) {
        self.discover=discover;self.settle=settle
    }
    // Keep the same handles and original frames even if one read times out.
    // Inactive windows share the same footprint under the selected tab.
    func mounted(_ name:String)->TileWindow? {windows[name]}
    func forget(_ name:String){windows.removeValue(forKey:name)}
    func release(){
        for w in windows.values {w.restore()}
        windows.removeAll()
    }
    func arrange(_ layout:Arrangement,pids:[String:pid_t],fresh:Set<String>,frame:CGRect,raise:Bool)->Placement{
        let names=layout.selected
        var firstFrames=[String:CGRect]()
        for name in names {
            guard let pid=pids[name] else{return .waiting(name)}
            var initial:TileState?
            if let prior=windows[name] {
                if prior.pid != pid {windows[name]=nil}
                else if let state=prior.snapshot(){initial=state}
                else if prior.invalid {windows[name]=nil}
                else {return .busy(name)}
            }
            if windows[name]==nil {
                do {windows[name]=try discover(pid,fresh.contains(name))}
                catch {return .error(name+" · "+error.localizedDescription)}
            }
            guard let w=windows[name] else{return .waiting(name)}
            guard let state=initial ?? w.snapshot() else{return .busy(name)}
            if state.fullscreen{return .error("Exit full screen in "+name+" before arranging this window.")}
            if state.minimized {w.mini(false)}
            else {firstFrames[name]=state.frame}
        }
        let handles=names.compactMap{windows[$0]}
        func fit(_ desired:Arrangement)->Arrangement? {
            desired.fitted(size:frame.size,mins:handles.map(\.minimum))
        }
        func sizeHint()->String{
            for kind in SplitKind.allCases where kind.count==names.count && kind != layout.kind {
                var alt=layout;alt.layout(kind)
                if fit(alt) != nil {return "These windows need more room. Try “"+kind.rawValue+"” or a larger display."}
            }
            return "These windows need more room. Choose fewer apps or a larger display."
        }
        func aligned(_ actual:CGRect,_ r:CGRect)->Bool {
            abs(actual.minX-r.minX)<=3 && abs(actual.minY-r.minY)<=3 &&
            abs(actual.width-r.width)<=3 && abs(actual.height-r.height)<=3
        }
        for attempt in 0..<4 {
            guard let adjusted=fit(layout) else{return .error(sizeHint())}
            let rects=adjusted.plan(frame.size).slots.map{$0.offsetBy(dx:frame.minX,dy:frame.minY)}
            var pending=[Int]()
            for (i,w) in handles.enumerated(){
                let r=rects[i]
                let initial=attempt==0 ? firstFrames[names[i]] : nil
                if let before=initial ?? w.frame,aligned(before,r){continue}
                guard let actual=w.put(r,force:attempt>0) else{
                    if w.frame==nil {return .busy(names[i])}
                    return .error("Could not move "+names[i]+". Check window access and try again.")
                }
                if !aligned(actual,r) {pending.append(i)}
            }
            if !pending.isEmpty {settle()}
            var retry=false
            for i in pending {
                let w=handles[i],r=rects[i]
                // Some apps defer size updates. A stale original frame is not a measured minimum.
                guard let actual=w.frame else{return .busy(names[i])}
                if aligned(actual,r){continue}
                retry=true
                if attempt>=1 {
                    if actual.width>r.width+3 {w.minimum.width=max(w.minimum.width,actual.width)}
                    if actual.height>r.height+3 {w.minimum.height=max(w.minimum.height,actual.height)}
                }
            }
            if !retry {
                if raise {for w in handles.reversed(){w.raise()}}
                return .ready(adjusted)
            }
        }
        return .error(fit(layout)==nil ? sizeHint():"A window couldn’t move into place. Close any open dialog in the selected apps and try again.")
    }
}
