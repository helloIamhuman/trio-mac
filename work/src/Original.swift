import SwiftUI
import AppKit
import ApplicationServices

// Only a window's placement is managed. Native input, identity, account, menus,
// project state, popovers and the built-in browser remain owned by that app.
// Direct mode uses no input capture, event synthesis, streaming or app modification.
enum OriginalGeometry {
    static func viewport(screen:CGFloat,appKitRect r:CGRect)->CGRect{
        CGRect(x:r.minX.rounded(),y:(screen-r.maxY).rounded(),width:r.width.rounded(),height:r.height.rounded())
    }
    static func aligned(_ a:CGRect,_ b:CGRect)->Bool{
        abs(a.minX-b.minX)<=3 && abs(a.minY-b.minY)<=3 && abs(a.width-b.width)<=3 && abs(a.height-b.height)<=3
    }
    static func project(_ path:String)->URL? {
        guard path.hasPrefix("/"),path != "/",path != home.path,path != SessionRack.shared.scratch else{return nil}
        var target=URLComponents(string:"codex://threads/new")
        target?.queryItems=[URLQueryItem(name:"path",value:path)]
        if let query=target?.percentEncodedQuery {
            target?.percentEncodedQuery=query.replacingOccurrences(of:"+",with:"%2B")
        }
        return target?.url
    }
    static func link(_ id:String)->URL?{
        guard UUID(uuidString:id) != nil else{return nil}
        return URL(string:"codex://threads/"+id.lowercased())
    }
}

enum InstalledHarness {
    static func running(_ n:String)->NSRunningApplication? {
        guard let id=ids[n],let path=apps[n] else{return nil}
        let expected=URL(fileURLWithPath:path).resolvingSymlinksInPath().standardizedFileURL.path
        return NSRunningApplication.runningApplications(withBundleIdentifier:id).first {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path==expected
        }
    }
}

/// In Direct the original app is the workspace. Trio withdraws its own large
/// window and leaves only a non-activating tab strip and split dividers.
/// Selecting a tab or committing a layout are the only placement triggers.
final class Original:ObservableObject {
    static let shared=Original()
    @Published private(set) var name:String?
    @Published private(set) var status="Ready"
    @Published private(set) var message=""
    @Published private(set) var fits=false
    @Published private(set) var needsTrust=false
    @Published private(set) var showBrowserTip=false
    @Published private(set) var canReopen=false
    @Published private(set) var watching=false
    @Published private(set) var selection=Arrangement()
    @Published private(set) var favorites=Set(UserDefaults.standard.stringArray(forKey:"Trio.originalTabs") ?? [])
    var available:Bool { AXIsProcessTrusted() }
    var alreadyOpen:Bool {name.flatMap(InstalledHarness.running) != nil}
    private weak var desk:Desk?
    private var owner:NSWindow? {desk?.owner}
    private var destination:URL?
    private var token=UUID()
    private var launchTime=Date()
    private var pending:DispatchWorkItem?
    private var update:DispatchWorkItem?
    private var workspaceTokens=[NSObjectProtocol]()
    private var windowTokens=[NSObjectProtocol]()
    private var subscriptions=[String:WindowEvents]()
    private var launching=Set<String>()
    private var launched=Set<String>()
    private var hiddenBefore=[pid_t:NSRunningApplication]()
    private var hiddenByTrio=[pid_t:NSRunningApplication]()
    private var managed=Set<String>()
    private var present=Set<String>()
    private var lastTarget=CGRect.zero
    private var activeTarget=CGRect.zero
    private var missing:String?
    private var stopped=false
    private var placing=false
    private var readInFlight=false
    private var readAgain=false
    private var previousPID:pid_t?
    private var allowFront=true
    private let layout=DispatchQueue(label:"trio.direct.placement",qos:.userInitiated)
    private let windows=WindowGroup(discover:WindowHandle.usable(pid:fresh:))
    private let chrome=DirectChrome()

