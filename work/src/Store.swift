import SwiftUI
import AppKit
import ApplicationServices

let home = FileManager.default.homeDirectoryForCurrentUser
#if TRIO_TEST
let support = FileManager.default.temporaryDirectory.appendingPathComponent("Trio-Tests-"+UUID().uuidString,isDirectory:true)
#else
let support = home.appendingPathComponent("Library/Application Support/Trio",isDirectory:true)
#endif
let names = ["Antigravity","Codex","DeepSeek"]
enum InstallPaths {
    static func app(_ file:String,systemFirst:Bool=false)->String {
        let roots=["/Applications",home.path+"/Applications"]
        let options=(systemFirst ? roots:Array(roots.reversed())).map{$0+"/"+file+".app"}
        return options.first{FileManager.default.fileExists(atPath:$0)} ?? options[0]
    }
    static func tool(_ name:String,preferred:String)->String {
        let choices=[preferred,home.path+"/.local/bin/"+name,"/opt/homebrew/bin/"+name,"/usr/local/bin/"+name]
        return choices.first{FileManager.default.isExecutableFile(atPath:$0)} ?? preferred
    }
}
let apps = ["Codex":InstallPaths.app("ChatGPT",systemFirst:true),"Antigravity":InstallPaths.app("Antigravity"),"DeepSeek":InstallPaths.app("DeepSeek Harness")]
let ids = ["Codex":"com.openai.codex","Antigravity":"com.google.antigravity","DeepSeek":"com.deepseek.dsh"]
let roles = ["Antigravity":"Design & acceptance","Codex":"Build & verification","DeepSeek":"Inventory only"]
let icons = apps.mapValues { NSWorkspace.shared.icon(forFile:$0) }
let pythonURL = URL(fileURLWithPath:["/opt/homebrew/bin/python3","/usr/local/bin/python3","/usr/bin/python3"].first{FileManager.default.isExecutableFile(atPath:$0)} ?? "/usr/bin/python3")
struct Entry: Codable, Identifiable {
    var id = UUID()
    var who:String
    var step:String
    var kind:String
    var text:String
    var fileNames:[String]?
    var actions:[StepRecord]?
    var modelLabel:String?
}
struct ThreadLog: Codable, Identifiable {
    var id = UUID()
    var root:String
    var title:String
    var date = Date()
    var items = [Entry]()
    var status = ""
    var mode = "Team"
    var profile:String?
    var calls:Int?
    var limit:Int?
    var activeSteps:[String:String]?
    var direct:Bool?
    var providerSession:String?
    var providerModel:String?
    var allowChanges:Bool?
    var requestedModel:String?
    var reasoning:String?
    var fromLibrary:Bool?
    var latestTurn:String?
    var previewBusy:Bool?
    var moreMessages:Bool?
    var automaticChoice:String?
    var routeReason:String?
    var autoCeiling:String?
    var matchModel:Bool?
    var geminiModel:String?
    var deepseekModel:String?
}
struct Wire:Decodable { let who,step,kind,text:String }

