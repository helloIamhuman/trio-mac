import SwiftUI
import AppKit

private final class TabPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    init(title:String) {
        super.init(contentRect:NSRect(x:0,y:0,width:900,height:44),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        self.title=title
        isFloatingPanel=true;level = .floating;hidesOnDeactivate=false
        isReleasedWhenClosed=false;isExcludedFromWindowsMenu=true;animationBehavior = .none
        isOpaque=false;hasShadow=false;backgroundColor = .clear
        collectionBehavior=[.transient,.ignoresCycle,.fullScreenNone]
        isMovable=false
        setAccessibilityLabel(title)
    }
    func display(at rect:CGRect) {
        if frame != rect {setFrame(rect,display:true,animate:false)}
        if !isVisible {orderFrontRegardless()}
    }
}
private final class FirstClick<Content:View>:NSHostingView<Content>{
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override var mouseDownCanMoveWindow:Bool {false}
}

/// Dividers move locally as the pointer moves. Only mouseUp commits a single
/// new placement. Resizing an Electron window on every sample is expensive.
private final class DirectDivider:NSView {
    var initial=Arrangement()
    var grip=Grip(id:0,rect:.zero,vertical:true)
    var surface=CGRect.zero
    var ceiling:CGFloat=0
    var commit:((Arrangement)->Void)?
    private var start:CGPoint?
    private var candidate:Arrangement?
    var dragging:Bool {start != nil}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func resetCursorRects(){addCursorRect(bounds,cursor:grip.vertical ? .resizeLeftRight:.resizeUpDown)}
    override func draw(_ dirtyRect:NSRect){
        NSColor.windowBackgroundColor.setFill();bounds.fill()
        let r=grip.vertical ? CGRect(x:bounds.midX-1.5,y:bounds.midY-20,width:3,height:40):
            CGRect(x:bounds.midX-20,y:bounds.midY-1.5,width:40,height:3)
        (dragging ? NSColor.controlAccentColor:NSColor.tertiaryLabelColor).setFill()
        NSBezierPath(roundedRect:r,xRadius:2,yRadius:2).fill()
    }
    override func mouseDown(with event:NSEvent){
        if event.clickCount==2 {var a=initial;a.balance();commit?(a);return}
        start=NSEvent.mouseLocation;candidate=nil;needsDisplay=true
    }
    override func mouseDragged(with event:NSEvent){
        guard let start else{return}
        let next=DirectGeometry.adjusted(initial,grip:grip,start:start,point:NSEvent.mouseLocation,size:surface.size)
        guard let target=next.plan(surface.size).grips.first(where:{$0.id==grip.id}) else{return}
        candidate=next
        let rect=target.rect.offsetBy(dx:surface.minX,dy:surface.minY)
        window?.setFrame(DirectGeometry.fromAX(rect,ceiling:ceiling),display:true,animate:false)
    }
    override func mouseUp(with event:NSEvent){
        start=nil;needsDisplay=true
        if let candidate,candidate != initial {commit?(candidate)}
        candidate=nil
    }
}

/// Only a 44 pt strip plus the 10 pt gaps exist while a native app is in
/// use. There is no full-size backing window to steal a click or keyboard focus.
final class DirectChrome {
    private var bar:TabPanel?
    private var dividers=[TabPanel]()
    func hide(){
        bar?.orderOut(nil)
        for panel in dividers {panel.orderOut(nil)}
    }
    func show(d:Desk,owner:Original,plan:Arrangement,frame:CGRect,visible:CGRect,ceiling:CGFloat,grips:Bool=true){
        let surface=DirectGeometry.fromAX(frame,ceiling:ceiling)
        guard let target=DirectGeometry.strip(above:surface,visible:visible) else{hide();return}
        if bar==nil {
            let p=TabPanel(title:"Trio · Direct tabs")
            let root=FirstClick(rootView:OriginalBar(d:d,original:owner))
            root.sizingOptions=[]
            p.contentView=root;bar=p
        }
        bar?.display(at:target)
        let cuts=grips ? plan.plan(frame.size).grips:[]
        for (i,g) in cuts.enumerated(){
            if i>=dividers.count {
                let panel=TabPanel(title:"Trio · Resize split")
                let divider=DirectDivider()
                divider.commit={ [weak owner] next in owner?.resize(next) }
                panel.contentView=divider;dividers.append(panel)
            }
            let panel=dividers[i]
            guard let view=panel.contentView as? DirectDivider,!view.dragging else{continue}
            view.grip=g;view.surface=frame;view.initial=plan;view.ceiling=ceiling
            view.toolTip="Drag to resize on release. Double-click to balance."
            let r=g.rect.offsetBy(dx:frame.minX,dy:frame.minY)
            panel.display(at:DirectGeometry.fromAX(r,ceiling:ceiling))
            panel.invalidateCursorRects(for:view);view.needsDisplay=true
        }
        for p in dividers.dropFirst(cuts.count){p.orderOut(nil)}
    }
}