    private func remember(_ n:String,_ yes:Bool){
        if yes {guard !favorites.contains(n) else{return};favorites.insert(n)}
        else {guard favorites.contains(n) else{return};favorites.remove(n)}
        UserDefaults.standard.set(Array(favorites),forKey:"Trio.originalTabs")
    }
    private func prepare(_ plan:Arrangement,in d:Desk){
        desk=d
        d.native=true;d.google=false;d.desktopLayout=false
        if Stage.shared.arrangement != plan {Stage.shared.arrangement=plan;Stage.shared.change()}
        selection=plan;name=plan.selected.first
        if let name {PaneHub.shared.focus(name)}
        canReopen=false;message="";missing=nil
        if workspaceTokens.isEmpty {observe()}
    }
    func enter(_ n:String,in d:Desk,chat:String?=nil,browser:Bool=false,project:String?=nil) {
        guard names.contains(n),!d.capturing,d.loadingFiles==0,!stopped else{return}
        var plan=Stage.shared.arrangement
        plan.assign(n,to:0);plan.layout(.single)
        let link=n=="Codex" ? (chat.flatMap(OriginalGeometry.link) ?? project.flatMap(OriginalGeometry.project)):nil
        begin(plan,in:d,browser:browser && n=="Codex",link:link)
    }
    func enterLayout(_ plan:Arrangement,in d:Desk){
        guard !d.capturing,d.loadingFiles==0,!stopped else{return}
        begin(plan,in:d,browser:false,link:nil)
    }
    private func begin(_ plan:Arrangement,in d:Desk,browser:Bool,link:URL?,frame:CGRect?=nil){
        let reuse=fits && plan.kind == .single && selection.kind == .single
        invalidate(retainObservers:fits && !watching)
        watching=false
        prepare(plan,in:d)
        showBrowserTip=browser;destination=link
        launchTime=Date();needsTrust = !available;allowFront=true
        previousPID=NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard !needsTrust else{fail("Allow Accessibility to use Direct tabs.");return}
        guard let w=owner,let first=NSScreen.screens.first,let display=w.screen ?? NSScreen.main else{
            fail("Open the Trio window before switching to Direct.");return
        }
        guard !w.styleMask.contains(.fullScreen) else{fail("Leave full screen in Trio to use Direct, or choose Live view.");return}
        let host=plan.kind == .single ? w.frame.intersection(display.visibleFrame):display.visibleFrame
        let standard=OriginalGeometry.viewport(screen:first.frame.maxY,appKitRect:DirectGeometry.body(in:host))
        lastTarget=frame ?? (reuse ? activeTarget:standard)
        guard lastTarget.width>=300,lastTarget.height>=250 else{fail("Move Trio onto a larger screen, then try again.");return}
        placing=true;status="Opening "+plan.selected.joined(separator:" + ")+"…"
        start()
    }
    func watch(_ plan:Arrangement,in d:Desk){
        guard !d.capturing,d.loadingFiles==0,!stopped else{return}
        invalidate()
        chrome.hide();unhideManaged()
        let wasDirect=fits
        fits=false;watching=true;needsTrust=false;showBrowserTip=false;destination=nil
        prepare(plan,in:d)
        if wasDirect {showOwner()}
        status="Live view"
    }
    func watchSingle(_ n:String,in d:Desk){
        var plan=selection;plan.assign(n,to:0);plan.layout(.single)
        watch(plan,in:d)
    }
    private func observe(){
        let center=NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didActivateApplicationNotification,NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.activeSpaceDidChangeNotification,NSWorkspace.willSleepNotification,
                      NSWorkspace.didWakeNotification,NSWorkspace.sessionDidResignActiveNotification,
                      NSWorkspace.sessionDidBecomeActiveNotification]{
            workspaceTokens.append(center.addObserver(forName:event,object:nil,queue:.main){[weak self] note in
                guard let self,self.name != nil,!self.watching else{return}
                let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                switch event {
                case NSWorkspace.didActivateApplicationNotification:
                    guard let app else{return}
                    if self.placing,app.processIdentifier != self.previousPID,app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                       !self.selection.selected.contains(where:{ids[$0]==app.bundleIdentifier}){self.allowFront=false}
                    guard self.fits else{return}
                    if let n=self.foregroundName {
                        if !self.placing {self.name=n;self.follow()}
                    } else {self.chrome.hide()}
                case NSWorkspace.didTerminateApplicationNotification:
                    guard let pid=app?.processIdentifier,let n=self.subscriptions.first(where:{$0.value.pid==pid})?.key else{return}
                    self.closed(n)
                case NSWorkspace.willSleepNotification,NSWorkspace.sessionDidResignActiveNotification:
                    self.allowFront=false;self.chrome.hide()
                default:
                    self.chrome.hide();self.follow()
                }
            })
        }
        let nc=NotificationCenter.default
        for event in [NSWindow.willCloseNotification,NSWindow.didBecomeKeyNotification,NSApplication.didChangeScreenParametersNotification]{
            windowTokens.append(nc.addObserver(forName:event,object:nil,queue:.main){[weak self] note in
                guard let self,self.name != nil else{return}
                if event==NSApplication.didChangeScreenParametersNotification {self.follow();return}
                guard let window=note.object as? NSWindow,window===self.owner else{return}
                if event==NSWindow.willCloseNotification {self.end(show:false)}
                else if self.fits && !self.placing {self.leave()}
                else if self.needsTrust && self.available {self.retry()}
            })
        }
    }
    private var foregroundName:String? {
        guard let pid=NSWorkspace.shared.frontmostApplication?.processIdentifier else{return nil}
        return selection.selected.first{InstalledHarness.running($0)?.processIdentifier==pid}
    }
    private func start(){
        guard !stopped,let _=name,!watching else{return}
        var pendingLaunch=false
        for n in selection.selected {
            if launching.contains(n) {pendingLaunch=true;continue}
            guard let app=InstalledHarness.running(n) else{
                if !launched.contains(n) {launch(n);pendingLaunch=true}
                else {fail(n+" did not start. Open it and retry.");return}
                if !message.isEmpty {return}
                continue
            }
            if app.isHidden {
                if hiddenByTrio.removeValue(forKey:app.processIdentifier)==nil {hiddenBefore[app.processIdentifier]=app}
                app.unhide()
            }
        }
        if !pendingLaunch {place()}
    }
    private func launch(_ n:String){
        guard !launching.contains(n),let path=apps[n],let id=ids[n] else{return}
        if !NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty && InstalledHarness.running(n)==nil {
            fail("A different installation of "+n+" is open. Trio only uses the configured installation.");return
        }
        guard Bundle(path:path)?.bundleIdentifier==id else{fail("The installed "+n+" application could not be found.");return}
        launching.insert(n)
        if InstalledHarness.running(n)==nil {launched.insert(n)}
        let cfg=NSWorkspace.OpenConfiguration()
        cfg.activates=false;cfg.createsNewApplicationInstance=false
        NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:path),configuration:cfg){[weak self] _,error in
            DispatchQueue.main.async{
                guard let self else{return}
                self.launching.remove(n)
                guard !self.stopped,self.name != nil,!self.watching,self.placing,self.selection.selected.contains(n) else{return}
                if let error {self.fail(error.localizedDescription);return}
                self.start()
            }
        }
    }
    private func place(){
        guard !stopped,!watching,placing else{return}
        let current=token,frame=lastTarget,plan=selection,fresh=launched
        let pids=Dictionary(uniqueKeysWithValues:plan.selected.compactMap{n in InstalledHarness.running(n).map{(n,$0.processIdentifier)}})
        let leaving=present.subtracting(plan.selected)
        layout.async{ [weak self,windows] in
            let result:Placement=AXIsProcessTrusted() ? windows.arrange(plan,pids:pids,fresh:fresh,frame:frame,raise:false):.error("Check Trio in Accessibility settings.")
            let solo:Set<String>
            if case .ready=result {
                solo=Set(leaving.filter{(windows.mounted($0) as? WindowHandle)?.soleWindow==true})
            }else{solo=[]}
            DispatchQueue.main.async{ [weak self] in
                guard let self,self.token==current,self.placing else{return}
                switch result {
                case .ready(let actual):self.activate(actual,frame:frame,solo:solo)
                case .waiting(let n),.busy(let n):
                    let busy:Bool={if case .busy=result {return true};return false}()
                    if Date().timeIntervalSince(self.launchTime) < (fresh.contains(n) ? 14:busy ? 6:3) {
                        self.status="Waiting for "+n+"…"
                        let item=DispatchWorkItem{[weak self] in
                            guard let self,self.token==current else{return}
                            self.pending=nil;self.place()
                        }
                        self.pending=item
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.25,execute:item)
                    } else if busy {
                        self.fail(n+" is taking a while to respond. Your window is still open. Try again when it’s ready.")
                    } else {
                        self.missing=n;self.canReopen=true
                        self.fail("No regular "+n+" window was available. Reopen its main window or choose Trio chat.")
                    }
                case .error(let text):self.fail(text)
                }
            }
        }
    }
    private func activate(_ plan:Arrangement,frame:CGRect,solo:Set<String>){
        guard let first=plan.selected.first,let app=InstalledHarness.running(first),let d=desk,let w=owner else{
            fail("The selected app is no longer available.");return
        }
        guard allowFront,NSApp.isActive || foregroundName != nil || NSWorkspace.shared.frontmostApplication?.processIdentifier==previousPID,
              w.attachedSheet==nil,!w.isMiniaturized else{
            fail("Direct paused while you were in another app. Choose Retry to continue.",front:false);return
        }
        placing=false;selection=plan;activeTarget=frame;message="";status="Direct"
        if plan != Stage.shared.arrangement {Stage.shared.arrangement=plan;Stage.shared.persist()}
        if plan.kind == .single {remember(first,true)}
        managed.formUnion(plan.selected)
        present=Set(plan.selected);fits=true
        if w.isVisible {w.orderOut(nil)}
        focusApp(first,app:app,plan:plan)
        if let display=displayFor(frame),let ceiling=NSScreen.screens.first?.frame.maxY {
            chrome.show(d:d,owner:self,plan:plan,frame:frame,visible:display.visibleFrame,ceiling:ceiling)
        }
        // Never minimize on a tab switch. Hide only known single-window
        // providers, and only after the replacement is in place.
        for n in solo where !plan.selected.contains(n) {
            if let app=InstalledHarness.running(n),!app.isHidden,app.hide(){hiddenByTrio[app.processIdentifier]=app}
        }
        subscribe(plan)
    }
    private func focusApp(_ n:String,app:NSRunningApplication,plan:Arrangement) {
        if let link=destination,n=="Codex",let bundle=app.bundleURL {
            destination=nil
            let cfg=NSWorkspace.OpenConfiguration()
            cfg.activates=true;cfg.createsNewApplicationInstance=false
            let current=token
            NSWorkspace.shared.open([link],withApplicationAt:bundle,configuration:cfg){[weak self] _,error in
                DispatchQueue.main.async {
                    guard let self,self.token==current else{return}
                    if error != nil {self.fail("The link could not open. Select the chat in Codex.")}
                }
            }
        }
        // A single activation hands input to macOS. No repeat raise when
        // the user clicks an app menu, sheet, Quick Codex or a browser tab.
        if !app.isActive {app.activate(options:[])}
        let order=plan.selected.filter{$0 != n}+[n]
        layout.async{ [windows] in
            for item in order {windows.mounted(item)?.raise()}
        }
    }
    private func displayFor(_ rect:CGRect)->NSScreen?{
        guard let top=NSScreen.screens.first?.frame.maxY else{return nil}
        let body=DirectGeometry.fromAX(rect,ceiling:top)
        return NSScreen.screens.max { a,b in
            let x=a.frame.intersection(body),y=b.frame.intersection(body)
            return x.height*x.width < y.height*y.width
        }
    }
    private func subscribe(_ plan:Arrangement){
        let current=token,existing=subscriptions
        layout.async{ [weak self,windows] in
            let observers=Dictionary(uniqueKeysWithValues:plan.selected.compactMap {n -> (String,WindowEvents)? in
                guard let w=windows.mounted(n) as? WindowHandle else{return nil}
                if let old=existing[n],old.pid==w.pid,CFEqual(old.window,w.window){return (n,old)}
                return WindowEvents(w).map{(n,$0)}
            })
            DispatchQueue.main.async{ [weak self] in
                guard let self,self.token==current,self.fits else{return}
                for n in plan.selected where self.subscriptions[n] !== observers[n] {
                    self.subscriptions[n]?.stop()
                    self.subscriptions[n]=observers[n]
                    observers[n]?.start()
                }
                self.follow()
            }
        }
    }
    func notice(from ref:AXObserver,element:AXUIElement,event:String){
        guard fits,!placing,!watching,let item=subscriptions.first(where:{CFEqual($0.value.observer,ref)}) else{return}
        guard present.contains(item.key) else{return}
        if event==kAXUIElementDestroyedNotification && CFEqual(element,item.value.window){closed(item.key);return}
        if event==kAXWindowMiniaturizedNotification {chrome.hide();return}
        follow()
    }
    private func closed(_ n:String) {
        guard !placing,present.contains(n) else{return}
        layout.async{[windows] in windows.forget(n)}
        present.remove(n);launched.remove(n)
        if foregroundName==nil && !NSApp.isActive {
            end(show:false)
        }else{leave()}
    }
    // Motion is one-way. A move of the original repositions only our thin
    // strip. In a manually modified split the grips dissolve until Refit.
    private func follow(){
        guard fits,!placing,!watching,let focused=foregroundName else{
            if !placing {chrome.hide()}
            return
        }
        if readInFlight {readAgain=true;return}
        guard update==nil else{return}
        let current=token
        let item=DispatchWorkItem{[weak self] in
            guard let self,current==self.token else{return}
            self.update=nil;self.readInFlight=true
            let list=self.selection.selected
            self.layout.async{ [weak self,windows] in
                let handles=list.compactMap{windows.mounted($0) as? WindowHandle}
                let snapshots=handles.compactMap{$0.snapshot()}
                let rects=snapshots.map(\.frame)
                let hidden=snapshots.contains{$0.fullscreen || $0.minimized}
                let active=(windows.mounted(focused) as? WindowHandle)?.foreground ?? true
                DispatchQueue.main.async{ [weak self] in
                    guard let self,self.token==current else{return}
                    self.readInFlight=false
                    defer {if self.readAgain {self.readAgain=false;self.follow()}}
                    guard self.fits,let d=self.desk,let top=NSScreen.screens.first?.frame.maxY,
                          !hidden,active,self.foregroundName==focused else{self.chrome.hide();return}
                    guard rects.count==list.count,let first=rects.first else{return}
                    let area=rects.reduce(first){$0.union($1)}
                    guard let screen=self.displayFor(area) else{return}
                    if list.count==1 {self.activeTarget=area}
                    let aligned=zip(DirectGeometry.slots(self.selection,in:area),rects).allSatisfy{OriginalGeometry.aligned($0.0,$0.1)}
                    self.chrome.show(d:d,owner:self,plan:self.selection,frame:area,visible:screen.visibleFrame,ceiling:top,grips:aligned)
                }
            }
        }
        update=item;DispatchQueue.main.asyncAfter(deadline:.now()+0.024,execute:item)
    }
    func resize(_ plan:Arrangement){
        guard let d=desk,fits,!placing else{return}
        begin(plan,in:d,browser:false,link:nil,frame:activeTarget)
    }
    func select(_ n:String,in d:Desk){
        if watching {watchSingle(n,in:d);return}
        if fits && selection.selected.contains(n),let app=InstalledHarness.running(n) {
            name=n;focusApp(n,app:app,plan:selection);return
        }
        enter(n,in:d)
    }
    func retry(){
        guard name != nil,let d=desk else{return}
        begin(selection,in:d,browser:showBrowserTip,link:destination)
    }
    func reopen(){
        guard let missing,canReopen,available else{return}
        canReopen=false;message="";launchTime=Date();placing=true;allowFront=true;launch(missing)
    }
    func focusExisting(){
        guard let name,let app=InstalledHarness.running(name) else{return}
        focusApp(name,app:app,plan:selection)
    }
    func focus(browser:Bool=false){
        guard let name else{return}
        showBrowserTip=browser && name=="Codex"
        if fits {focusExisting()}else{retry()}
    }
    func request(){
        let key=kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([key:true] as CFDictionary){retry()}
        else {NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)}
    }
    private func invalidate(retainObservers:Bool=false){
        token=UUID();pending?.cancel();pending=nil;update?.cancel();update=nil;placing=false
        readInFlight=false;readAgain=false
        if !retainObservers {subscriptions.values.forEach{$0.stop()};subscriptions.removeAll()}
    }
    private func showOwner(){
        guard let w=owner,!stopped else{return}
        if !NSApp.isActive {NSApp.activate(ignoringOtherApps:true)}
        if w.isMiniaturized {w.deminiaturize(nil)}
        w.makeKeyAndOrderFront(nil)
    }
    private func unhideManaged(){
        let items=hiddenByTrio;hiddenByTrio.removeAll()
        for app in items.values where !app.isTerminated && app.isHidden {app.unhide()}
    }
    private func restore(sync:Bool=false){
        unhideManaged()
        let before=hiddenBefore
        hiddenBefore.removeAll();managed.removeAll();present.removeAll();launched.removeAll()
        let hideAgain={for app in before.values where !app.isTerminated && !app.isHidden && !app.isActive {_=app.hide()}}
        if sync {layout.sync{windows.release()};hideAgain()}
        else {
            layout.async{ [weak self,windows] in
                windows.release()
                DispatchQueue.main.async { [weak self] in
                    if self?.placing != true && self?.fits != true {hideAgain()}
                    else {self?.hiddenBefore.merge(before){prev,_ in prev}}
                }
            }
        }
    }
    private func fail(_ text:String,front:Bool=true){
        invalidate();chrome.hide();fits=false;message=text;status="Needs attention";needsTrust = !available
        restore()
        if front {showOwner()}
        else if owner?.isVisible==false {owner?.orderBack(nil)}
    }
    private func end(show:Bool){
        invalidate();chrome.hide()
        let withdrawn=fits || owner?.isVisible==false
        fits=false;watching=false;name=nil;destination=nil;canReopen=false;showBrowserTip=false;message="";status="Ready"
        restore(sync:stopped)
        if withdrawn && show{showOwner()}
    }
    func leave(){if name != nil {end(show:true)}}
    func back(_ d:Desk,to n:String?=nil,forget:Bool=false){
        guard let next=n ?? name else{return}
        if forget {remember(next,false)}
        let multi=selection.kind.count>1
        leave()
        if !multi {Stage.shared.single(next)}
        PaneHub.shared.focus(next);SessionRack.shared.use(.chat,for:next)
        d.native=true;d.google=false;d.desktopLayout=false
    }
    func layouts(_ d:Desk){
        let single=selection.kind == .single
        leave()
        if single {Stage.shared.resumeSplit()}
        d.native=true;d.google=false;d.desktopLayout=true
    }
    func team(_ d:Desk){
        leave();d.native=false;d.google=false;d.desktopLayout=false
        if !d.running{d.setMode("Team")}
    }
    func release(){if name != nil {end(show:true)}}
    func terminate(){
        stopped=true;end(show:false)
        for o in workspaceTokens{NSWorkspace.shared.notificationCenter.removeObserver(o)}
        for o in windowTokens{NotificationCenter.default.removeObserver(o)}
        workspaceTokens=[];windowTokens=[]
    }
}

