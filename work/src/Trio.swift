import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SidebarItem:View {
    let name:String
    let sf:String
    var selected:Bool=false
    var native=false
    var pane:Int?
    let action:()->Void
    var body:some View{
        Button(action:action){
            HStack(spacing:9){
                if native{AppMark(name:name,size:23)}
                else{Image(systemName:sf).font(.system(size:15,weight:.medium)).frame(width:23,height:22).foregroundStyle(selected ? Palette.accent:Palette.secondary)}
                Text(name=="DeepSeek" ? "DeepSeek Harness":name).font(.system(size:13,weight:selected ? .semibold:.medium))
                Spacer(minLength:1)
                if let pane {
                    Text(String(pane)).font(.system(size:11,weight:.semibold,design:.rounded))
                        .frame(width:20,height:20).foregroundStyle(Palette.ink(name))
                        .background(Palette.ink(name).opacity(0.12),in:Circle())
                        .accessibilityLabel("Pane \(pane)")
                }else if native{Image(systemName:"chevron.right").font(.system(size:11)).foregroundStyle(Palette.muted)}
            }.frame(height:23).padding(.horizontal,3)
        }.buttonStyle(HoverButton(active:selected,tint:native ? Palette.ink(name):Palette.accent,pad:6,radius:9))
        .help(native ? "Use "+name+" in this window":name)
    }
}
struct Sidebar:View{
    @ObservedObject var d:Desk
    @ObservedObject var stage:Stage
    @ObservedObject var hub=PaneHub.shared
    @ObservedObject var rack=SessionRack.shared
    @State private var showingHidden=false
    @ObservedObject var original=Original.shared
    private var recent:[ThreadLog] {
        d.threads.filter{d.hiddenRecent.contains($0.id)==showingHidden || (!showingHidden && $0.status=="Running")}
    }
    private func switchTo(_ dest:String){
        d.google=dest=="Google"
        d.native=dest=="Apps";d.desktopLayout=false
        if dest=="Team" && !d.running {d.setMode("Team")}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:6){
                Logo(size:26)
                Text("Trio").font(.system(size:19,weight:.semibold,design:.rounded))
                Spacer()
                ToolButton("square.and.pencil","New conversation  ⌘N"){
                    if d.native {
                        if let pane=hub.current(d),!pane.running{pane.newChat();pane.focusComposer()}
                    }else{d.newChat();d.native=false}
                }.disabled((!d.native && d.running) || (d.native && hub.target.map{rack.preferred($0) != .chat}==true))
            }.padding(.horizontal,4).frame(height:52)
            VStack(spacing:2){
                SidebarItem(name:"Projects & chats",sf:"folder.badge.person.crop"){d.library(.projects)}
                SidebarItem(name:"Collaboration",sf:"person.2.fill",selected:!d.google && !d.native && d.mode=="Team"){switchTo("Team")}
                SidebarItem(name:"Split view",sf:"rectangle.split.2x1",selected:d.native && stage.arrangement.kind != .single){if stage.arrangement.kind == .single {stage.resumeSplit()};switchTo("Apps")}
                SidebarItem(name:"Google AI Pro",sf:"sparkles",selected:d.google){switchTo("Google")}
            }
            SectionCaption("Harnesses").padding(.top,15).padding(.bottom,6).padding(.leading,9)
            VStack(spacing:1){
                ForEach(["Codex","Antigravity","DeepSeek"],id:\.self){name in
                    let position=d.native && stage.arrangement.kind.count>1 ? stage.arrangement.selected.firstIndex(of:name).map{$0+1}:nil
                    SidebarItem(name:name,sf:"",selected:d.native && stage.arrangement.kind == .single && stage.arrangement.selected.first==name,native:true,pane:position){
                        if original.favorites.contains(name) && original.available {original.enter(name,in:d);return}
                        hub.focus(name)
                        stage.single(name)
                        stage.note="";switchTo("Apps")
                    }
                }
            }
            Button{
                original.enter("Codex",in:d,browser:true)
            }label:{
                HStack(spacing:9) {
                    Image(systemName:"globe").frame(width:23).foregroundStyle(Palette.mint)
                    Text("ChatGPT browser").font(.system(size:12.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.92).fixedSize()
                    Spacer(minLength:0)
                    Image(systemName:"macwindow").font(.system(size:11)).foregroundStyle(Palette.secondary)
                }.padding(.horizontal,3).frame(height:22)
            }.buttonStyle(HoverButton(pad:6)).help("Focus Full Codex, then press ⌘⇧B for the ChatGPT browser")
                .accessibilityLabel("Open ChatGPT browser")
            HStack{
                SectionCaption(showingHidden ? "Hidden":"Recent")
                Spacer()
                if !d.hiddenRecent.isEmpty {
                    Button(showingHidden ? "Back":"Hidden"){showingHidden.toggle()}.buttonStyle(.link).font(.caption)
                }
                if d.running {
                    Button{d.google=false;d.native=false}label:{Label("Running",systemImage:"waveform").font(.caption)}.buttonStyle(.link)
                }
            }.padding(.top,16).padding(.bottom,6).padding(.horizontal,9)
            ScrollView{
                LazyVStack(alignment:.leading,spacing:3){
                    if recent.isEmpty{
                        Text(showingHidden ? "No hidden chats":"No recent chats").font(.system(size:12)).foregroundStyle(Palette.muted).padding(.horizontal,9).padding(.vertical,6)
                    }
                    ForEach(recent){t in
                        Button{
                            if t.direct==true {hub.show(t,in:d)}
                            else {d.load(t);d.native=false}
                        } label:{
                            HStack(spacing:8){
                                if t.direct==true {AppMark(name:t.mode,size:18)}
                                else {Image(systemName:t.mode=="Team" ? "bubble.left.and.bubble.right":"bubble.left").foregroundStyle(Palette.muted).font(.system(size:12))}
                                VStack(alignment:.leading,spacing:3){
                                    Text(t.title).font(.system(size:12.5,weight:.medium)).lineLimit(1)
                                    if let job=hub.jobs.first(where:{$0.id==t.id}){
                                        Label(job.pending ? "Needs your input":"Working",systemImage:job.pending ? "hand.raised":"waveform").font(.caption).foregroundStyle(job.pending ? Palette.amber:Palette.ink(t.mode))
                                    }else{
                                        Text(t.root==SessionRack.shared.scratch ? "Trio workspace":URL(fileURLWithPath:t.root).lastPathComponent).font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
                                    }
                                }
                                Spacer(minLength:0)
                            }.padding(.horizontal,2)
                        }.buttonStyle(HoverButton(active:d.selected==t.id && !d.google && !d.native)).disabled((d.running && t.direct != true) || (t.direct==true && hub.jobs.contains(where:{$0.name==t.mode && $0.folder==t.root && $0.id != t.id}))).help(t.title)
                        .contextMenu{
                            Button(d.hiddenRecent.contains(t.id) ? "Show in Recent":"Hide from Recent"){
                                d.hideRecent(t.id,!d.hiddenRecent.contains(t.id))
                                if d.hiddenRecent.isEmpty {showingHidden=false}
                            }.disabled(t.status=="Running")
                        }
                    }
                }
            }.frame(minHeight:36)
            Line().padding(.top,5).padding(.bottom,10)
            Quotas(d:d)
        }.padding(.horizontal,13).padding(.bottom,13).frame(width:244).background(.regularMaterial)
    }
}
struct Welcome:View {
    @ObservedObject var d:Desk
    var solo:Bool{d.mode != "Team"}
    var helpers:[String] {
        if solo{return [d.mode]}
        return ["Serious","All Out"].contains(d.resolved) ? ["Antigravity","DeepSeek","Codex"]:["Antigravity","Codex"]
    }
    var body:some View{
        VStack(spacing:0){
            Spacer()
            HStack(spacing:-7){
                ForEach(helpers,id:\.self){name in
                    let tilt:Double=solo || name=="DeepSeek" ? 0:name=="Antigravity" ? -9:9
                    AppMark(name:name,size:58)
                        .padding(6)
                        .background(Palette.surface,in:RoundedRectangle(cornerRadius:21))
                        .overlay(RoundedRectangle(cornerRadius:21).stroke(Palette.rule,lineWidth:0.7))
                        .shadow(color:Palette.ink(name).opacity(0.13),radius:18,y:6)
                        .rotationEffect(.degrees(tilt)).offset(y:tilt==0 ? 0:4)
                }
            }.frame(height:84)
            Text(solo ? "Ask "+d.mode : "What are we building?").font(.system(size:28,weight:.semibold,design:.rounded)).tracking(-0.5)
                .padding(.top,21).padding(.bottom,8)
            Text(solo ? roles[d.mode] ?? "" : description).font(.system(size:14)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center).lineSpacing(3)
                .frame(maxWidth:460).fixedSize(horizontal:false,vertical:true)
            Spacer()
        }.padding(.horizontal,24).frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(RadialGradient(colors:[Palette.accent.opacity(0.045),.clear],center:.center,startRadius:20,endRadius:300))
    }
    private var description:String {
        switch d.resolved {
        case "Efficiency":return "Antigravity plans and checks. Codex makes the change and runs the tests."
        case "Serious":return "Codex and Antigravity plan and review together. DeepSeek lists files and tests. One repair round is available."
        case "All Out":return "An extra design check and up to two repair rounds. DeepSeek handles the file inventory."
        default:return d.profile=="Auto" ? "Antigravity assesses the task, then Trio shows the workflow, model and reasoning level before Codex starts." : "Two independent plans, one implementation and two reviews."
        }
    }
}
struct TeamColumns:View{
    @ObservedObject var d:Desk
    var body:some View{
        HSplitView{
            ForEach(names,id:\.self){name in
                VStack(spacing:0){
                    HStack(spacing:7){
                        AppMark(name:name,size:26)
                        Text(name).font(.headline)
                        Spacer()
                        if d.busy[name] != nil {ProgressView().controlSize(.mini)}
                    }.padding(13)
                    Line()
                    if d.thread==nil || d.thread?.items.contains(where:{$0.who==name}) != true && d.busy[name]==nil {
                        Spacer()
                        Image(systemName:name=="Antigravity" ? "point.3.connected.trianglepath.dotted":name=="Codex" ? "chevron.left.forwardslash.chevron.right":"list.bullet.rectangle").font(.system(size:21))
                            .foregroundStyle(Palette.ink(name)).frame(width:50,height:50).background(Palette.ink(name).opacity(0.10),in:RoundedRectangle(cornerRadius:15))
                        Text(roles[name]!).font(.system(size:15,weight:.semibold)).padding(.top,10)
                        if name=="DeepSeek"{Text("Serious and All Out only").font(.caption).foregroundStyle(Palette.secondary).padding(.top,5)}
                        Spacer()
                    }else{ChatStream(d:d,person:name,compact:true)}
                }.frame(minWidth:190,maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
}
struct ChatArea:View{
    @ObservedObject var d:Desk
    @ObservedObject var quick=QuickController.shared
    @State private var target=false
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:9){
                ToolButton("sidebar.left","Toggle sidebar"){d.sidebar.toggle()}
                Text(d.mode=="Team" ? "Collaboration":d.mode).font(.system(size:15,weight:.semibold))
                Menu{
                    Button("Collaboration"){d.setMode("Team")}
                    Divider()
                    ForEach(names,id:\.self){name in Button("Trio chat · "+name){d.setMode(name)}}
                } label:{Image(systemName:"chevron.down").font(.caption)}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .disabled(d.running).accessibilityLabel("Choose a chat provider").help("Choose a provider for this chat")
                if d.mode=="Codex"{Toggle("Allow edits",isOn:$d.edit).controlSize(.small).disabled(d.running)}
                Spacer(minLength:1)
                Button{quick.toggle()} label:{
                    HStack(spacing:6){Image(systemName:"rectangle.on.rectangle").font(.system(size:13));Text("Quick Codex").font(.system(size:12.5,weight:.medium));KeyCap(quick.shortcut)}
                }.buttonStyle(HoverButton()).help("Show or hide Quick Codex").accessibilityLabel("Quick Codex")
                Divider().frame(height:17)
                if d.mode=="Team"{ToolButton(d.teamColumns ? "rectangle.split.3x1.fill":"rectangle.split.3x1","Compare team replies",active:d.teamColumns){d.teamColumns.toggle()}}
                ToolButton("rectangle.split.2x1","Split harnesses in this window"){if Stage.shared.arrangement.kind == .single{Stage.shared.resumeSplit()};d.desktopLayout=false;d.native=true}
                Menu{
                    Button("New conversation"){d.newChat()}.disabled(d.running)
                    Button("Usage and reset times"){d.openQuota=true}
                    Button("Access & permissions…"){d.openAccess=true}
                    Button("How Trio works"){d.openInfo=true}
                    Divider()
                    ForEach(names,id:\.self){name in Button("Open "+name+" separately"){d.open(name)}}
                }label:{Image(systemName:"ellipsis.circle").font(.system(size:14))}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("More options")
            }.padding(.horizontal,16).frame(height:52)
            if d.mode=="Team" {
                ModeStrip(d:d).padding(.horizontal,20).padding(.bottom,10).zIndex(5)
            }
            Line()
            if d.teamColumns && d.mode=="Team" {TeamColumns(d:d)}
            else if d.thread==nil {Welcome(d:d)}
            else {ChatStream(d:d,person:nil)}
            Composer(d:d).frame(maxWidth:936).padding(.horizontal,22).padding(.top,10).padding(.bottom,15)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.canvas)
        .onDrop(of:[.fileURL,.image],isTargeted:$target){d.drop($0)}
        .overlay{
            if target {
                RoundedRectangle(cornerRadius:19).fill(Palette.accent.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius:19).strokeBorder(Palette.accent,style:.init(lineWidth:2,dash:[9,6])))
                    .padding(7).allowsHitTesting(false)
            }
        }
    }
}
struct HelpSheet:View{
    @ObservedObject var d:Desk
    var body:some View{
        VStack(spacing:12){
            HStack{Logo();Text("Working with Trio").font(.title2.bold());Spacer();Button("Done"){d.openInfo=false}.keyboardShortcut(.defaultAction)}
            ScrollView{
                VStack(alignment:.leading,spacing:15){
                    Text("In Collaboration, choose a project and describe the result. Only Codex is assigned to edit. Trio shares plans and review evidence through your existing accounts. DeepSeek’s inventory stays out of the decision process.")
                    Text("Choose the Codex model and reasoning level, the Gemini model for Antigravity, and the DeepSeek inventory model above the message field. Idle means that role is unused in the current mode. New chats remember your selections. Existing chats keep their own choices.")
                    ForEach(profiles,id:\.self){m in
                        HStack(alignment:.top,spacing:12){
                            Image(systemName:symbols[m]!).foregroundStyle(Palette.ink(m)).frame(width:22)
                            VStack(alignment:.leading,spacing:3){
                                Text(m+(caps[m].map{"  ·  up to \($0) calls"} ?? "")).font(.headline)
                                Text(explanations[m]!).foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                    Line()
                    Text("Usage & privacy").font(.headline)
                    Text("Calls count CLI runs. A run can use multiple model requests and paid credits. Stop interrupts the current task and keeps completed changes. Choose trusted folders and leave secrets out of prompts.")
                    Text("Drop or paste a file or image, use the paperclip, or select an Appshot. Codex gets images and file references with available excerpts. Other reviewers can see its reports. Preview attachments before sending. Trio stores chat text and file names locally.")
                    Text("If macOS denies Appshot access, use ⌃⇧⌘4 then Space, click a window, and paste the image into Trio. No screenshot is sent until you send your message.")
                    Text("Harnesses and Split view").font(.headline)
                    Text("All three harnesses open as chats. Return sends and Shift + Return adds a line. In Auto, Codex and Antigravity can edit and run commands with automatic checks. DeepSeek handles simple read-only tasks. Expand actions to see what ran. The pane’s menu also offers Web and, for Codex and Antigravity, Terminal.")
                    Text("Select Split view to combine them. Change layouts above the panes, click a pane’s name to switch apps, then drag a divider to resize. Choose a project to work on your files. Closing the window leaves jobs running. Right-click the menu bar icon for active chats. Quitting Trio stops local work.")
                    Text("Open saved chats from Recent. Right-click a conversation to hide it. Select Hidden to see it again. Use ⌘, to check permissions and Appshot access.")
                    Text("Full Codex puts Direct tabs above the original ChatGPT window. Use its own model menu, chats and browser. Choose Live view for a read-only window inside Trio, or Trio chat to type in the embedded chat. Projects & chats also lets you preview a Codex conversation. Sending from a preview continues in a separate branch.")
                    Text("Use Browser in a Codex pane for a web view alongside chat. Page attachments are added only when you choose them. The original ChatGPT browser is in Full Codex. Press ⌘⇧B while ChatGPT is active.")
                    Text("You can type the next message while a reply streams. Send it when the current turn finishes. Scroll up to pause following and click Latest to return.")
                    Text("Use ⌘⇧D to recover unsent text, including Quick Codex drafts. Trio saves it locally. Attachments stay in memory. Pause saving from Projects & chats → Drafts.")
                    Text("Quick Codex").font(.headline)
                    Text("Press "+QuickController.shared.shortcut+" or click the overlapping windows in the menu bar. Escape hides the panel and keeps your draft. Quick chats start read-only in a separate folder. Use the menu for a project or a previous quick chat.")
                }.font(.system(size:13)).lineSpacing(3).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(24).frame(width:560,height:590).background(Palette.canvas)
    }
}
struct MainView:View{
    @ObservedObject var d:Desk
    @ObservedObject var stage=Stage.shared
    @ObservedObject var original=Original.shared
    @Environment(\.openWindow) var openWindow
    var body:some View{
        HStack(spacing:0){
            if let name=original.name{
                OriginalWorkspace(d:d,original:original,name:name)
            }else{
            if (d.sidebar || d.desktopLayout || d.google) {Sidebar(d:d,stage:stage);Divider()}
            if d.native{if d.desktopLayout {NativeWorkspace(stage:stage,d:d)}else{Workbench(d:d,stage:stage)}}
            else if d.google{GoogleView(d:d,web:d.web)}
            else{ChatArea(d:d)}
            }
        }.frame(minWidth:(d.sidebar || d.desktopLayout || d.google) ? 1020:865,minHeight:705)
        .background(WindowProbe{w in d.owner=w;QuickController.shared.mainDesk=d})
        .onAppear{
            QuickController.shared.mainDesk=d
            let show=openWindow
            QuickController.shared.reopen={show(id:"desk")}
            d.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for:.quickFinished)){_ in d.refresh(afterRun:true)}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didBecomeKeyNotification)){note in
            guard let w=note.object as? NSWindow,w===d.owner,w.attachedSheet==nil else{return}
            if d.usageStale {d.refresh()}
            DispatchQueue.main.async{
                if w.isKeyWindow && (w.firstResponder==nil || w.firstResponder===w) {PaneHub.shared.focusActive(d)}
            }
        }
        .onChange(of:d.native){_,value in
            if !d.google && !d.desktopLayout {UserDefaults.standard.set(value,forKey:"openWorkspace")}
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in
            if d.usageStale {d.refresh()}
        }
        .sheet(item:$d.libraryTab,onDismiss:{
            if d.native {PaneHub.shared.focusActive(d)}else{d.focusComposer()}
        }){tab in LibrarySheet(d:d,index:d.libraryIndex,tab:tab)}
        .sheet(isPresented:$d.openInfo){HelpSheet(d:d)}
        .sheet(isPresented:$d.openQuota){LimitSheet(d:d)}
        .sheet(isPresented:$d.openAccess){AccessSheet(d:d)}
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool{
        if Original.shared.fits {QuickController.shared.showMain();return false}
        return true
    }
    func applicationDidFinishLaunching(_ note:Notification){QuickController.shared.install()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
    func applicationWillTerminate(_ note:Notification){
        DraftJournal.shared.flush();HistoryWriter.shared.flush()
        Original.shared.terminate();PaneHub.shared.stopAll();SessionRack.shared.stopAll();QuickController.shared.mainDesk?.stop();QuickController.shared.uninstall()
    }
}
#if !TRIO_TEST
@main
#endif
struct TrioApp:App{
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var d=Desk()
    var body:some Scene{
        Window("Trio",id:"desk"){MainView(d:d)}.defaultSize(width:1250,height:806)
        .commands{
            CommandGroup(replacing:.newItem){
                Button("New Conversation"){
                    guard let desk=QuickController.shared.activeDesk else{return}
                    if !desk.running && !desk.native {desk.newChat();if desk.isPane {desk.focusComposer()}}
                }.keyboardShortcut("n")
                Button("Choose Project…"){
                    if Original.shared.name != nil {Original.shared.leave()}
                    if let desk=QuickController.shared.activeDesk {if desk.isPane {d.choose()}else{desk.choose()}}
                }.keyboardShortcut("o")
                Button("Attach Files…"){
                    if let desk=QuickController.shared.activeDesk,desk.acceptsFiles,!desk.running,!desk.native,!desk.google {desk.pickFiles()}
                }.keyboardShortcut("o",modifiers:[.command,.shift])
            }
            CommandMenu("Workspace"){
                Button("Projects & Chats…"){Original.shared.leave();d.library(.projects)}.keyboardShortcut("k")
                Button("Codex Chats…"){Original.shared.leave();d.library(.codex)}.keyboardShortcut("k",modifiers:[.command,.shift])
                Button("Saved Drafts…"){Original.shared.leave();d.library(.drafts)}.keyboardShortcut("d",modifiers:[.command,.shift])
                Button("Full Codex"){Original.shared.enter("Codex",in:d)}.keyboardShortcut("1",modifiers:[.command,.option])
                Button("Live View of Original Windows"){Original.shared.watch(Stage.shared.arrangement,in:d)}.keyboardShortcut("l",modifiers:[.command,.option])
                Button("Direct Tabs"){Original.shared.enterLayout(Stage.shared.arrangement,in:d)}
                Button("ChatGPT Browser in Full Codex"){Original.shared.enter("Codex",in:d,browser:true)}.keyboardShortcut("b",modifiers:[.command,.shift])
                Button("Browser Beside Codex"){BrowserShelf.shared.toggle(d)}.keyboardShortcut("b",modifiers:[.command,.option])
                Button("Focus Address Field"){
                    if BrowserShelf.shared.showing(d){BrowserShelf.shared.focusID+=1}else{BrowserShelf.shared.open(d)}
                }.keyboardShortcut("l")
                Button("New Browser Tab"){
                    if BrowserShelf.shared.showing(d){BrowserShelf.shared.newTab()}else{BrowserShelf.shared.open(d)}
                }.keyboardShortcut("t")
                Button("Close Browser Tab"){
                    if BrowserShelf.shared.showing(d),let tab=BrowserShelf.shared.active{BrowserShelf.shared.close(tab)}
                }.keyboardShortcut("w",modifiers:[.command,.shift])
                Button("Quick Codex   "+QuickController.shared.shortcut){QuickController.shared.toggle()}
                Button("Show Trio"){QuickController.shared.showMain()}.keyboardShortcut("0")
                Button("Attach Selected Page Text"){
                    BrowserShelf.shared.attachSelection(d)
                }.keyboardShortcut("a",modifiers:[.command,.shift])
                Button("View Usage"){Original.shared.leave();d.openQuota=true}.keyboardShortcut("u",modifiers:[.command,.shift])
                Button("Access & Permissions…"){
                    QuickController.shared.showMain();d.openAccess=true
                }.keyboardShortcut(",",modifiers:[.command])
                Divider()
                ForEach(1...3,id:\.self){i in
                    Button("Show \(i) Harness Pane"+(i==1 ? "":"s")){
                        Original.shared.leave();d.google=false;d.desktopLayout=false;d.native=true;Stage.shared.choose([SplitKind.single,.pair,.triple][i-1])
                    }.keyboardShortcut(KeyEquivalent(Character(String(i))))
                }
                Button("Restore Original Windows"){Original.shared.release();d.desktopLayout=false}.keyboardShortcut("r",modifiers:[.command,.shift])
            }
        }
    }
}