final class Desk: ObservableObject {
    let quick:Bool
    let paneName:String?
    @Published var streaming=""
    @Published var activities=[StepRecord]()
    @Published var question:PaneRequest?
    @Published var currentModel=""
    @Published var chosenModel=""
    @Published var geminiModel=""
    @Published var inventoryModel:InventoryModel = .flash
    @Published var automaticModel=true
    var adaptiveModel:Bool {mode=="Team" && profile=="Auto" && automaticModel && chosenModel.isEmpty && chosenEffort.isEmpty}
    @Published var chosenEffort=""
    @Published var autoCeiling:String={
        let value=UserDefaults.standard.string(forKey:"autoCeiling") ?? "Serious"
        return ["Balanced","Serious","All Out"].contains(value) ? value:"Serious"
    }()
    @Published var libraryTab:LibraryTab?
    lazy var libraryIndex=DesktopLibrary()
    var previousFolders:[String] {UserDefaults.standard.stringArray(forKey:"Trio.recentProjects") ?? []}
    func trackFolder(_ path:String) {
        guard !path.isEmpty,path != SessionRack.shared.scratch,path != quickFolder.path else{return}
        let folders=[path]+previousFolders.filter{$0 != path}
        UserDefaults.standard.set(Array(folders.prefix(32)),forKey:"Trio.recentProjects")
    }
    var inputPipe:FileHandle?
    var queuedStaging:URL?
    var buffered=[DraftKey:BufferedDraft]()
    var loadingDraft=false
    weak var owner:NSWindow?
    weak var input:InputArea?
    @Published var profile="Auto"
    @Published var google=false
    @Published var loading=false
    var lastRefresh=Date.distantPast
    var pendingRefresh=false
    var scheduledUsageRefresh:DispatchWorkItem?
    @Published var limits=[String:[Limit]]()
    @Published var failedLimits=Set<String>()
    @Published var used=0
    @Published var cap=0
    lazy var web=WebDesk()
    @Published var root:String
    @Published var workspaceRoot:String?
    var paneRoot:String {workspaceRoot ?? root}
    var activeRoot:String {native && !desktopLayout ? paneRoot:root}
    @Published var threads=[ThreadLog]()
    @Published var selected:UUID?
    @Published var mode="Team"
    @Published var edit=false
    @Published var draft="" { didSet {if draft != oldValue {changedDraft()}} }
    @Published var running=false
    @Published var busy=[String:String]()
    @Published var status=""
    @Published var warning=""
    @Published var sidebar=true
    @Published var attachments=[Attachment]() { didSet {if attachments.count != oldValue.count {changedDraft()}} }
    @Published var loadingFiles=0
    @Published var capturing=false
    @Published var showCaptureHelp=false
    @Published var inputFocus=0
    @Published var teamColumns=false
    @Published var native=false
    @Published var desktopLayout=false
    @Published var openInfo=false
    @Published var openAccess=false
    @Published var hiddenRecent=Set<UUID>()
    @Published var openQuota=false
    var contextID=UUID()
    var process:Process?
    var turn:UUID?
    var suspendedFiles=[Attachment]()
    var initialText=""
    var store:URL {support.appendingPathComponent(quick ? "Quick Chats" : "Conversations")}
    var thread:ThreadLog? {guard let selected else{return nil};return threads.first{$0.id==selected}}
    var quickFolder:URL {support.appendingPathComponent("Quick Workspace",isDirectory:true)}
    var projectName:String {
        if root.isEmpty{return "Choose project"}
        if quick && root==quickFolder.path{return "No project"}
        return URL(fileURLWithPath:root).lastPathComponent
    }
    var canSend:Bool {
        thread?.previewBusy != true && !running && !capturing && loadingFiles==0 && (!draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !attachments.isEmpty) && (acceptsFiles || attachments.isEmpty)
    }
    init(quick:Bool=false,paneName:String?=nil,project:String?=nil) {
        self.paneName=paneName
        self.quick=quick
        self.root=quick ? support.appendingPathComponent("Quick Workspace").path : (UserDefaults.standard.string(forKey:"root") ?? "")
        loadPreferences()
        if let paneName {
            root=project ?? SessionRack.shared.scratch
            mode=paneName;edit=(paneName=="Antigravity" || paneName=="Codex")
            restoreTextIfAvailable();return
        }
        if quick {mode="Codex"}
        else {
            // A previously arranged desktop must never launch a separate app at startup.
            native=UserDefaults.standard.object(forKey:"openWorkspace") as? Bool ?? true
            workspaceRoot=UserDefaults.standard.string(forKey:"workspaceRoot")
            hiddenRecent=Set((UserDefaults.standard.stringArray(forKey:"hiddenRecent") ?? []).compactMap(UUID.init(uuidString:)))
        }
        if let data=try? Data(contentsOf:support.appendingPathComponent("limits.json")),let cached=try? JSONDecoder().decode([String:[Limit]].self,from:data) {
            limits=cached
        }
        restoreTextIfAvailable()
        let base=store
        DispatchQueue.global(qos:.userInitiated).async {
            var list=[ThreadLog]()
            for u in (try? FileManager.default.contentsOfDirectory(at:base,includingPropertiesForKeys:nil)) ?? [] where u.pathExtension=="json" {
                if var t=try? JSONDecoder().decode(ThreadLog.self,from:Data(contentsOf:u)) {
                    if t.status=="Running" || t.status=="Stopping…" {t.status="Interrupted · check files";t.activeSteps=nil}
                    list.append(t)
                }
            }
            let sorted=list.sorted{$0.date > $1.date}
            DispatchQueue.main.async {
                let existing=Set(self.threads.map(\.id))
                self.threads+=sorted.filter{!existing.contains($0.id)}
            }
        }
    }
    func save() {
        guard let t=thread else{return}
        HistoryWriter.shared.save(t,to:store.appendingPathComponent(t.id.uuidString+".json")){[weak self] error in
            self?.warning="Could not save this conversation. "+error.localizedDescription
        }
    }
    func hideRecent(_ id:UUID,_ hide:Bool) {
        if hide {hiddenRecent.insert(id)} else{hiddenRecent.remove(id)}
        UserDefaults.standard.set(hiddenRecent.map(\.uuidString),forKey:"hiddenRecent")
    }
    func newChat(keepDraft:Bool=false,enteringHistory:Bool=false) {
        guard !running && !capturing && loadingFiles==0 else{return}
        // A second New on an empty conversation must not erase unsent text.
        if !enteringHistory && !keepDraft && selected==nil && (!draft.isEmpty || !attachments.isEmpty){
            focusComposer();return
        }
        if !keepDraft && (enteringHistory || selected != nil) {stashDraft()}
        let previous=loadingDraft;loadingDraft=true
        defer{loadingDraft=previous}
        contextID=UUID();used=0;google=false;selected=nil
        if isPane {threads=[]}
        currentModel="";streaming="";activities=[];question=nil;loadPreferences()
        if !keepDraft {draft="";attachments=[]}
        initialText="";suspendedFiles=[];status="";busy=[:];edit=isPane && mode != "DeepSeek";warning="";showCaptureHelp=false
        if !enteringHistory && !keepDraft {restoreTextIfAvailable()}
        inputFocus+=1
    }
    func focusComposer() {
        inputFocus+=1
        if let input,input.window===owner {input.focusForChat(whenVacant:false)}
    }
    func presentPicker(_ picker:NSOpenPanel, accept:@escaping ([URL])->Void) {
        guard let owner,owner.attachedSheet==nil,!capturing else{return}
        let token=contextID
        if quick {picker.level = .floating}
        picker.beginSheetModal(for:owner) { [weak self] result in
            guard let self,self.contextID==token else{return}
            if result == .OK {accept(picker.urls)}
            DispatchQueue.main.async {self.focusComposer()}
        }
    }
    func choose(then completion:(()->Void)?=nil) {
        let workspace=native && !desktopLayout && !quick && !isPane
        guard !running || workspace else{return}
        let picker=NSOpenPanel()
        picker.canChooseDirectories=true;picker.canChooseFiles=false;picker.prompt="Use project"
        picker.canCreateDirectories=true;picker.title="Choose project"
        if !activeRoot.isEmpty && activeRoot != quickFolder.path {picker.directoryURL=URL(fileURLWithPath:activeRoot).deletingLastPathComponent()}
        presentPicker(picker){ [weak self] urls in
            guard let self,let url=urls.first?.resolvingSymlinksInPath() else{return}
            guard url.path != home.path && url.path != "/" else {self.warning="Choose a specific project folder.";return}
            if workspace {self.selectProject(url.path);completion?();return}
            let previouslyAllowed=self.edit && self.root.isEmpty
            let hadDraft=self.selected==nil && self.root.isEmpty && (!self.draft.isEmpty || !self.attachments.isEmpty)
            let key=DraftKey(channel:self.draftKey.channel,root:url.path,chat:nil)
            let clash=hadDraft && (self.buffered[key] != nil || DraftJournal.shared.get(key) != nil)
            self.selectProject(url.path)
            if clash {self.warning="This folder already has a draft. Your previous text is in Drafts.";return}
            if previouslyAllowed {self.edit=true}
            completion?()
        }
    }
    // Browsing another project in Chat must never retarget a live team job,
    // its pending attachments, or its existing conversation.
    func useWorkspace(_ path:String){
        guard !quick,!isPane else{return}
        trackFolder(path)
        workspaceRoot=path
        UserDefaults.standard.set(path,forKey:"workspaceRoot")
        if !running && selected==nil && !capturing && loadingFiles==0 && draft.isEmpty && attachments.isEmpty {
            root=path;restoreTextIfAvailable()
            UserDefaults.standard.set(path,forKey:"root")
        }
    }
    func useFolder(_ path:String){
        guard !running && !capturing && loadingFiles==0 && root != path else{return}
        let original=draftKey
        let target=DraftKey(channel:original.channel,root:path,chat:nil)
        let migrate=(root.isEmpty || (quick && root==quickFolder.path)) && selected==nil &&
            (!draft.isEmpty || !attachments.isEmpty) && buffered[target]==nil && DraftJournal.shared.get(target)==nil
        newChat(keepDraft:migrate,enteringHistory:true)
        root=path;trackFolder(path)
        if migrate {DraftJournal.shared.clear(original);changedDraft()}else{restoreTextIfAvailable()}
        if !quick {
            #if !TRIO_TEST
            UserDefaults.standard.set(root,forKey:"root");UserDefaults.standard.removeObject(forKey:"workspaceRoot")
            #endif
            workspaceRoot=nil
        }
    }
    func load(_ t:ThreadLog) {
        guard !running && !capturing && loadingFiles==0 else{return}
        if isPane && (t.direct != true || t.mode != paneName || t.root != root) {return}
        newChat(enteringHistory:true)
        if isPane {threads=[t]}
        used=t.calls ?? 0;cap=t.limit ?? 0;selected=t.id;root=t.root;status=t.status
        profile=profiles.contains(t.profile ?? "") ? t.profile! : "Auto"
        setMode(t.mode)
        chosenModel=t.requestedModel ?? "";chosenEffort=t.reasoning ?? ""
        geminiModel=t.geminiModel ?? ""
        inventoryModel=InventoryModel(rawValue:t.deepseekModel ?? "") ?? .flash
        if mode=="Team" {currentModel=t.providerModel ?? ""}
        automaticModel=t.matchModel ?? chosenModel.isEmpty
        if let limit=t.autoCeiling,["Balanced","Serious","All Out"].contains(limit){autoCeiling=limit}
        if isPane {edit=mode != "DeepSeek" && (t.allowChanges ?? true);currentModel=t.providerModel ?? ""}
        restoreTextIfAvailable()
    }
    func setMode(_ value:String) {
        guard !running,paneName==nil || value==paneName else{return}
        google=false;mode=value;edit=false;warning=""
        inputFocus+=1
    }
    func record(){
        guard let i=threads.firstIndex(where:{$0.id==selected}) else{return}
        threads[i].calls=used;threads[i].limit=cap;threads[i].activeSteps=busy
        threads[i].status=status;threads[i].date=Date()
        save()
        publishToSidebar(threads[i])
        PaneHub.shared.update(self)
    }
    func receive(_ e:Wire) {
        guard let i=threads.firstIndex(where:{$0.id==selected}) else{return}
        switch e.kind {
        case "route":
            guard mode=="Team",let maximum=caps[e.step],maximum<=autoMaximum else{return}
            cap=maximum;threads[i].automaticChoice=e.step;threads[i].routeReason=e.text
            threads[i].items.append(Entry(who:"Trio",step:"Auto",kind:"route",text:"Auto chose "+e.step+" · up to "+String(maximum)+" calls\n"+e.text))
            record();return
        case "session":
            if (isPane || quick), UUID(uuidString:e.text) != nil {threads[i].providerSession=e.text;threads[i].fromLibrary=false;threads[i].latestTurn=nil;record()}
            return
        case "model":
            currentModel=e.text;threads[i].providerModel=e.text;return
        case "begin":
            streaming="";busy[e.who]="Replying";return
        case "delta":
            if streaming.utf8.count<120000 {streaming+=e.text}
            return
        case "progress":
            streaming="";busy[e.who]=e.text;return
        case "activity":
            if activities.count<120 {activities.append(StepRecord(title:e.text,blocked:e.step=="blocked"))}
            busy[e.who]="Working";return
        case "gate":
            question=try? JSONDecoder().decode(PaneRequest.self,from:Data(e.text.utf8))
            busy[e.who]="Needs your input";PaneHub.shared.update(self);return
        case "gateClosed":
            question=nil;busy[e.who]="Working";PaneHub.shared.update(self);return
        default:break
        }
        if e.kind=="done"{
            status=e.text;busy=[:]
            if !status.hasPrefix("Needs attention") && status != "Stopped" {suspendedFiles=[];initialText=""}
            record();return
        }
        if e.kind=="start"{used+=1;busy[e.who]=e.step;record();return}
        busy[e.who]=nil
        streaming=""
        threads[i].items.append(Entry(who:e.who,step:e.step,kind:e.kind,text:e.text,actions:activities.isEmpty ? nil:activities,modelLabel:e.kind=="reply" && !e.text.hasPrefix("No eligible filenames.") ? selectedLabel(e.who):nil))
        activities=[];record()
    }
    func stop(){
        guard running else{return}
        status="Stopping…"
        if let turn,let queuedStaging,ProjectLanes.shared.cancelQueued(turn) {
            end(turn,staging:queuedStaging,failure:nil);return
        }
        if process?.isRunning==true {process?.terminate()}
    }
    func recoverDraft(){
        guard !running,draft.isEmpty,attachments.isEmpty else{return}
        attachments=suspendedFiles;draft=initialText;inputFocus+=1
    }
    func send(){
        guard canSend else{return}
        if root.isEmpty {
            let expected=draft,files=attachments.map(\.id)
            choose{[weak self] in
                guard let self,!self.root.isEmpty else{return}
                guard self.draft==expected && self.attachments.map(\.id)==files else{
                    self.warning="This project has another draft. Choose Drafts in Projects & chats to recover the previous one.";return
                }
                self.send()
            }
            return
        }
        if (quick && root==quickFolder.path) || (isPane && root==SessionRack.shared.scratch) {
            do {try FileManager.default.createDirectory(at:URL(fileURLWithPath:root),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
            catch{warning=error.localizedDescription;return}
        }
        guard FileManager.default.fileExists(atPath:root) else {warning="Project folder unavailable. Choose another folder.";return}
        let options=ModelBank.shared
        let option=options.selected(chosenModel)
        if usesCodex,options.choices != nil && ((!chosenModel.isEmpty && option==nil) || (!chosenEffort.isEmpty && option?.levels.contains(chosenEffort) != true)) {
            warning="This selection is unavailable. Choose a Codex model and reasoning level."
            return
        }
        if mode=="Team",!geminiModel.isEmpty,GeminiBank.shared.current, GeminiBank.shared.lookup(geminiModel)==nil {
            warning="Your selected Gemini model is unavailable. Choose a different Gemini model or Antigravity default."
            return
        }
        let userText=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        let prompt=userText.isEmpty ? "Describe the attached material and highlight what matters." : userText
        var log=thread ?? ThreadLog(root:root,title:String(prompt.prefix(58)))
        if let index=threads.firstIndex(where:{$0.id==log.id}) {threads.remove(at:index)}
        if log.fromLibrary==true && log.id==UUID(uuidString:log.providerSession ?? "") {log.id=UUID()}
        let history=log.items.suffix(12).filter{$0.kind != "error" && ($0.who=="You" || (mode=="Team" && $0.who != "DeepSeek") || $0.who==mode)}.map{$0.who+": "+String($0.text.suffix(2200))}.joined(separator:"\n")
        let resolvedProfile=resolved
        log.items.append(Entry(who:"You",step:mode,kind:"prompt",text:prompt,fileNames:attachments.isEmpty ? nil:attachments.map(\.name)))
        log.mode=mode;log.profile=profile;log.date=Date()
        log.requestedModel=chosenModel;log.reasoning=chosenEffort;log.matchModel=automaticModel
        if mode=="Team" {
            log.geminiModel=geminiModel;log.deepseekModel=inventoryModel.rawValue
            currentModel="";log.providerModel=nil
        }
        log.autoCeiling=autoCeiling;log.automaticChoice=nil;log.routeReason=nil
        if isPane {log.direct=true;log.allowChanges=edit}
        suspendedFiles=attachments;initialText=userText;clearSentDraft()
        threads.insert(log,at:0);selected=log.id
        streaming="";activities=[];question=nil
        used=0;cap=mode=="Team" ? maximumCalls:1
        let model=usesCodex ? chosenModel:""
        let level=usesCodex ? chosenEffort:""
        let payload:[String:Any]=["geminiModel":mode=="Team" ? geminiModel:"","deepseekModel":mode=="Team" ? inventoryModel.rawValue:"","model":model,"effort":level,"matchModel":adaptiveModel,"levels":option?.levels ?? [],"ceiling":autoCeiling,"fromLibrary":log.fromLibrary==true,"latest":log.latestTurn ?? "","profile":resolvedProfile,"mode":mode,"direct":isPane || quick,"session":log.providerSession ?? "","edit":writesProject,"root":root,"history":history,"prompt":prompt]
        let request=UUID()
        turn=request;running=true;status="Running";busy=[:];warning="";record()
        let staging=FileManager.default.temporaryDirectory.appendingPathComponent("Trio-"+request.uuidString)
        let sources=suspendedFiles
        DispatchQueue.global(qos:.userInitiated).async {
            do{
                if !sources.isEmpty {try FileManager.default.createDirectory(at:staging,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])}
                var req=payload
                req["attachments"]=try sources.map{try $0.wire(in:staging)}
                let data=try JSONSerialization.data(withJSONObject:req)
                DispatchQueue.main.async{
                    if self.status=="Stopping…" {self.end(request,staging:staging,failure:nil);return}
                    if self.writesProject {
                        let live=ProjectLanes.shared.submit(request,folder:self.root){
                            self.queuedStaging=nil
                            self.start(data,request:request,staging:staging)
                        }
                        if !live {
                            self.queuedStaging=staging
                            self.busy[self.mode]="Waiting for another edit in this project"
                            self.record()
                        }
                    }else{self.start(data,request:request,staging:staging)}
                }
            }catch{DispatchQueue.main.async{self.end(request,staging:staging,failure:error.localizedDescription)}}
        }
    }
    private func start(_ data:Data, request:UUID, staging:URL){
        guard turn==request && status != "Stopping…" else {end(request,staging:staging,failure:nil);return}
        let p=Process(), stdin=Pipe(), stdout=Pipe(), stderr=Pipe()
        p.executableURL=pythonURL
        p.arguments=["-I","-B","-u",Bundle.main.path(forResource:"engine",ofType:"py")!]
        p.standardInput=stdin;p.standardOutput=stdout;p.standardError=stderr
        do {
            try p.run()
            process=p
            busy=[:]
            let duplex=isPane || quick
            if duplex {inputPipe=stdin.fileHandleForWriting}
            DispatchQueue.global(qos:.utility).async {while !stderr.fileHandleForReading.availableData.isEmpty {}}
            DispatchQueue.global(qos:.userInitiated).async {
                try? stdin.fileHandleForWriting.write(contentsOf:data+Data([10]))
                if !duplex {try? stdin.fileHandleForWriting.close()}
                var buffer=Data()
                while true {
                    let data=stdout.fileHandleForReading.availableData
                    if data.isEmpty {break}
                    buffer.append(data)
                    while let pos=buffer.firstIndex(of:10) {
                        let line=buffer[..<pos];buffer.removeSubrange(...pos)
                        if let event=try? JSONDecoder().decode(Wire.self,from:line) {
                            DispatchQueue.main.async {if self.turn==request {self.receive(event)}}
                        }
                    }
                }
                p.waitUntilExit()
                DispatchQueue.main.async {self.end(request,staging:staging,failure:nil)}
            }
        }catch{end(request,staging:staging,failure:error.localizedDescription)}
    }
    private func end(_ request:UUID,staging:URL,failure:String?){
        ProjectLanes.shared.finish(request)
        // Only discard the private, per-request staging area that this instance created.
        if staging.lastPathComponent=="Trio-"+request.uuidString {try? FileManager.default.removeItem(at:staging)}
        guard turn==request else{return}
        if status=="Running" || status=="Stopping…" {
            status=status=="Stopping…" ? "Stopped" : "Needs attention · "+(failure ?? "The local process ended early.")
        }
        try? inputPipe?.close()
        inputPipe=nil;queuedStaging=nil
        streaming="";activities=[];question=nil
        running=false;process=nil;turn=nil;busy=[:];record()
        if !quick && !isPane {refresh(afterRun:true)}
        else{NotificationCenter.default.post(name:.quickFinished,object:nil)}
        if !isPane || PaneHub.shared.focused==mode {inputFocus+=1}
    }
    func open(_ name:String){
        guard let path=apps[name] else{return}
        NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:path),configuration:.init()){_,e in
            if let e=e { DispatchQueue.main.async {self.warning=e.localizedDescription} }
        }
    }
}
extension Notification.Name{
    static let quickFinished=Notification.Name("Trio.quickFinished")
    static let toggleQuick=Notification.Name("Trio.toggleQuick")
}