struct OriginalWorkspace:View{
    @ObservedObject var d:Desk
    @ObservedObject var original:Original
    let name:String
    private var panel:some View{
        VStack(spacing:14){
            AppMark(name:name,size:60)
            if original.needsTrust {
                Text("Use Direct with "+name+" window").font(.title2.bold())
                Text("Accessibility lets Trio arrange the original window once and follow it with a small tab strip. Choose Live view to see a window inside Trio, or use Trio chat for typing.")
                    .multilineTextAlignment(.center).font(.callout).lineSpacing(3).foregroundStyle(Palette.secondary).frame(maxWidth:425)
                HStack{
                    Button("Use Trio chat"){original.back(d,forget:true)}
                    Button("Check again"){original.retry()}
                    Button("Open Accessibility settings"){original.request()}.buttonStyle(.borderedProminent).tint(Palette.fill)
                }.controlSize(.large)
                if original.alreadyOpen {
                    Button("Switch to the open "+name+" window"){original.focusExisting()}.buttonStyle(.link)
                }
                if name=="Codex" && original.showBrowserTip {
                    Text("In ChatGPT, press ⌘⇧B to open its browser.").font(.callout).foregroundStyle(Palette.secondary)
                    Button("Use Trio’s in-window browser"){BrowserShelf.shared.open(d)}.buttonStyle(.link)
                }
            } else if !original.message.isEmpty {
                Text(original.message).font(.headline).multilineTextAlignment(.center).frame(maxWidth:490)
                HStack{
                    Button("Use Trio chat"){original.back(d,forget:true)}
                    if original.canReopen {Button("Reopen main window"){original.reopen()}.buttonStyle(.borderedProminent)}
                    Button("Retry"){original.retry()}
                }.controlSize(.large)
            } else if original.fits {
                Text("Full "+name).font(.title3.bold())
                Button("Bring back "+name){original.focus()}.controlSize(.large)
                if name=="Codex"{Text("Use ⌘⇧B in ChatGPT for its original browser.").foregroundStyle(Palette.secondary)}
            } else {
                ProgressView().controlSize(.small)
                Text(original.status).font(.headline)
                Button("Use Trio chat"){original.back(d,forget:true)}.buttonStyle(.link)
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Palette.canvas,in:RoundedRectangle(cornerRadius:15))

    }
    var body:some View{
        VStack(spacing:0){
            OriginalBar(d:d,original:original)
            if original.watching {
                LiveWorkspace(d:d,original:original)
            }else{panel.padding(.horizontal,4).padding(.bottom,4)}
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.surface)
    }
}
