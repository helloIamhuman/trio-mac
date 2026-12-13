import Foundation
import CoreGraphics

/// Native windows speak global, top-down accessibility coordinates. The rail
/// and its dividers are ordinary AppKit panels in bottom-up screen coordinates.
enum DirectGeometry {
    static let height:CGFloat=44
    static let gap:CGFloat=2
    static var reserve:CGFloat {height+gap}
    static func body(in host:CGRect)->CGRect {
        CGRect(x:host.minX,y:host.minY,width:host.width,height:max(0,host.height-reserve)).integral
    }
    static func strip(above rect:CGRect,visible:CGRect)->CGRect? {
        guard visible.width>=310,visible.height>=height,rect.intersects(visible) else{return nil}
        let width=min(visible.width,max(310,rect.width))
        let x=min(max(visible.minX,rect.minX),visible.maxX-width)
        if rect.maxY+reserve<=visible.maxY+2 {
            return CGRect(x:x,y:min(rect.maxY+gap,visible.maxY-height),width:width,height:height).integral
        }
        if rect.minY-reserve>=visible.minY-2 {
            return CGRect(x:x,y:max(visible.minY,rect.minY-reserve),width:width,height:height).integral
        }
        // A manually maximised window has no spare strip. Never cover the
        // app's native traffic lights, toolbar, browser or text composer.
        return nil
    }
    static func fromAX(_ r:CGRect,ceiling:CGFloat)->CGRect {
        CGRect(x:r.minX,y:ceiling-r.maxY,width:r.width,height:r.height)
    }
    static func slots(_ layout:Arrangement,in rect:CGRect)->[CGRect]{
        layout.plan(rect.size).slots.map{$0.offsetBy(dx:rect.minX,dy:rect.minY)}
    }
    static func adjusted(_ arrangement:Arrangement,grip:Grip,start:CGPoint,point:CGPoint,size:CGSize)->Arrangement{
        var target=arrangement
        target.adjust(grip:grip.id,amount:grip.vertical ? (point.x-start.x)/max(size.width,1):(start.y-point.y)/max(size.height,1))
        return target
    }
}
