import AppKit
import SwiftUI

enum Palette {
    static func color(_ light:Int,_ dark:Int)->Color {
        Color(nsColor:NSColor(name:nil){appearance in
            let x=appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat(x>>16&255)/255,green:CGFloat(x>>8&255)/255,blue:CGFloat(x&255)/255,alpha:1)
        })
    }
    static let canvas=color(0xFAFAFC,0x17181C)
    static let surface=color(0xFFFFFF,0x212329)
    static let raised=color(0xFFFFFF,0x2D3038)
    static let subtle=color(0xEEF0F6,0x25272F)
    static let ghost=color(0xE9ECF4,0x31343C)
    static let rule=Color.primary.opacity(0.095)
    static let secondary=color(0x596070,0xB0B4C2)
    static let muted=color(0x646B7B,0x979DAE)
    static let accent=color(0x5254CB,0xA8A8FF)
    static let fill=color(0x5658D5,0x6263D5)
    static let mint=color(0x007866,0x51D6B5)
    static let iris=color(0x7840B9,0xC1A0FF)
    static let ocean=color(0x1962CE,0x74AEFF)
    static let amber=color(0xAC5206,0xFFAA68)
    static let rose=color(0xB12260,0xFF87AC)
    static func ink(_ name:String)->Color{
        switch name {
        case "Codex","Efficiency":return mint
        case "Antigravity","Serious","Gemini":return iris
        case "DeepSeek","Balanced":return ocean
        case "Claude & GPT":return amber
        case "All Out":return rose
        default:return accent
        }
    }
}
let blue=Palette.accent
struct Logo:View {
    var size:CGFloat=28
    var body:some View{
        HStack(spacing:size*0.09){
            ForEach(0..<3,id:\.self){i in
                Capsule().fill([Palette.iris,Palette.mint,Palette.ocean][i].gradient).frame(width:size*0.19,height:size*(i==1 ? 0.90:0.56))
            }
        }.rotationEffect(.degrees(23)).frame(width:size,height:size)
    }
}
struct AppMark:View {
    let name:String
    var size:CGFloat=24
    var body:some View {
        Group{
            if let icon=icons[name] {
                Image(nsImage:icon).resizable().interpolation(.high).aspectRatio(contentMode:.fit)
            }else if name=="Team" {Logo(size:size*0.82)}
            else {
                Image(systemName:name=="Gemini" ? "sparkle" : name=="Claude & GPT" ? "sun.max.fill" : "person.fill").resizable().scaledToFit().padding(size*0.17).foregroundStyle(Palette.ink(name))
            }
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
struct HoverButton:ButtonStyle {
    var active=false
    var tint=Palette.accent
    var pad:CGFloat=6
    var radius:CGFloat=8
    func makeBody(configuration:Configuration)->some View {
        Interactive(content:configuration.label,down:configuration.isPressed,active:active,tint:tint,pad:pad,radius:radius)
    }
    private struct Interactive:View {
        let content:ButtonStyleConfiguration.Label
        let down:Bool
        let active:Bool
        let tint:Color
        let pad:CGFloat
        let radius:CGFloat
        @State private var over=false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduced
        var body:some View{
            content.padding(pad)
                .foregroundStyle(active ? tint : Color.primary)
                .background(RoundedRectangle(cornerRadius:radius,style:.continuous).fill(active ? tint.opacity(down ? 0.23:0.14) : Color.primary.opacity(down ? 0.13:over && enabled ? 0.065:0)))
                .contentShape(Rectangle()).opacity(enabled ? 1:0.40)
                .onHover{over=$0}
                .animation(reduced ? nil:.easeOut(duration:0.13),value:over)
                .animation(reduced ? nil:.easeOut(duration:0.1),value:down)
        }
    }
}
struct ToolButton:View {
    let icon:String
    let tip:String
    var active=false
    var action:()->Void
    init(_ symbol:String,_ hint:String,active:Bool=false,action:@escaping()->Void){
        icon=symbol;tip=hint;self.active=active;self.action=action
    }
    var body:some View{
        Button(action:action){Image(systemName:icon).font(.system(size:14,weight:.medium)).frame(width:18,height:18)}
        .buttonStyle(HoverButton(active:active)).help(tip).accessibilityLabel(tip)
    }
}
struct SectionCaption:View {
    let title:String
    init(_ title:String){self.title=title}
    var body:some View{Text(title.uppercased()).font(.system(size:10,weight:.semibold)).tracking(1.1).foregroundStyle(Palette.muted)}
}
struct KeyCap:View {
    let key:String
    init(_ key:String){self.key=key}
    var body:some View {
        Text(key).font(.system(size:11,weight:.medium)).foregroundStyle(Palette.secondary).padding(.horizontal,5).padding(.vertical,2)
            .background(.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).stroke(Palette.rule,lineWidth:0.7))
    }
}
struct Line:View{
    var body:some View{Rectangle().fill(Palette.rule).frame(height:1)}
}
struct WindowProbe:NSViewRepresentable {
    let update:(NSWindow)->Void
    func makeNSView(context:Context)->NSView{Probe(action:update)}
    func updateNSView(_ view:NSView,context:Context){}
    final class Probe:NSView {
        let action:(NSWindow)->Void
        init(action:@escaping(NSWindow)->Void){self.action=action;super.init(frame:.zero)}
        required init?(coder:NSCoder){fatalError()}
        override func viewDidMoveToWindow(){if let window{DispatchQueue.main.async{self.action(window)}}}
    }
}
