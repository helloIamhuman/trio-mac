import Foundation
import CoreGraphics
final class SimWindow:TileWindow {
    let pid:pid_t
    let original:CGRect
    let originalMini:Bool
    var minimum=CGSize(width:80,height:80)
    var actualMinimum=CGSize(width:100,height:100)
    var frame:CGRect?
    var held:CGRect?
    var miniaturized:Bool
    var fullscreen=false
    var minimized:Bool {miniaturized}
    var invalid=false
    var snapshots=0
    func snapshot()->TileState?{
        snapshots+=1
        guard let frame else{return nil}
        return TileState(frame:frame,fullscreen:fullscreen,minimized:minimized)
    }
    var moves=0
    var minimizations=0
    var deferred=false
    var stuck=false
    var readOnly=false
    var restores=0
    var raises=0
    init(_ n:pid_t,_ mini:Bool=false){
        self.pid=n;self.miniaturized=mini;self.originalMini=mini
        original=CGRect(x:100+Int(n),y:125,width:1035,height:644)
        frame=original
    }
    func mini(_ value:Bool){miniaturized=value;if value{minimizations+=1}}
    func raise(){raises+=1}
    func restore(){frame=original;miniaturized=originalMini;restores+=1}
    func put(_ rect:CGRect,force:Bool=false)->CGRect?{
        moves+=1
        if stuck {return frame}
        if readOnly {return nil}
        var f=rect
        f.size.width=max(f.width,actualMinimum.width);f.size.height=max(f.height,actualMinimum.height)
        if deferred {held=f} else {frame=f}
        return frame
    }
    func settle(){if let held {frame=held;self.held=nil}}
}
@main struct PlacementTests{
 static func main(){
    let a=SimWindow(1),b=SimWindow(2,true),c=SimWindow(3)
    let fakes=[a,b,c]
    let group=WindowGroup(discover:{pid,_ in fakes.first{$0.pid==pid}},settle:{fakes.forEach{$0.settle()}})
    let pids:[String:pid_t]=["Codex":1,"Antigravity":2,"DeepSeek":3]
    var layout=Arrangement()
    var frame=CGRect(x:-1570,y:83,width:1512,height:804)
    func run(_ map:[String:pid_t]?=nil,raise:Bool=true)->Placement {
        group.arrange(layout,pids:map ?? pids,fresh:[],frame:frame,raise:raise)
    }
    func validate(_ r:Placement)->Arrangement{
        guard case .ready(let result)=r else{fatalError("Failed placement \(r)")}
        let slots=result.plan(frame.size).slots
        for (i,name) in result.selected.enumerated(){
            let win=fakes[Int(pids[name]!)-1]
            precondition(!win.miniaturized && win.frame==slots[i].offsetBy(dx:frame.minX,dy:frame.minY))
        }
        return result
    }
    a.deferred=true
    var count=0
    for kind in SplitKind.allCases {
        layout.layout(kind)
        for _ in 0..<3 {
            layout.rotate()
            _=validate(run())
            count+=1
        }
    }
    layout=Arrangement()
    layout.layout(.single)
    _=validate(run())
    precondition(fakes.allSatisfy{!$0.miniaturized})
    layout.assign("DeepSeek",to:0)
    _=validate(run())
    precondition(fakes.allSatisfy{!$0.miniaturized})
    group.release()
    precondition(fakes.allSatisfy{$0.frame==$0.original && $0.miniaturized==$0.originalMini && $0.restores==1})
    layout=Arrangement()
    a.actualMinimum=CGSize(width:810,height:340)
    b.actualMinimum=CGSize(width:675,height:300)
    let adjusted=validate(run())
    precondition(adjusted.a>0.53 && adjusted.a<0.55)
    frame.size.width=1100
    if case .error(let message)=run(){precondition(message.contains("Stacked"))}else{fatalError("Should suggest a feasible alternative")}
    layout.layout(.stack);_=validate(run())
    group.release()
    frame.size.width=1550
    if case .waiting("Antigravity")=run(["Codex":1]){}else{fatalError("Missing process not reported")}
    b.fullscreen=true
    if case .error(let s)=run(){precondition(s.contains("full screen"))}else{fatalError("Do not move full screen windows")}
    b.fullscreen=false;b.readOnly=true
    if case .error(let s)=run(){precondition(s.contains("Could not move"))}else{fatalError("Expected error")}
    b.readOnly=false;group.release()
    b.stuck=true
    if case .error=run(){}else{fatalError("Unresponsive window")}
    group.release()
    precondition(fakes.allSatisfy{$0.frame==$0.original && $0.miniaturized==$0.originalMini})
    var discoveries=0
    let tabs=WindowGroup(discover:{pid,_ in discoveries+=1;return fakes.first{$0.pid==pid}},settle:{fakes.forEach{$0.settle()}})
    b.stuck=false
    layout.layout(.single)
    let reads=fakes.map(\.snapshots)
    let prior=fakes.map(\.moves)
    let raises=fakes.map(\.raises)
    for i in 0..<90 {
        let target=["Codex","DeepSeek","Antigravity"][i%3]
        layout.assign(target,to:0)
        _=validate(tabs.arrange(layout,pids:pids,fresh:[],frame:frame,raise:false))
        precondition(tabs.mounted(target) != nil)
    }
    precondition(discoveries==3 && fakes.allSatisfy{$0.minimizations==0})
    for (i,w) in fakes.enumerated(){precondition(w.moves-prior[i]<=1 && w.raises==raises[i] && w.snapshots-reads[i]==30)}
    let copy=c.frame
    c.frame=nil
    layout.assign("DeepSeek",to:0)
    guard case .busy("DeepSeek")=tabs.arrange(layout,pids:pids,fresh:[],frame:frame,raise:false)else{fatalError("Busy window reported closed")}
    c.frame=copy
    _=validate(tabs.arrange(layout,pids:pids,fresh:[],frame:frame,raise:false))
    precondition(discoveries==3)
    tabs.release()
    precondition(fakes.allSatisfy{$0.frame==$0.original && $0.miniaturized==$0.originalMini})
    print("Passed 90 direct switches with one state snapshot each, only 3 discoveries, no repeated moves, no minimizes, transient timeout recovery and restoration.")
    print("Passed",count,"layout/rotation simulations plus delayed resize, minimums, swap, restoration, absent, full-screen and unresponsive windows.")
 }
}
