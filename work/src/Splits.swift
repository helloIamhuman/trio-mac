import Foundation
import CoreGraphics

enum SplitKind:String,CaseIterable,Codable,Identifiable {
    case single="Single",pair="Side by side",stack="Stacked",triple="Three columns",rows="Three rows",left="Large left",right="Large right",top="Large top",bottom="Large bottom"
    var id:String {rawValue}
    var count:Int {switch self {case .single:return 1;case .pair,.stack:return 2;default:return 3}}
    var vertical:Bool{self == .pair || self == .triple || self == .left || self == .right}
    var positions:[String]{
        switch self{
        case .single:return ["App"]
        case .pair:return ["Left","Right"]
        case .stack:return ["Top","Bottom"]
        case .triple:return ["Left","Middle","Right"]
        case .rows:return ["Top","Middle","Bottom"]
        case .left:return ["Left","Top right","Bottom right"]
        case .right:return ["Right","Top left","Bottom left"]
        case .top:return ["Top","Lower left","Lower right"]
        case .bottom:return ["Bottom","Upper left","Upper right"]
        }
    }
}
struct Grip:Identifiable {
    var id:Int
    var rect:CGRect
    var vertical:Bool
}
struct SplitPlan {
    var slots:[CGRect]
    var grips:[Grip]
}
struct Arrangement:Codable,Equatable {
    var kind:SplitKind = .pair
    var order=["Codex","Antigravity","DeepSeek"]
    var a:CGFloat=0.5
    var b:CGFloat=0.5
    var selected:[String]{Array(order.prefix(kind.count))}
    mutating func layout(_ value:SplitKind){
        kind=value;balance()
    }
    mutating func balance(){
        a=kind == .triple || kind == .rows ? 1/3 : 0.5
        b=kind == .triple || kind == .rows ? 2/3 : 0.5
    }
    mutating func assign(_ name:String,to slot:Int){
        guard let i=order.firstIndex(of:name),order.indices.contains(slot) else{return}
        order.swapAt(i,slot)
    }
    mutating func rotate(){if kind.count>1 {let first=order.removeFirst();order.insert(first,at:kind.count-1)}}
    mutating func adjust(grip:Int,amount:CGFloat) {
        let triple=kind == .triple || kind == .rows
        if grip==0{a=max(triple ? 0.16:0.23,min(a+amount,triple ? b-0.16:0.77))}
        else {b=min(triple ? 0.84:0.77,max(b+amount,triple ? a+0.16:0.23))}
    }
    // Keep the pane menu and enough terminal columns visible even at an extreme drag.
    func inWindow(_ size:CGSize)->Arrangement{
        let width=min(228,max(1,floor((size.width-20)/3)))
        let height=min(162,max(1,floor((size.height-20)/3)))
        let required=Array(repeating:CGSize(width:width,height:height),count:kind.count)
        return fitted(size:size,mins:required) ?? self
    }
    func plan(_ size:CGSize,gap:CGFloat=10)->SplitPlan {
        let whole=CGRect(origin:.zero,size:size)
        var grips=[Grip]()
        func split(_ r:CGRect,_ vertical:Bool,_ pos:CGFloat)->(CGRect,CGRect) {
            let origin=vertical ? r.minX:r.minY
            let end=vertical ? r.maxX:r.maxY
            let coord=round(pos*(vertical ? size.width:size.height))
            let thick=min(gap,max(0,end-origin))
            let x=max(origin,min(end-thick,coord-thick/2))
            let parts=r.divided(atDistance:x-origin,from:vertical ? .minXEdge:.minYEdge)
            let rest=parts.remainder.divided(atDistance:thick,from:vertical ? .minXEdge:.minYEdge)
            grips.append(Grip(id:grips.count,rect:rest.slice,vertical:vertical))
            return (parts.slice,rest.remainder)
        }
        if kind == .single{return SplitPlan(slots:[whole],grips:[])}
        let v=kind.vertical
        let (first,second)=split(whole,v,a)
        if kind.count==2 {return SplitPlan(slots:[first,second],grips:grips)}
        let majorFirst=kind != .right && kind != .bottom
        let same=kind == .triple || kind == .rows
        let (one,two)=split(majorFirst ? second : first,same ? v:!v,b)
        return SplitPlan(slots:[majorFirst ? first : second,one,two],grips:grips)
    }
    // Accommodate a provider's measured minimums while keeping the user's chosen order.
    func fitted(size:CGSize,mins:[CGSize],gap:CGFloat=10)->Arrangement? {
        guard mins.count>=kind.count,size.width>0,size.height>0 else{return nil}
        var x=self
        let v=kind.vertical
        let total=v ? size.width:size.height
        let cross=v ? size.height:size.width
        let axis=mins.map{v ? $0.width:$0.height}
        let other=mins.map{v ? $0.height:$0.width}
        func bound(_ p:CGFloat,_ lo:CGFloat,_ hi:CGFloat)->CGFloat{max(lo,min(hi,p))}
        switch kind {
        case .single:break
        case .pair,.stack:
            x.a=bound(a,(axis[0]+gap/2)/total,1-(axis[1]+gap/2)/total)
        case .triple,.rows:
            x.a=bound(a,(axis[0]+gap/2)/total,1-(axis[1]+axis[2]+1.5*gap)/total)
            x.b=bound(b,x.a+(axis[1]+gap)/total,1-(axis[2]+gap/2)/total)
        default:
            let big=axis[0],small=max(axis[1],axis[2]),rev=kind == .right || kind == .bottom
            x.a=bound(a,((rev ? small:big)+gap/2)/total,1-((rev ? big:small)+gap/2)/total)
            x.b=bound(b,(other[1]+gap/2)/cross,1-(other[2]+gap/2)/cross)
        }
        let frames=x.plan(size,gap:gap).slots
        for (i,f) in frames.enumerated() where f.width+1<mins[i].width || f.height+1<mins[i].height{return nil}
        return x
    }
}
