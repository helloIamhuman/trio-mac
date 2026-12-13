import SwiftUI
import AppKit

enum LibraryTab:String,CaseIterable,Identifiable {
    case projects="Projects",codex="Codex chats",trio="Trio chats",drafts="Drafts"
    var id:String{rawValue}
}
struct DesktopChat:Decodable,Identifiable {
    let id,title,root,model,effort:String
    let date:Double
    let project,active:Bool
}
struct ChatCatalog:Decodable { let chats:[DesktopChat];let cursor:String }
struct PreviewLog:Decodable {
    struct Message:Decodable {let user:Bool;let text:String}
    let chat:DesktopChat
    let messages:[Message]
    let latest:String
    let active,more:Bool
    func makeLog(root:String,options:OptionsReply?) throws->ThreadLog {
        guard let uuid=UUID(uuidString:chat.id),!messages.isEmpty else{
            throw Failure("No recent text to preview. Choose Full Codex to open the original chat.")
        }
        var t=ThreadLog(id:uuid,root:root,title:chat.title,date:Date(timeIntervalSince1970:chat.date))
        t.mode="Codex";t.direct=true;t.providerSession=chat.id;t.providerModel=chat.model
        t.fromLibrary=true;t.latestTurn=latest;t.allowChanges=false
        t.previewBusy=active || latest.isEmpty;t.moreMessages=more
        t.status="Codex preview"
        if let selected=options?.models.first(where:{$0.id==chat.model}) {
            t.requestedModel=selected.id
            // Don't silently request a long, persistent run from a preview.
            if selected.levels.contains(chat.effort),chat.effort != "persistent" {t.reasoning=chat.effort}
        }
        t.items=messages.map{Entry(who:$0.user ? "You":"Codex",step:$0.user ? "Codex":"Reply",kind:$0.user ? "prompt":"reply",text:$0.text)}
        return t
    }
}
struct FolderEntry:Identifiable {
    let id:String
    let label:String
    let detail:String
    let starred:Bool
}
enum Projects {
    static func short(_ path:String)->String{
        if path==SessionRack.shared.scratch || path.isEmpty{return "Trio workspace"}
        return URL(fileURLWithPath:path).lastPathComponent
    }
    static func abbreviated(_ path:String)->String {
        (path as NSString).abbreviatingWithTildeInPath
    }
    static func folder(_ raw:String)throws->String {
        guard raw.hasPrefix("/") else{throw Failure("Choose a local project folder.")}
        let url=URL(fileURLWithPath:raw).standardizedFileURL.resolvingSymlinksInPath()
        guard url.path != home.path,url.path != "/" else{throw Failure("Choose a specific project folder.")}
        var folder:ObjCBool=false
        guard FileManager.default.fileExists(atPath:url.path,isDirectory:&folder),folder.boolValue,
              FileManager.default.isReadableFile(atPath:url.path) else{
            throw Failure("This project folder is unavailable. Choose another folder or open the original in Full Codex.")
        }
        return url.path
    }
    static func list(_ roots:[String],starred:[String])->[FolderEntry] {
        var seen=Set<String>()
        return (starred+roots).compactMap {path in
            guard path.hasPrefix("/"),path != "/",path != home.path,path != SessionRack.shared.scratch,seen.insert(path).inserted else{return nil}
            return FolderEntry(id:path,label:short(path),detail:abbreviated(path),starred:starred.contains(path))
        }
    }
}
extension Desk {
    func library(_ tab:LibraryTab){
        guard !capturing,loadingFiles==0 else{return}
        libraryTab=tab
    }
    func selectProject(_ folder:String){
        if native && !desktopLayout && !quick{
            if paneRoot.isEmpty && !folder.isEmpty,let source=PaneHub.shared.current(self),source.selected==nil,
               !source.running,!source.capturing,source.loadingFiles==0,(!source.draft.isEmpty || !source.attachments.isEmpty) {
                let target=PaneHub.shared.get(source.mode,folder)
                if target.selected==nil && !target.running && target.draft.isEmpty && target.attachments.isEmpty {
                    target.draft=source.draft;target.attachments=source.attachments;target.edit=source.edit
                    target.chosenModel=source.chosenModel;target.chosenEffort=source.chosenEffort
                    source.draft="";source.attachments=[]
                }
            }
            useWorkspace(folder)
        }else if !running {
            let saved=(chosenModel,chosenEffort,automaticModel)
            useFolder(folder)
            chosenModel=saved.0;chosenEffort=saved.1;automaticModel=saved.2
        }
    }
}
final class DesktopLibrary:ObservableObject {
    @Published var data=[DesktopChat]()
    @Published var loading=false
    @Published var cursor=""
    @Published var problem=""
    @Published var opening:String?
    @Published var pinned=UserDefaults.standard.stringArray(forKey:"Trio.pinnedProjects") ?? []
    @Published var folders=[FolderEntry]()
    private var recent=[String]()
    private var fetched=Date.distantPast
    func pin(_ path:String){
        if pinned.contains(path){pinned.removeAll{$0==path}}else{pinned.insert(path,at:0)}
        UserDefaults.standard.set(pinned,forKey:"Trio.pinnedProjects")
        rebuild()
    }
    func rebuild(){
        let linked=data.filter(\.project).map(\.root)
        folders=Projects.list(recent+linked+data.map(\.root),starred:pinned)
    }
    func refresh(_ d:Desk,more:Bool=false,force:Bool=false){
        guard !loading else{return}
        recent=[d.activeRoot]+d.previousFolders+PaneHub.shared.folders+SessionRack.shared.activeFolders+d.threads.filter{!d.hiddenRecent.contains($0.id)}.map(\.root)
        if let bytes=try? Data(contentsOf:support.appendingPathComponent("Project folders.json")),
           let roots=try? JSONDecoder().decode([String].self,from:bytes){recent+=roots}
        rebuild()
        if !force && !more && !data.isEmpty && Date().timeIntervalSince(fetched)<12 {problem="";return}
        loading=true;problem=""
        LocalIndex.read(["action":"threads","cursor":more ? cursor:""],ChatCatalog.self){[weak self] result in
            guard let self else{return}
            self.loading=false
            switch result{
            case .failure(let error):
                if !more {self.data=[];self.cursor="";self.rebuild()}
                self.problem=error.localizedDescription
            case .success(let page):
                self.fetched=Date()
                var seen=Set(more ? self.data.map(\.id):[])
                let unique=page.chats.filter{seen.insert($0.id).inserted}
                if more{self.data+=unique}else{self.data=unique}
                self.cursor=page.cursor;self.rebuild()
            }
        }
    }
}
struct LibrarySheet:View {
    @ObservedObject var d:Desk
    @ObservedObject var index:DesktopLibrary
    @ObservedObject private var drafts=DraftJournal.shared
    @State var tab:LibraryTab
    @State private var search=""
    @State private var localFilter=false
    @FocusState private var entering:Bool
    var active:String {d.native ? SessionRack.shared.root(d.paneRoot):d.root}
    private func matches(_ title:String,_ path:String)->Bool{
        let text=search.trimmingCharacters(in:.whitespacesAndNewlines)
        return (text.isEmpty || title.localizedCaseInsensitiveContains(text) || path.localizedCaseInsensitiveContains(text))
        && (!localFilter || tab == .projects || path==active)
    }
    private func use(_ raw:String){
        do {
            let path=raw.isEmpty ? "":try Projects.folder(raw)
            if d.running && !d.native {throw Failure("Wait for the running team job to finish before switching its project.")}
            if d.google {d.google=false;d.native=true}
            d.selectProject(path)
            d.libraryTab=nil
        } catch {index.problem=error.localizedDescription}
    }
    private func openLocal(_ t:ThreadLog){
        if t.direct==true{
            let pane=PaneHub.shared.get(t.mode,t.root)
            guard (!pane.running || pane.selected==t.id) && !pane.capturing && pane.loadingFiles==0 else{
                index.problem="This project has a busy "+t.mode+" chat. Wait for it to finish or choose a different project.";return
            }
            PaneHub.shared.show(t,in:d)
        }else{
            guard !d.running else{index.problem="The current team job is running. Wait for it to finish.";return}
            if d.selected != t.id {d.load(t)}
            d.native=false;d.google=false
        }
        d.libraryTab=nil
    }
    private func preview(_ row:DesktopChat){
        guard index.opening==nil else{return}
        do{
            let folder=try Projects.folder(row.root)
            let pane=PaneHub.shared.get("Codex",folder)
            guard !pane.running,!pane.capturing,pane.loadingFiles==0 else{throw Failure("Codex is busy in this folder. Wait for it to finish.")}
            index.opening=row.id;index.problem=""
            LocalIndex.read(["action":"read","id":row.id,"root":row.root],PreviewLog.self){ result in
                guard index.opening==row.id,d.libraryTab != nil else{return}
                index.opening=nil
                do{
                    let preview=try result.get()
                    guard preview.chat.id==row.id,try Projects.folder(preview.chat.root)==folder else{throw Failure("This project changed. Refresh and try again.")}
                    let log=try preview.makeLog(root:folder,options:ModelBank.shared.choices)
                    if pane.selected==log.id {pane.load(log)}
                    openLocal(log)
                }catch{index.problem=error.localizedDescription}
            }
        }catch{index.problem=error.localizedDescription}
    }
    private func recover(_ note:DraftText){
        let k=note.id
        do{
            let scratch=SessionRack.shared.scratch
            if !k.root.isEmpty && k.root != scratch && k.root != d.quickFolder.path {
                guard try Projects.folder(k.root)==k.root else{throw Failure("The original folder has moved. Copy this text into another draft.")}
            }
            if note.preview,let id=k.chat {
                let row=DesktopChat(id:id.uuidString.lowercased(),title:"",root:k.root,model:"",effort:"",date:0,project:false,active:false)
                preview(row);return
            }
            if k.channel=="Quick Codex" {
                let controller=QuickController.shared
                controller.prepare()
                guard let q=controller.quickDesk else{throw Failure("Open Quick Codex with ⌥Space to resume this draft.")}
                try q.reopenDraft(note)
                d.libraryTab=nil
                DispatchQueue.main.asyncAfter(deadline:.now()+0.25){controller.showQuick()}
                return
            }
            if k.channel=="Collaboration" {
                try d.reopenDraft(note)
                d.native=false;d.desktopLayout=false;d.google=false
            }else{
                guard names.contains(k.channel) else{throw Failure("Unrecognized draft. Copy its text instead.")}
                let target=PaneHub.shared.get(k.channel,k.root)
                try target.reopenDraft(note)
                d.useWorkspace(k.root==scratch ? "":k.root)
                if !d.native || !Stage.shared.arrangement.selected.contains(k.channel){Stage.shared.single(k.channel)}
                PaneHub.shared.focus(k.channel);SessionRack.shared.use(.chat,for:k.channel)
                d.native=true;d.desktopLayout=false;d.google=false
            }
            d.libraryTab=nil
        }catch{index.problem=error.localizedDescription}
    }
    private func firstMatch(){
        guard !search.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,index.opening==nil else{return}
        switch tab{
        case .projects:if let row=index.folders.first(where:{matches($0.label,$0.id)}){use(row.id)}
        case .codex:if let row=index.data.first(where:{matches($0.title,$0.root)}){preview(row)}
        case .trio:if let row=d.threads.first(where:{!d.hiddenRecent.contains($0.id) && matches($0.title,$0.root)}){openLocal(row)}
        case .drafts:if let row=drafts.all.first(where:{matches($0.text,$0.id.root)}),drafts.enabled{recover(row)}
        }
    }
    private func full(_ row:DesktopChat){
        guard UUID(uuidString:row.id) != nil else{return}
        d.libraryTab=nil
        DispatchQueue.main.asyncAfter(deadline:.now()+0.22){Original.shared.enter("Codex",in:d,chat:row.id)}
    }
    private var searchBar:some View{
        HStack(spacing:9){
            Image(systemName:"magnifyingglass").foregroundStyle(Palette.secondary)
            TextField(tab == .projects ? "Search folders and paths":"Search chats or folders",text:$search)
                .textFieldStyle(.plain).focused($entering).onSubmit{firstMatch()}
            if !search.isEmpty {ToolButton("xmark.circle.fill","Clear search"){search="";entering=true}}
            if tab == .drafts {Image(systemName:"internaldrive").foregroundStyle(Palette.secondary).help("Drafts stay on this Mac")}
            else if index.loading{ProgressView().controlSize(.small)}
            else{ToolButton("arrow.clockwise","Refresh Codex library"){index.refresh(d,force:true)}}
        }.padding(.horizontal,11).frame(height:40).background(Palette.surface,in:RoundedRectangle(cornerRadius:11))
            .overlay(RoundedRectangle(cornerRadius:11).stroke(Palette.rule))
    }
    private func rowLabel(_ icon:String,_ label:String,_ hint:String,_ date:Date?=nil,checked:Bool=false)->some View {
        HStack(spacing:11){
            if icon=="folder" {Image(systemName:"folder.fill").font(.system(size:19)).foregroundStyle(Palette.ocean).frame(width:28)}
            else{AppMark(name:icon,size:28)}
            VStack(alignment:.leading,spacing:4){
                Text(verbatim:label).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.tail)
                Text(verbatim:hint).font(.system(size:11.5)).foregroundStyle(Palette.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength:3)
            if checked {Image(systemName:"checkmark.circle.fill").foregroundStyle(Palette.mint)}
            if let date {Text(date,format:.dateTime.month(.abbreviated).day().year(.twoDigits)).font(.caption).monospacedDigit().foregroundStyle(Palette.secondary)}
        }.padding(.horizontal,3).frame(height:41).contentShape(Rectangle())
    }
    @ViewBuilder private var results:some View {
        switch tab {
        case .projects:
            let list=index.folders.filter{matches($0.label,$0.id)}
            if d.native && search.isEmpty {
                Button{use("")}label:{rowLabel("Team","Trio workspace","Chat without choosing a project",checked:d.paneRoot.isEmpty)}
                    .buttonStyle(HoverButton(active:d.paneRoot.isEmpty,pad:5))
            }
            ForEach(list){f in
                HStack(spacing:5) {
                    Button{use(f.id)}label:{rowLabel("folder",f.label,f.detail,checked:f.id==active)}
                        .buttonStyle(HoverButton(active:f.id==active,pad:5)).help(f.id)
                    ToolButton(f.starred ? "pin.fill":"pin",f.starred ? "Unpin "+f.label:"Pin "+f.label,active:f.starred){index.pin(f.id)}
                }
            }
            if list.isEmpty && !index.loading {empty("Choose a folder or try another search.")}
        case .codex:
            let list=index.data.filter{matches($0.title,$0.root)}
            ForEach(list){row in
                HStack(spacing:8) {
                    Button{preview(row)}label:{
                        rowLabel("Codex",row.title,Projects.short(row.root)+(row.model.isEmpty ? "":"  ·  "+row.model),Date(timeIntervalSince1970:row.date))
                    }.buttonStyle(HoverButton(pad:5)).help("Preview in Trio · "+Projects.abbreviated(row.root))
                    if index.opening==row.id {ProgressView().controlSize(.small)}
                    Button("Full Codex"){full(row)}.controlSize(.small).help("Open this chat in the original desktop app")
                }
            }
            if list.isEmpty && !index.loading {empty("No matching desktop chats. Try another search or choose All folders.")}
        case .drafts:
            let entries=drafts.all.filter{matches($0.text,$0.id.root)}
            if !drafts.issue.isEmpty {Text(drafts.issue).font(.callout).foregroundStyle(Palette.amber)}
            if !drafts.enabled {
                empty("Local draft recovery is paused. Enable it below to access saved drafts.")
            }else if entries.isEmpty {
                empty(search.isEmpty ? "Unsent text will appear here. Files, screenshots and page attachments stay in memory.":"No matching drafts.")
            }else{
                ForEach(entries){item in
                    HStack(spacing:6){
                        Button{recover(item)}label:{
                            rowLabel(item.icon,item.title,item.id.channel+"  ·  "+item.folder+(item.id.chat==nil ? "  ·  New chat":""),item.updated)
                        }.buttonStyle(HoverButton(pad:5)).help("Resume draft in "+item.id.channel+" · "+item.folder)
                        ToolButton("doc.on.doc","Copy draft text"){
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(item.text,forType:.string)
                        }
                    }
                }
            }
        case .trio:
            let list=d.threads.filter{!d.hiddenRecent.contains($0.id) && matches($0.title,$0.root)}
            ForEach(list){log in
                Button{openLocal(log)}label:{
                    rowLabel(log.mode,log.title,Projects.short(log.root)+"  ·  "+(log.mode=="Team" ? "Collaboration":log.mode),log.date)
                }.buttonStyle(HoverButton(pad:5))
            }
            if list.isEmpty {empty("No matching Trio chats. Use Codex chats for your original conversations.")}
        }
    }
    func empty(_ message:String)->some View{
        Text(message).font(.callout).foregroundStyle(Palette.secondary).frame(maxWidth:.infinity).padding(.vertical,28)
    }
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("Projects & chats").font(.system(size:21,weight:.semibold))
                Spacer()
                Button("Done"){d.libraryTab=nil}.keyboardShortcut(.cancelAction)
            }
            HStack(spacing:15){
                Picker("Show",selection:$tab){
                    ForEach(LibraryTab.allCases){t in Text(t.rawValue).tag(t)}
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:453)
                Spacer()
                if tab != .projects && !active.isEmpty{
                    Button(localFilter ? "This folder":"All folders"){localFilter.toggle()}.buttonStyle(HoverButton(active:localFilter)).font(.callout)
                        .help("Limit chats to "+Projects.short(active))
                }
            }
            searchBar
            if !index.problem.isEmpty {
                Text(index.problem).font(.callout).foregroundStyle(Palette.amber).fixedSize(horizontal:false,vertical:true)
            }
            ScrollView{
                LazyVStack(alignment:.leading,spacing:1){
                    results
                    if !index.cursor.isEmpty && (tab == .projects || tab == .codex) {Button("Load more"){index.refresh(d,more:true)}.disabled(index.loading)}
                }.padding(.trailing,10).disabled(index.opening != nil)
            }.id(tab.rawValue+search+String(localFilter))
            Line()
            HStack(spacing:10){
                if tab == .projects{
                    Text("Choose a folder for "+(d.native ? "Trio’s chat panes.":"Collaboration.")).font(.callout).foregroundStyle(Palette.secondary)
                    Spacer()
                    Button("Browse folders…",systemImage:"folder.badge.plus"){
                        d.libraryTab=nil
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.30){d.choose()}
                    }.controlSize(.large).buttonStyle(.borderedProminent).tint(Palette.fill)
                }else if tab == .drafts{
                    Toggle("Save unsent text on this Mac",isOn:Binding(get:{drafts.enabled},set:{drafts.setEnabled($0)})).toggleStyle(.switch).controlSize(.small)
                    Spacer()
                    Text("Reattach files after restarting.").font(.caption).foregroundStyle(Palette.secondary)
                }else{
                    Text(tab == .codex ? "Click a chat to preview it. Sending in Trio starts a branch. Full Codex opens the original.":"Saved on this Mac. Hidden chats are available from the sidebar.")
                        .font(.callout).foregroundStyle(Palette.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }.frame(minHeight:32)
        }.padding(21).frame(width:645,height:535).background(Palette.canvas)
        .onAppear{if tab == .codex || tab == .projects {index.refresh(d);ModelBank.shared.refresh()};entering=true}
        .onDisappear{index.opening=nil;index.problem=""}
        .onChange(of:tab){_,value in
            index.opening=nil;index.problem="";search="";entering=true
            if (value == .codex || value == .projects) && index.data.isEmpty {index.refresh(d);ModelBank.shared.refresh()}
        }
    }
}
