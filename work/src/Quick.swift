import AppKit
import SwiftUI
import Carbon.HIToolbox

final class CodexPanel:NSPanel{
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    override func cancelOperation(_ sender:Any?){orderOut(nil)}
    override func performKeyEquivalent(with e:NSEvent)->Bool{
        if attachedSheet != nil {return super.performKeyEquivalent(with:e)}
        if e.modifierFlags.contains(.command),e.charactersIgnoringModifiers?.lowercased()=="w"{orderOut(nil);return true}
        if e.keyCode==53 && attachedSheet==nil {orderOut(nil);return true}
        return super.performKeyEquivalent(with:e)
    }
}
final class QuickController:NSObject, ObservableObject {
    static let shared=QuickController()
    @Published private(set) var shortcut="⌥Space"
    private var hotKey:EventHotKeyRef?
    private var eventHandler:EventHandlerRef?
    private var localShortcut:Any?
    private var statusItem:NSStatusItem?
    private var panel:CodexPanel?
    private(set) var quickDesk:Desk?
    weak var mainDesk:Desk?
    var reopen:(()->Void)?
    var activeDesk:Desk? {
        if panel?.isKeyWindow==true {return quickDesk}
        if let mainDesk,mainDesk.native {
            if let input=mainDesk.owner?.firstResponder as? InputArea,let desk=input.desk,desk.isPane {return desk}
            return PaneHub.shared.current(mainDesk) ?? mainDesk
        }
        return mainDesk
    }
    func install(){
        guard statusItem==nil else{return}
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status=InstallEventHandler(GetApplicationEventTarget(),{_,event,_ in
            guard let event else{return OSStatus(eventNotHandledErr)}
            var key=EventHotKeyID()
            let ok=GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key)
            guard ok==noErr && key.signature==0x5472696F && key.id==7 else{return OSStatus(eventNotHandledErr)}
            DispatchQueue.main.async {QuickController.shared.toggle()}
            return noErr
        },1,&type,nil,&eventHandler)
        let key=EventHotKeyID(signature:0x5472696F,id:7)
        if status != noErr || RegisterEventHotKey(UInt32(kVK_Space),UInt32(optionKey),key,GetApplicationEventTarget(),0,&hotKey) != noErr {
            shortcut="Menu bar"
        }
        // Also accept locally delivered key events while editing in a Trio field.
        localShortcut=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self else{return event}
            let modifiers=event.modifierFlags.intersection([.command,.control,.option,.shift])
            let primary=event.keyCode==kVK_Space && modifiers==[.option]
            guard primary else{return event}
            if !event.isARepeat {self.toggle()}
            return nil
        }
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        if let b=item.button {
            b.image=NSImage(systemSymbolName:"rectangle.on.rectangle",accessibilityDescription:"Quick Codex")
            b.image?.isTemplate=true
            b.toolTip="Quick Codex  "+shortcut+" · Right-click for Trio"
            b.target=self;b.action=#selector(statusAction(_:))
            b.sendAction(on:[.leftMouseUp,.rightMouseUp])
        }
        statusItem=item
        updateIndicator()
    }
    func updateIndicator(){
        guard let button=statusItem?.button else{return}
        let jobs=PaneHub.shared.jobs
        let count=jobs.count+(mainDesk?.running==true ? 1:0)+(quickDesk?.running==true ? 1:0)
        let pending=jobs.filter(\.pending).count+(quickDesk?.question != nil ? 1:0)
        let code=pending>0 ? "exclamationmark.bubble.fill":count>0 ? "bubble.left.and.text.bubble.right.fill":"rectangle.on.rectangle"
        let headline=pending>0 ? "Trio needs your input":count>0 ? "Trio is working":"Quick Codex  "+shortcut
        button.image=NSImage(systemSymbolName:code,accessibilityDescription:headline)
        button.image?.isTemplate=true
        button.imagePosition=count>0 ? .imageLeading:.imageOnly
        button.title=count>0 ? String(count):""
        button.toolTip=headline+" · Right-click for "+(count>0 ? "active chats":"Trio")
        button.setAccessibilityLabel(headline)
    }
    func uninstall(){
        if let localShortcut {NSEvent.removeMonitor(localShortcut)}
        localShortcut=nil
        if let hotKey {UnregisterEventHotKey(hotKey)}
        if let eventHandler {RemoveEventHandler(eventHandler)}
        if let statusItem {NSStatusBar.system.removeStatusItem(statusItem)}
        statusItem=nil;hotKey=nil;eventHandler=nil
        quickDesk?.stop()
    }
    @objc func statusAction(_ sender:NSStatusBarButton){
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control)==true{
            let menu=NSMenu()
            let q=menu.addItem(withTitle:"Quick Codex   "+shortcut,action:#selector(toggle),keyEquivalent:"")
            q.target=self
            let t=menu.addItem(withTitle:"Show Trio",action:#selector(showMain),keyEquivalent:"");t.target=self
            if mainDesk?.running==true || quickDesk?.running==true || !PaneHub.shared.jobs.isEmpty {
                menu.addItem(.separator())
                func task(_ name:String,_ id:String,_ pending:Bool=false) {
                    let label=(pending ? "Needs input  ·  ":"Working  ·  ")+name
                    let item=menu.addItem(withTitle:label,action:#selector(showJob(_:)),keyEquivalent:"")
                    item.representedObject=id;item.target=self
                }
                if quickDesk?.running==true {task("Quick Codex","quick",quickDesk?.question != nil)}
                if let d=mainDesk,d.running {task(d.mode=="Team" ? "Collaboration":d.mode,"main")}
                for job in PaneHub.shared.jobs.sorted(by:{$0.pending && !$1.pending}){
                    let name=job.folder==SessionRack.shared.scratch ? "Trio workspace":URL(fileURLWithPath:job.folder).lastPathComponent
                    task(job.name+"  ·  "+name,job.id.uuidString,job.pending)
                }
            }
            menu.addItem(.separator())
            menu.addItem(withTitle:"Quit Trio",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
            statusItem?.menu=menu;sender.performClick(nil);statusItem?.menu=nil
        }else{toggle()}
    }
    @objc private func showJob(_ item:NSMenuItem){
        guard let id=item.representedObject as? String else{return}
        if id=="quick" {
            if panel?.isVisible==true {panel?.makeKeyAndOrderFront(nil)}else{toggle()}
            return
        }
        showMain()
        guard let d=mainDesk else{return}
        Original.shared.leave()
        if id=="main"{d.google=false;d.native=false;d.desktopLayout=false;return}
        if let t=d.threads.first(where:{$0.id.uuidString==id}) {PaneHub.shared.show(t,in:d)}
    }
    @objc func showMain(){
        if Original.shared.fits {Original.shared.leave()}
        NSApp.activate(ignoringOtherApps:true)
        if let w=mainDesk?.owner {
            w.deminiaturize(nil);w.makeKeyAndOrderFront(nil)
            if let mainDesk,w.firstResponder==nil || w.firstResponder===w {PaneHub.shared.focusActive(mainDesk)}
        }else{reopen?()}
    }
    @objc func toggle(){
        if let panel, panel.isVisible {
            guard panel.attachedSheet==nil else{return}
            panel.orderOut(nil);return
        }
        if quickDesk?.capturing==true {Capture.shared.cancel();return}
        showQuick()
    }
    func prepare(){
        if panel==nil {
            let d=Desk(quick:true)
            quickDesk=d
            let p=CodexPanel(contentRect:NSRect(x:0,y:0,width:424,height:435),
                             styleMask:[.titled,.fullSizeContentView,.nonactivatingPanel,.resizable],
                             backing:.buffered,defer:false)
            p.isFloatingPanel=true;p.level = .floating;p.hidesOnDeactivate=false
            p.isReleasedWhenClosed=false;p.isMovableByWindowBackground=true
            p.titlebarAppearsTransparent=true;p.titleVisibility = .hidden;p.title="Quick Codex"
            for button:NSWindow.ButtonType in [.zoomButton,.miniaturizeButton,.closeButton] {
                p.standardWindowButton(button)?.isHidden=true
            }
            p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            p.animationBehavior = .utilityWindow
            p.becomesKeyOnlyIfNeeded=false
            p.minSize=NSSize(width:355,height:336)
            p.backgroundColor=NSColor.windowBackgroundColor
            p.contentView=NSHostingView(rootView:QuickView(d:d,controller:self).ignoresSafeArea())
            p.setContentSize(NSSize(width:424,height:435))
            p.setFrameAutosaveName("TrioQuickV2")
            if !NSScreen.screens.contains(where:{$0.visibleFrame.intersection(p.frame).width>300 && $0.visibleFrame.intersection(p.frame).height>240}) || !UserDefaults.standard.dictionaryRepresentation().keys.contains("NSWindow Frame TrioQuickV2"){
                let b=(NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main)?.visibleFrame ?? .zero
                p.setFrameTopLeftPoint(NSPoint(x:b.maxX-p.frame.width-22,y:b.maxY-22))
            }
            d.owner=p;panel=p
        }
    }
    func showQuick(){
        prepare()
        guard let panel else{return}
        if let screen=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}),
           !screen.frame.intersects(panel.frame) {
            let b=screen.visibleFrame;panel.setFrameTopLeftPoint(NSPoint(x:b.maxX-panel.frame.width-22,y:b.maxY-22))
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.makeKeyAndOrderFront(nil)
        quickDesk?.focusComposer()
        DispatchQueue.main.async { [weak self] in
            guard let self,self.panel?.isVisible==true,self.panel?.isKeyWindow==true else{return}
            self.quickDesk?.focusComposer()
        }
    }
}
struct QuickView:View {
    @ObservedObject var d:Desk
    @ObservedObject var controller:QuickController
    @State private var isTargeted=false
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:7){
                AppMark(name:"Codex",size:26)
                Text("Quick Codex").font(.system(size:14,weight:.semibold))
                Spacer()
                if d.running {ProgressView().controlSize(.small)}
                Menu{
                    Button("New chat"){d.newChat()}.disabled(d.running)
                    Button("Drafts…"){
                        if let main=controller.mainDesk {
                            controller.toggle();controller.showMain();Original.shared.leave();main.library(.drafts)
                        }
                    }.disabled(d.running)
                    Button("Choose a project…"){d.choose()}.disabled(d.running)
                    if let folder=controller.mainDesk?.activeRoot,!folder.isEmpty{
                        Button("Use Trio’s current project"){d.useFolder(folder)}.disabled(d.running)
                    }
                    Button("No project"){d.useFolder(d.quickFolder.path)}.disabled(d.running)
                    if d.root != d.quickFolder.path {
                        Toggle("Allow project edits",isOn:$d.edit).disabled(d.running)
                    }
                    if !d.threads.isEmpty{
                        Divider()
                        Menu("Recent quick chats"){
                            ForEach(d.threads.prefix(12)){t in Button(String(t.title.prefix(42))){d.load(t)}.disabled(d.running)}
                        }
                    }
                    Divider()
                    Button("Access & permissions…"){controller.showMain();controller.mainDesk?.openAccess=true}
                    Button("Show Trio"){controller.showMain()}
                }label:{Image(systemName:"ellipsis.circle").font(.system(size:15))}
                    .menuStyle(.borderlessButton).frame(width:30).help("Chats and project access")
                ToolButton("square.and.pencil","New quick chat"){d.newChat()}.disabled(d.running)
                ToolButton("xmark","Hide Quick Codex  "+controller.shortcut){controller.toggle()}
            }.padding(.horizontal,12).frame(height:49)
            Line()
            if let question=d.question {
                ApprovalBox(d:d,question:question).id(question.id)
            }else if d.thread==nil && (d.showCaptureHelp || !d.warning.isEmpty) {
                Spacer(minLength:1)
            }else if d.thread==nil{
                VStack(spacing:10){
                    Image(systemName:"macwindow.badge.plus").font(.system(size:22,weight:.medium)).foregroundStyle(Palette.mint)
                        .frame(width:46,height:46).background(Palette.mint.opacity(0.11),in:RoundedRectangle(cornerRadius:15))
                    Text("What are you looking at?").font(.system(size:17,weight:.semibold))
                    Text("Choose a window, drop files or paste an image.").foregroundStyle(Palette.secondary).font(.system(size:12)).multilineTextAlignment(.center)
                    Button("Attach window",systemImage:"viewfinder"){d.capture(false)}.disabled(d.capturing).controlSize(.regular)
                }.padding(.horizontal,14).frame(maxWidth:.infinity,maxHeight:.infinity)
            }else{
                ChatStream(d:d,person:nil,compact:true)
            }
            HStack(spacing:5){
                Button{d.choose()} label:{Label(d.projectName,systemImage:"folder").lineLimit(1).truncationMode(.middle)}.buttonStyle(.plain).disabled(d.running)
                Text("·").foregroundStyle(.tertiary)
                Text(d.edit ? "Can edit":"Read only").foregroundStyle(d.edit ? Palette.amber:Palette.secondary)
                Spacer();KeyCap(controller.shortcut)
            }.font(.caption).foregroundStyle(Palette.secondary).padding(.horizontal,16).padding(.bottom,6)
            if d.question==nil{Composer(d:d).padding(.horizontal,10).padding(.bottom,10)}
        }.frame(minWidth:350,minHeight:330)
        .background(Palette.canvas).overlay(RoundedRectangle(cornerRadius:18).stroke(isTargeted ? Palette.mint:Color.clear,lineWidth:3).allowsHitTesting(false))
        .onDrop(of:[.fileURL,.image],isTargeted:$isTargeted){d.drop($0)}
    }
}
