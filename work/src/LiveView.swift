import AppKit
import SwiftUI
import AVFoundation

private struct PreviewSurface:NSViewRepresentable {
    let layer:AVSampleBufferDisplayLayer
    func makeNSView(context:Context)->NSView{
        let view=NSView()
        view.layer=layer;view.wantsLayer=true
        return view
    }
    func updateNSView(_ view:NSView,context:Context){
        if view.layer !== layer {view.layer=layer}
    }
}

private struct LiveTile:View {
    let d:Desk
    let name:String
    @StateObject private var feed:LiveFeed
    @State private var manualPause=false
    @State private var hovered=false
    init(d:Desk,name:String,count:Int) {
        self.d=d;self.name=name
        _feed=StateObject(wrappedValue:LiveFeed(name,count:count))
    }
    private func direct(){Original.shared.enter(name,in:d)}
    private func visible()->Bool {
        guard let w=d.owner else{return false}
        return w.isVisible && !w.isMiniaturized && w.occlusionState.contains(.visible)
    }
    private func refresh(){
        guard !manualPause else{return}
        if visible() {feed.resume()}else{feed.suspend()}
    }
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:5){
                AppMark(name:name,size:19)
                Text(name).font(.system(size:12,weight:.semibold)).lineLimit(1)
                if feed.showing {
                    Label("Live",systemImage:"circle.fill").labelStyle(.iconOnly).font(.system(size:7)).foregroundStyle(Palette.mint)
                        .accessibilityLabel("Live view connected")
                }
                Spacer(minLength:2)
                if feed.showing || manualPause {
                    ToolButton(manualPause ? "play.fill":"pause.fill",manualPause ? "Resume "+name:"Pause "+name){
                        manualPause.toggle()
                        if manualPause {feed.stop()}else{feed.start()}
                    }
                }
                if #available(macOS 15.2,*) {
                    ToolButton("macwindow.badge.plus","Choose a "+name+" window"){manualPause=false;feed.pick()}
                }
                Button("Work in app"){direct()}.controlSize(.small).help("Use "+name+" with Direct tabs")
            }.padding(.horizontal,10).frame(height:38).background(Palette.surface)
            Line()
            ZStack{
                Palette.canvas
                if feed.showing {
                    PreviewSurface(layer:feed.display).allowsHitTesting(false)
                    Button(action:direct){
                        Color.clear.contentShape(Rectangle()).overlay(alignment:.bottom){
                            if hovered{
                                Label("Click to work in "+name,systemImage:"cursorarrow.click")
                                    .font(.system(size:12,weight:.medium)).padding(.horizontal,12).padding(.vertical,7)
                                    .background(.regularMaterial,in:Capsule()).padding(.bottom,14)
                            }
                        }
                    }.buttonStyle(.plain).onHover{hovered=$0}
                    .accessibilityLabel("Switch from live view to Direct "+name)
                }else{
                    VStack(spacing:9) {
                        if feed.loading {ProgressView().controlSize(.small)}
                        else {AppMark(name:name,size:32)}
                        Text(manualPause ? "Preview paused":feed.note).font(.callout).foregroundStyle(Palette.secondary)
                            .multilineTextAlignment(.center).lineLimit(3).frame(maxWidth:320)
                        if !feed.loading {
                            HStack{
                                if !manualPause && feed.choose {
                                    if #available(macOS 15.2,*) {Button("Choose window"){feed.pick()}.buttonStyle(.borderedProminent).tint(Palette.fill)}
                                }
                                Button(manualPause ? "Resume":"Retry"){manualPause=false;feed.reset()}
                            }
                        }
                    }.padding(10)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.clipShape(RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Palette.rule))
            .onAppear{if !manualPause {feed.appear(visible:visible())}}
            .onDisappear{feed.stop()}
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didChangeOcclusionStateNotification)){note in
                guard let w=note.object as? NSWindow,w===d.owner else{return}
                refresh()
            }
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.willCloseNotification)){note in
                if let w=note.object as? NSWindow,w===d.owner {feed.stop()}
            }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.willSleepNotification)){_ in feed.suspend()}
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.sessionDidResignActiveNotification)){_ in feed.suspend()}
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)){_ in refresh()}
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.sessionDidBecomeActiveNotification)){_ in refresh()}
    }
}

struct LiveWorkspace:View {
    let d:Desk
    @ObservedObject var original:Original
    @ObservedObject var stage=Stage.shared
    var body:some View {
        VStack(spacing:0){
            Line()
            GeometryReader{g in
                let layout=stage.arrangement.inWindow(g.size)
                let plan=layout.plan(g.size)
                ZStack(alignment:.topLeading) {
                    ForEach(plan.slots.indices,id:\.self){i in
                        let frame=plan.slots[i]
                        let name=layout.order[i]
                        LiveTile(d:d,name:name,count:layout.kind.count)
                            .id(name+"-"+String(layout.kind.count))
                            .frame(width:frame.width,height:frame.height).position(x:frame.midX,y:frame.midY)
                    }
                    ForEach(plan.grips){grip in GripView(stage:stage,grip:grip,size:g.size)}
                }
            }.padding(.horizontal,10).padding(.top,8)
            HStack(spacing:7){
                Label("Live view",systemImage:"eye").fontWeight(.semibold).foregroundStyle(Palette.mint)
                Text("View only  ·  No audio or saved video  ·  Click a window to take control in Direct").lineLimit(1)
                Spacer()
                Button("Stop live view"){original.back(d)}.buttonStyle(.link).keyboardShortcut(.escape,modifiers:[])
            }.font(.system(size:11.5)).foregroundStyle(Palette.secondary).padding(.horizontal,15).frame(height:34)
        }.background(Palette.canvas)
    }
}
