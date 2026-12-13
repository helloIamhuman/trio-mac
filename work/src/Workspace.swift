import SwiftUI
import AppKit

struct SplitIcon: View {
    let kind:SplitKind
    var large=false
    var body:some View {
        let size=large ? CGSize(width:50,height:34):CGSize(width:23,height:16)
        var layout=Arrangement()
        layout.layout(kind)
        let plan=layout.plan(size,gap:large ? 3:2)
        return ZStack(alignment:.topLeading){
            Color.clear
            ForEach(plan.slots.indices,id:\.self){i in
                let frame=plan.slots[i]
                RoundedRectangle(cornerRadius:large ? 3:1.8,style:.continuous)
                    .fill(.foreground.opacity(i==0 ? 0.95:0.54))
                    .frame(width:frame.width,height:frame.height)
                    .offset(x:frame.minX,y:frame.minY)
            }
        }.frame(width:size.width,height:size.height)
    }
}
struct AppPicker:View {
    @ObservedObject var stage:Stage
    let index:Int
    var compact:Bool=false
    var body:some View {
        let name=stage.arrangement.order[index]
        Menu {
            ForEach(names,id:\.self){item in
                Button{
                    stage.arrangement.assign(item,to:index);stage.change()
                } label:{
                    if item==name {Label(item,systemImage:"checkmark")}
                    else {Text(item+(stage.arrangement.selected.contains(item) ? "  ·  swap":""))}
                }
            }
        }label:{
            HStack(spacing:6){
                if compact {AppMark(name:name,size:20)}
                Text(name).font(.system(size:compact ? 12:14,weight:.semibold)).lineLimit(1)
                Image(systemName:"chevron.up.chevron.down").font(.system(size:10,weight:.semibold))
            }.foregroundStyle(Palette.ink(name))
            .padding(.horizontal,compact ? 7:13).frame(height:compact ? 30:36)
            .background(Palette.ink(name).opacity(0.1),in:RoundedRectangle(cornerRadius:9))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(stage.arrangement.kind.positions[index]+" app, "+name).help("Change "+stage.arrangement.kind.positions[index].lowercased()+(stage.arrangement.kind == .single ? "":" app"))
    }
}
struct LayoutPalette:View {
    @ObservedObject var stage:Stage
    let close:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            Text("Layout").font(.headline)
            LazyVGrid(columns:Array(repeating:GridItem(.fixed(103)),count:3),spacing:8){
                ForEach(SplitKind.allCases){kind in
                    Button{stage.choose(kind);close()}label:{
                        VStack(spacing:8){
                            SplitIcon(kind:kind,large:true)
                            Text(kind.rawValue).font(.system(size:11.5,weight:.medium))
                        }.frame(width:92,height:66)
                    }.buttonStyle(HoverButton(active:stage.arrangement.kind==kind,pad:5))
                    .accessibilityLabel(kind.rawValue)
                }
            }
            Line()
            Text("Drag a divider to resize. Double-click to balance.").font(.caption).foregroundStyle(Palette.secondary)
        }.padding(16).frame(width:360)
    }
}
struct GripView:View{
    @ObservedObject var stage:Stage
    let grip:Grip
    let size:CGSize
    @State private var start:Arrangement?
    @State private var hovering=false
    var body:some View{
        let v=grip.vertical
        ZStack {
            Color.clear
            Capsule().fill(hovering || start != nil ? Palette.accent:Palette.muted.opacity(0.53))
                .frame(width:v ? 4:38,height:v ? 38:4)
        }.frame(width:grip.rect.width,height:grip.rect.height).contentShape(Rectangle())
        .onHover{inside in
            hovering=inside
            if inside{(v ? NSCursor.resizeLeftRight:NSCursor.resizeUpDown).set()}
            else{NSCursor.arrow.set()}
        }
        .onTapGesture(count:2){stage.arrangement.balance();stage.change()}
        .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global).onChanged{value in
            if start==nil {start=stage.arrangement}
            if let start {stage.drag(grip,from:start,delta:value.translation,size:size)}
        }.onEnded{_ in start=nil;stage.finishDrag()})
        .accessibilityLabel("Resize split")
        .accessibilityAdjustableAction{dir in
            let offset:CGFloat=dir == .increment ? 0.04:-0.04
            stage.arrangement.adjust(grip:grip.id,amount:offset);stage.change()
        }
        .position(x:grip.rect.midX,y:grip.rect.midY)
    }
}
struct LayoutCanvas:View {
    @ObservedObject var stage:Stage
    var body:some View {
        GeometryReader{g in
            let plan=stage.arrangement.plan(g.size)
            ZStack(alignment:.topLeading){
                ForEach(plan.slots.indices,id:\.self){i in
                    let f=plan.slots[i]
                    let name=stage.arrangement.order[i]
                    let color=Palette.ink(name)
                    ZStack{
                        RoundedRectangle(cornerRadius:16).fill(Palette.surface)
                        RoundedRectangle(cornerRadius:16).fill(LinearGradient(colors:[color.opacity(0.08),color.opacity(0.018)],startPoint:.topLeading,endPoint:.bottomTrailing))
                        RoundedRectangle(cornerRadius:16).stroke(color.opacity(0.19))
                        if f.height>164 {
                            VStack{HStack{
                                Text(stage.arrangement.kind.positions[i]).font(.system(size:11,weight:.medium)).foregroundStyle(Palette.secondary)
                                Spacer()
                                Text(String(i+1)).font(.system(size:11,weight:.semibold,design:.rounded)).foregroundStyle(color).frame(width:21,height:21).background(color.opacity(0.10),in:Circle())
                            }.padding(14);Spacer()}
                        }
                        if f.height>114 && f.width>165{
                            VStack(spacing:10){
                                AppMark(name:name,size:min(66,f.height*0.32))
                                AppPicker(stage:stage,index:i)
                            }
                        }else{
                            AppPicker(stage:stage,index:i,compact:true)
                        }
                    }.frame(width:f.width,height:f.height).clipShape(RoundedRectangle(cornerRadius:16))
                    .position(x:f.midX,y:f.midY)
                }
                ForEach(plan.grips){grip in GripView(stage:stage,grip:grip,size:g.size)}
            }
        }
    }
}
struct NativeWorkspace:View{
    @ObservedObject var stage:Stage
    @ObservedObject var d:Desk
    @State private var palette=false
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:8){
                Button {
                    d.desktopLayout=false
                } label:{
                    HStack(spacing:5){Image(systemName:"chevron.left");Text("Back").fontWeight(.medium)}
                }.buttonStyle(HoverButton())
                Divider().frame(height:19)
                Button{palette.toggle()}label:{
                    HStack(spacing:6){SplitIcon(kind:stage.arrangement.kind);Text(stage.arrangement.kind.rawValue).fontWeight(.medium);Image(systemName:"chevron.down").font(.caption2)}
                }.buttonStyle(HoverButton(active:palette,pad:7))
                    .accessibilityLabel("Choose split layout").popover(isPresented:$palette){LayoutPalette(stage:stage){palette=false}}
                Spacer(minLength:0)
                if stage.arrangement.kind == .single {
                    Button{stage.resumeSplit()}label:{
                        HStack(spacing:6){SplitIcon(kind:stage.lastSplit.kind);Text("Last split")}
                    }.buttonStyle(HoverButton()).help("Restore your last split and apps")
                }
                ToolButton("arrow.left.arrow.right","Rotate apps"){stage.arrangement.rotate();stage.change()}.disabled(stage.arrangement.kind.count<2)
                ToolButton("equal","Equal sizes"){stage.arrangement.balance();stage.change()}.disabled(stage.arrangement.kind.count<2)
                ToolButton("rectangle.on.rectangle","Quick Codex"){QuickController.shared.toggle()}
            }.padding(.horizontal,16).frame(height:54)
            Group {
                Line()
                VStack(alignment:.leading,spacing:7){
                    Text("Split full apps").font(.system(size:24,weight:.semibold))
                    Text("Place the apps you want. Direct gives you native controls. Live view shows their windows inside Trio.").font(.callout).foregroundStyle(Palette.secondary)
                    HStack(spacing:4){
                        ForEach(SplitKind.allCases){kind in
                            Button {stage.choose(kind)}label:{SplitIcon(kind:kind).padding(4)}
                                .buttonStyle(HoverButton(active:stage.arrangement.kind==kind,pad:5))
                                .help(kind.rawValue).accessibilityLabel(kind.rawValue)
                        }
                        Spacer()
                        Button("Live view",systemImage:"rectangle.inset.filled"){Original.shared.watch(stage.arrangement,in:d)}
                            .controlSize(.large).help("View only · show the chosen windows inside Trio without audio")
                        Button(stage.setupNeeded ? "Set up Direct":"Open Direct",systemImage:stage.setupNeeded ? "accessibility":"arrow.up.left.and.arrow.down.right"){
                            if stage.setupNeeded {stage.access()}else{Original.shared.enterLayout(stage.arrangement,in:d)}
                        }.buttonStyle(.borderedProminent).controlSize(.large).tint(Palette.fill).keyboardShortcut(.return,modifiers:.command)
                    }.padding(.top,8)
                }.padding(.horizontal,20).padding(.vertical,17)
            }
            LayoutCanvas(stage:stage).padding(.horizontal,18).padding(.bottom,14)
            Group {
                if stage.setupNeeded{
                    HStack(spacing:10){
                        Image(systemName:"accessibility").font(.title3).foregroundStyle(Palette.accent)
                        Text("Allow Trio in Accessibility to position the original app windows. You can change this later.").font(.callout).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        Button("Open Settings"){stage.access()}
                        Button("Check again"){stage.setupNeeded = !AXIsProcessTrusted();if !stage.setupNeeded{stage.note=""}}
                    }.padding(12).background(Palette.accent.opacity(0.07),in:RoundedRectangle(cornerRadius:12)).padding(.horizontal,18)
                }
                HStack(spacing:6){
                    Image(systemName:stage.note.isEmpty ? "info.circle":"exclamationmark.circle")
                    Text(stage.note.isEmpty ? "Drag a divider to resize. Double-click to balance. Direct restores the original positions when you finish." : stage.note)
                        .font(.callout).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    Menu("Open directly"){
                        ForEach(stage.arrangement.selected,id:\.self){name in Button(name){d.open(name)}}
                    }.menuStyle(.borderlessButton).fixedSize()
                }.foregroundStyle(stage.note.isEmpty ? Palette.secondary:Palette.amber).padding(.horizontal,21).padding(.vertical,14)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.canvas)
        .onAppear{stage.setupNeeded = !AXIsProcessTrusted()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in stage.setupNeeded = !AXIsProcessTrusted()}
    }
}
