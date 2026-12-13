import SwiftUI
import AppKit

struct SessionSlot:View {
    @ObservedObject var stage:Stage
    let name:String
    let folder:String
    let index:Int
    let width:CGFloat
    @ObservedObject var rack=SessionRack.shared
    var body:some View{
        let type=rack.preferred(name)
        if type == .chat {
            DirectPane(d:PaneHub.shared.get(name,folder),stage:stage,index:index)
                .id(PaneHub.key(name,folder))
        } else {
            let session=rack.get(name,folder,type)
            SessionPanel(stage:stage,session:session,index:index,width:width,kind:Binding(get:{rack.preferred(name)},set:{rack.use($0,for:name)}))
                .id(ObjectIdentifier(session))
        }
    }
}

struct SessionPanel:View{
    @ObservedObject var stage:Stage
    @ObservedObject var session:HarnessSession
    let index:Int
    let width:CGFloat
    @Binding var kind:Surface
    @State private var confirm=false
    @State private var closing=false
    private var name:String{session.name}
    private func select(_ item:Surface){
        kind=item
    }
    private func swap(_ other:String) {
        if stage.arrangement.kind == .single {stage.single(other)}
        else {stage.arrangement.assign(other,to:index);stage.change()}
    }
    private var selector:some View{
        Menu {
            ForEach(["Codex","Antigravity","DeepSeek"],id:\.self){item in
                Button{swap(item)}label:{
                    if item==name {Label(item,systemImage:"checkmark")}
                    else {Text(item+(stage.arrangement.selected.contains(item) ? "  ·  swap":""))}
                }
            }
        }label:{
            HStack(spacing:6){
                Text(name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                Image(systemName:"chevron.down").font(.caption2)
            }
        }.menuStyle(.borderlessButton).fixedSize().menuIndicator(.hidden)
            .accessibilityLabel("Switch "+name+" in this pane").help("Switch the harness in this pane")
    }
    @ViewBuilder private var sessionMenu:some View{
        Menu{
            Button{select(.chat)}label:{Label("Chat",systemImage:"bubble.left.and.text.bubble.right")}
            if name != "DeepSeek" {
                Button{select(.local)}label:{Label("Terminal",systemImage:kind == .local ? "checkmark":"terminal")}
                Button{select(.web)}label:{Label("Web app",systemImage:kind == .web ? "checkmark":"globe")}
            }
            Divider()
            if stage.arrangement.kind != .single {Button("Focus "+name){stage.single(name)}}
            if session.isSite {
                Button("Back"){session.browser?.goBack()}.disabled(session.browser?.canGoBack != true)
                Button("Reload"){session.reload()}
            }else{
                Button("Focus input"){session.focus()}
            }
            Divider()
            Button("Zoom in"){session.changeSize(by:1)}
            Button("Zoom out"){session.changeSize(by:-1)}
            Button("Actual size"){session.resetSize()}
            Divider()
            Button("Restart "+name+"…"){closing=false;confirm=true}
            if session.running {Button("End this session…"){closing=true;confirm=true}}
        }label:{Image(systemName:"ellipsis.circle").font(.system(size:14))}
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(name+" session options").help("Session, zoom and restart")
    }
    private var header:some View{
        HStack(spacing:6) {
            if width>180 {AppMark(name:name,size:23)}
            selector
            if session.loading {ProgressView().controlSize(.mini)}
            else if session.running && width>210 {
                Circle().fill(Palette.ink(name)).frame(width:6,height:6).help("Session running")
            }
            Spacer(minLength:1)
            if name != "DeepSeek" && width>437{
                HStack(spacing:2){
                    ForEach(Surface.allCases,id:\.self){item in
                        Button{select(item)}label:{
                            Text(item.rawValue).font(.system(size:11,weight:.medium)).padding(.horizontal,4)
                        }.buttonStyle(HoverButton(active:kind==item,tint:Palette.ink(name),pad:4,radius:6))
                            .help(item == .chat ? "Return to "+name+" chat":item == .local ? "Use the interactive local "+name+" CLI":"Open the "+name+" web app in this pane. Sign-in may be required.")
                            .accessibilityLabel(name+" "+item.rawValue)
                    }
                }.padding(2).background(Palette.subtle,in:RoundedRectangle(cornerRadius:8))
            }else if width>243 {
                if name=="DeepSeek" && width>367 {
                    Text("Local web").font(.caption).foregroundStyle(Palette.secondary)
                        .help("Use DeepSeek’s own workspace menu to choose its project.")
                }
                Button{select(.chat)}label:{Label("Chat",systemImage:"bubble.left").font(.caption)}.buttonStyle(HoverButton(pad:4))
                    .help("Return to "+name+" chat")
            }
            if stage.arrangement.kind != .single && width>260 {
                ToolButton("arrow.up.left.and.arrow.down.right","Focus "+name){stage.single(name)}
            }
            sessionMenu
        }.padding(.horizontal,width<200 ? 5:11).frame(height:42)
    }
    var body:some View {
        VStack(spacing:0){
            header
            Line()
            ZStack{
                if session.view != nil {
                    HostedSession(session:session,generation:session.generation)
                        .padding(session.isSite ? 0:7).frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                if session.loading {
                    HStack(spacing:12){ProgressView().controlSize(.small);Text("Opening "+name+"…").foregroundStyle(Palette.secondary)}
                        .frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.canvas)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(session.isSite ? Palette.canvas:Color(red:0.079,green:0.085,blue:0.104))
                .clipped()
            if !session.problem.isEmpty{
                HStack{
                    Text(session.problem).font(.caption).foregroundStyle(Palette.secondary).lineLimit(2)
                    Spacer()
                    if session.running && session.isSite {Button("Reload"){session.reload()}}
                    Button(session.running ? "Restart":"Start"){if session.running {closing=false;confirm=true}else{session.restart()}}
                }.padding(9)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(Palette.surface,in:RoundedRectangle(cornerRadius:13))
        .clipShape(RoundedRectangle(cornerRadius:13))
        .overlay(RoundedRectangle(cornerRadius:13).stroke(Palette.ink(name).opacity(0.25),lineWidth:1).allowsHitTesting(false))
        .onAppear{
            session.start()
            DispatchQueue.main.async {
                if PaneHub.shared.target==name {session.focus()}
            }
        }
        .confirmationDialog((closing ? "End ":"Restart ")+name+"?",isPresented:$confirm){
            Button(closing ? "End session":"Restart session",role:.destructive){
                if closing {session.closePane()}else{session.restart()}
            }
            Button("Cancel",role:.cancel){}
        }message:{Text("This ends work and clears unsent input in this pane. The other sessions stay open.")}
    }
}

struct Workbench:View{
    @ObservedObject var d:Desk
    @ObservedObject var stage:Stage
    @ObservedObject var rack=SessionRack.shared
    @ObservedObject var browser=BrowserShelf.shared
    @State private var layouts=false
    private var single:Bool{stage.arrangement.kind == .single}
    private var bar:some View {
        HStack(spacing:8){
            ToolButton("sidebar.left","Toggle sidebar"){d.sidebar.toggle()}
            Button{layouts.toggle()}label:{
                HStack(spacing:7){
                    SplitIcon(kind:stage.arrangement.kind)
                    Text(single ? "Split view":stage.arrangement.kind.rawValue).font(.system(size:13,weight:.medium))
                    Image(systemName:"chevron.down").font(.caption2)
                }
            }.buttonStyle(HoverButton(active:layouts,pad:7)).help("Choose a layout")
                .accessibilityLabel("Choose in-window layout")
                .popover(isPresented:$layouts){LayoutPalette(stage:stage){layouts=false}}
            if single {
                Button{stage.resumeSplit()}label:{Text("Last split").font(.callout)}.buttonStyle(HoverButton())
                    .help("Restore "+stage.lastSplit.selected.joined(separator:" + "))
            }else{
                ToolButton("arrow.left.arrow.right","Rotate panes"){stage.arrangement.rotate();stage.change()}
                ToolButton("equal","Balance panes"){stage.arrangement.balance();stage.change()}
            }
            Divider().frame(height:18)
            Button{d.library(.projects)}label:{
                HStack(spacing:5){
                    Image(systemName:"folder")
                    Text(d.paneRoot.isEmpty ? "Projects":URL(fileURLWithPath:d.paneRoot).lastPathComponent)
                        .font(.system(size:12.5,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    Image(systemName:"chevron.down").font(.caption2)
                }.frame(maxWidth:145,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(HoverButton()).disabled(deepWeb)
                .help(d.paneRoot.isEmpty ? "Choose a project or browse folders":"Project · "+d.paneRoot)
                .accessibilityLabel("Projects, "+Projects.short(d.paneRoot))
            if single,let name=stage.arrangement.selected.first {
                if name=="Codex"{
                    Button{browser.toggle(d)}label:{
                        Label("Browser",systemImage:"globe").font(.system(size:12,weight:.medium))
                    }.buttonStyle(HoverButton(active:browser.showing(d),tint:Palette.mint))
                    .help("Browse beside Codex and attach a page to the draft")
                    .accessibilityLabel("Browser beside Codex")
                }else{
                    Button{Original.shared.enter(name,in:d)}label:{
                        Label("Full "+name,systemImage:"macwindow").font(.system(size:12,weight:.medium))
                    }.buttonStyle(HoverButton()).help("Reuse the original "+name+" window")
                }
            }
            if !single {
                Button{Original.shared.release();d.desktopLayout=true}label:{
                    Label("Full apps",systemImage:"macwindow.on.rectangle").font(.system(size:12,weight:.medium))
                }.buttonStyle(HoverButton(tint:Palette.mint)).help("Fit your choice of original app windows under Trio’s split controls")
            }
            Button{Original.shared.watch(stage.arrangement,in:d)}label:{
                ViewThatFits(in:.horizontal) {
                    Label("Live view",systemImage:"rectangle.inset.filled").font(.system(size:12,weight:.medium)).fixedSize()
                    Image(systemName:"rectangle.inset.filled").font(.system(size:14))
                }
            }.buttonStyle(HoverButton()).help("Watch the original windows inside Trio without audio").accessibilityLabel("Live view")
            Spacer(minLength:0)
            ToolButton("rectangle.on.rectangle","Quick Codex"){QuickController.shared.toggle()}
            Button{d.native=false;d.google=false;if !d.running {d.setMode("Team")}}label:{
                Label(d.running ? "Run":"Collaboration",systemImage:"person.2.fill").font(.callout)
            }.buttonStyle(HoverButton())
            Menu{
                Button("Usage and reset times"){d.openQuota=true}
                Button("Access & permissions…"){d.openAccess=true}
                Button("How Trio works"){d.openInfo=true}
                Divider()
                Button("Choose folder…"){d.choose()}
                Button("Projects & chats…"){d.library(.codex)}
                Button("Direct tabs"){Original.shared.enterLayout(stage.arrangement,in:d)}
                Button("Live view of originals"){Original.shared.watch(stage.arrangement,in:d)}
                Button("Split full apps…"){Original.shared.release();d.desktopLayout=true}
                ForEach(stage.arrangement.selected,id:\.self){name in
                    Button("Open "+name+" separately"){d.open(name)}
                }
            }label:{Image(systemName:"ellipsis.circle").font(.system(size:14))}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Workspace options")
        }.padding(.horizontal,14).frame(height:52)
    }
    private var deepWeb:Bool {stage.arrangement.selected==["DeepSeek"] && rack.preferred("DeepSeek") == .web}
    var body:some View {
        VStack(spacing:0){
            bar
            if browser.showing(d),let _=browser.active{
                let pane=PaneHub.shared.get("Codex",d.paneRoot)
                HSplitView{
                    DirectPane(d:pane,stage:stage,index:0).id(PaneHub.key("Codex",d.paneRoot))
                        .frame(minWidth:310,idealWidth:432,maxWidth:.infinity,maxHeight:.infinity).padding(.trailing,4)
                    BrowserPanel(d:pane,main:d).frame(minWidth:333,idealWidth:550,maxWidth:.infinity,maxHeight:.infinity).padding(.leading,4)
                }.padding(.horizontal,11).padding(.bottom,11)
            }else{
            GeometryReader{g in
                let plan=stage.arrangement.inWindow(g.size).plan(g.size)
                ZStack(alignment:.topLeading){
                    ForEach(stage.arrangement.selected,id:\.self){name in
                        let i=stage.arrangement.order.firstIndex(of:name) ?? 0
                        if i < plan.slots.count{
                            let rect=plan.slots[i]
                            SessionSlot(stage:stage,name:name,folder:d.paneRoot,index:i,width:rect.width)
                                .frame(width:rect.width,height:rect.height)
                                .position(x:rect.midX,y:rect.midY)
                        }
                    }
                    ForEach(plan.grips){grip in GripView(stage:stage,grip:grip,size:g.size)}
                }
            }.padding(.horizontal,11).padding(.bottom,11)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.canvas)
        .onAppear{DispatchQueue.main.async{PaneHub.shared.focusActive(d)}}
        .onChange(of:stage.arrangement.selected){_,_ in DispatchQueue.main.async{PaneHub.shared.focusActive(d)}}
        .onChange(of:d.paneRoot){_,_ in DispatchQueue.main.async{PaneHub.shared.focusActive(d)}}
    }
}