struct OriginalBar:View {
    let d:Desk
    @ObservedObject var original:Original
    var body:some View {
        GeometryReader{g in
            let wide=g.size.width>=820
            let medium=g.size.width>=566
            let narrow=g.size.width<415
            HStack(spacing:wide ? 6:2){
                Button{original.back(d,forget:true)}label:{
                    HStack(spacing:6){Logo(size:20);if medium {Text("Trio chat").font(.system(size:12.5,weight:.semibold))}}
                }.buttonStyle(HoverButton(pad:5)).accessibilityLabel("Trio chat").help("Return to chat inside Trio")
                Divider().frame(height:17)
                ForEach(["Codex","Antigravity","DeepSeek"],id:\.self){n in
                    let selected=original.name==n
                    let paired=original.selection.kind != .single && original.selection.selected.contains(n)
                    Button{original.select(n,in:d)}label:{
                        HStack(spacing:5){
                            AppMark(name:n,size:21)
                            if medium {Text(n).font(.system(size:12.5,weight:selected ? .semibold:.medium)).lineLimit(1)}
                            if paired {Circle().fill(Palette.ink(n)).frame(width:5,height:5)}
                        }.padding(.horizontal,wide ? 3:0)
                    }.buttonStyle(HoverButton(active:selected,tint:Palette.ink(n),pad:5))
                        .accessibilityLabel(selected ? n+" · "+original.status:"Switch to "+n).help(n)
                }
                Spacer(minLength:0)
                if original.name=="Codex" && g.size.width>=940 && !original.watching {
                    Button{original.focus(browser:true)}label:{
                        HStack(spacing:5){
                            Image(systemName:"globe")
                            Text(original.showBrowserTip ? "Press ⌘⇧B":"Browser  ⌘⇧B")
                                .font(.system(size:12,weight:.medium)).lineLimit(1)
                        }
                    }.buttonStyle(HoverButton(active:original.showBrowserTip,tint:Palette.mint))
                        .help("Focus ChatGPT, then use ⌘⇧B for its original browser")
                }
                if original.watching {
                    Button{original.enterLayout(Stage.shared.arrangement,in:d)}label:{
                        Label("Direct",systemImage:"cursorarrow.click").font(.system(size:12,weight:.semibold))
                    }.buttonStyle(HoverButton(active:true,tint:Palette.mint,pad:6))
                        .help("Work in the originals with native input, menus and shortcuts")
                }else {
                    Button{original.watch(original.selection,in:d)}label:{
                        HStack(spacing:5){ Image(systemName:"rectangle.inset.filled");if wide{Text("Live view").font(.system(size:12,weight:.medium))} }
                    }.buttonStyle(HoverButton(pad:6)).accessibilityLabel("Live view")
                        .help("Show these original windows inside Trio. View only, without audio.")
                }
                if wide {ToolButton("folder","Projects & chats"){original.leave();d.library(.projects)}}
                ToolButton("rectangle.split.2x1","Choose full app layout"){original.layouts(d)}
                if !narrow {ToolButton("person.2.fill","Collaboration"){original.team(d)}}
                if medium {ToolButton("rectangle.on.rectangle","Quick Codex"){QuickController.shared.toggle()}}
                if !original.watching && !narrow {ToolButton("arrow.clockwise","Refit original windows"){original.retry()}}
                ToolButton("arrow.up.left.and.arrow.down.right","Restore original window positions"){original.release()}
            }.padding(.horizontal,wide ? 11:5).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Palette.surface,in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Palette.rule))
        }.frame(height:DirectGeometry.height)
    }
}
