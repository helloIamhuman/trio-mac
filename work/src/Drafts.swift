import SwiftUI
import AppKit

// Only user-typed text and its routing metadata may cross an app restart.
// File paths for attachments, web content, pictures, previews and access
// permissions are deliberately absent. Nothing here can start a provider turn.
struct DraftKey:Hashable,Codable {
    let channel:String
    let root:String
    let chat:UUID?
}
struct DraftText:Identifiable,Codable,Equatable {
    let id:DraftKey
    let text:String
    let updated:Date
    let attachmentCount:Int
    let preview:Bool
    var title:String {
        String(text.prefix(130)).split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
    }
    var folder:String {
        if id.channel=="Quick Codex" && id.root==support.appendingPathComponent("Quick Workspace").path{return "No project"}
        return Projects.short(id.root)
    }
    var icon:String {
        switch id.channel {
        case "Quick Codex":return "Codex"
        case "Collaboration":return "Team"
        default:return id.channel
        }
    }
}
struct BufferedDraft {
    let text:String
    let files:[Attachment]
    let edit:Bool
    let model:String
    let effort:String
    let profile:String
    let ceiling:String
    let matchModel:Bool
}

enum PrivateFile {
    static func save<T:Encodable>(_ value:T,to url:URL)throws{
        let fm=FileManager.default
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let data=try JSONEncoder().encode(value)
        try data.write(to:url,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
}

// Keep the latest snapshot per conversation. Encoding and disk I/O run on a
// serial queue. Flushing before quit keeps short-lived edits and their order.
final class HistoryWriter {
    static let shared=HistoryWriter()
    private let output=DispatchQueue(label:"trio.history",qos:.utility)
    func save(_ value:ThreadLog,to url:URL,failed:@escaping (Error)->Void) {
        output.async{
            do{try PrivateFile.save(value,to:url)}
            catch{DispatchQueue.main.async{failed(error)}}
        }
    }
    func flush(){output.sync{}}
}

final class DraftJournal:ObservableObject {
    #if TRIO_TEST
    static var shared=DraftJournal(file:nil)
    #else
    static let shared=DraftJournal(file:support.appendingPathComponent(
        Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String == "Trio" ? "Drafts":"Preview drafts",isDirectory:true).appendingPathComponent("text.json"))
    #endif
    let file:URL?
    private var entries=[DraftKey:DraftText]()
    private let output=DispatchQueue(label:"trio.drafts",qos:.utility)
    private var queued:DispatchWorkItem?
    private var updating=false
    @Published private(set) var issue=""
    @Published private(set) var count=0
    @Published private(set) var enabled:Bool
    init(file:URL?,enabled:Bool?=nil){
        self.file=file
        self.enabled=enabled ?? UserDefaults.standard.object(forKey:"Trio.saveUnsentText") as? Bool ?? true
        guard let file,FileManager.default.fileExists(atPath:file.path) else{return}
        do{
            let saved=try JSONDecoder().decode([DraftText].self,from:Data(contentsOf:file))
            for entry in saved where !entry.text.isEmpty {entries[entry.id]=entry}
            count=entries.count
        }catch{
            // Do not overwrite an unreadable journal. Leave it intact for recovery.
            issue="Saved drafts couldn’t be read. Text will stay in memory this session."
            updating=true
        }
    }
    var all:[DraftText] {entries.values.sorted{$0.updated>$1.updated}}
    func get(_ key:DraftKey)->DraftText?{enabled ? entries[key]:nil}
    func setEnabled(_ value:Bool){
        enabled=value
        UserDefaults.standard.set(value,forKey:"Trio.saveUnsentText")
        if !value {flush()}
    }
    func put(_ key:DraftKey,text:String,attachments:Int,preview:Bool){
        if text.isEmpty {
            guard entries.removeValue(forKey:key) != nil else{return}
        }else{
            guard enabled else{return}
            if let last=entries[key],last.text==text,last.attachmentCount==attachments,last.preview==preview{return}
            entries[key]=DraftText(id:key,text:text,updated:Date(),attachmentCount:attachments,preview:preview)
        }
        if count != entries.count{count=entries.count}
        guard file != nil,!updating else{return}
        // Throttle frequent edits while bounding the unsaved interval even when
        // the user is typing continuously. Explicit quit always flushes.
        guard queued==nil else{return}
        let job=DispatchWorkItem{[weak self] in self?.enqueue()}
        queued=job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55,execute:job)
    }
    func clear(_ key:DraftKey){put(key,text:"",attachments:0,preview:false)}
    private func enqueue(){
        guard let file,queued != nil else{return}
        queued=nil
        let snapshot=Array(entries.values)
        output.async{[weak self] in
            do{try PrivateFile.save(snapshot,to:file)}
            catch{DispatchQueue.main.async{self?.issue="Trio couldn’t save draft text. Check free space and folder access."}}
        }
    }
    func flush(){
        queued?.cancel()
        enqueue()
        output.sync{}
    }
}
extension Desk {
    var draftKey:DraftKey {DraftKey(channel:quick ? "Quick Codex":paneName ?? "Collaboration",root:root,chat:selected)}
    func changedDraft(){
        guard !loadingDraft else{return}
        DraftJournal.shared.put(draftKey,text:draft,attachments:attachments.count,preview:thread?.fromLibrary==true)
    }
    func stashDraft(){
        let k=draftKey
        if !draft.isEmpty || !attachments.isEmpty {
            buffered[k]=BufferedDraft(text:draft,files:attachments,edit:edit,model:chosenModel,effort:chosenEffort,profile:profile,ceiling:autoCeiling,matchModel:automaticModel)
        }else {buffered[k]=nil}
    }
    func restoreTextIfAvailable(){
        guard !running,draft.isEmpty,attachments.isEmpty else{return}
        let wasLoading=loadingDraft;loadingDraft=true
        defer{loadingDraft=wasLoading}
        if let value=buffered.removeValue(forKey:draftKey){
            draft=value.text;attachments=value.files
            if isPane || quick{edit=value.edit}
            chosenModel=value.model;chosenEffort=value.effort
            profile=value.profile;autoCeiling=value.ceiling;automaticModel=value.matchModel
        }else if let note=DraftJournal.shared.get(draftKey) {
            draft=note.text
            if note.attachmentCount>0{
                warning="Draft text restored. Reattach the "+String(note.attachmentCount)+(note.attachmentCount==1 ? " item":" items")+" before sending."
            }
        }
    }
    func clearSentDraft() {
        DraftJournal.shared.clear(draftKey)
        buffered[draftKey]=nil
        loadingDraft=true;draft="";attachments=[];loadingDraft=false
    }
}

extension Desk {
    /// Switch to a known draft without sending it or implicitly retargeting
    /// another project's text. External previews go through the normal checks.
    func reopenDraft(_ item:DraftText)throws {
        guard !running,!capturing,loadingFiles==0 else{throw Failure("A turn or attachment is still in progress in this chat.")}
        let key=item.id
        guard key.channel==draftKey.channel else{throw Failure("Open the original chat for this draft.")}
        if key != draftKey {
            if let id=key.chat{
                guard !item.preview else{throw Failure("Reopen the desktop conversation from Codex chats.")}
                var t=threads.first{$0.id==id}
                if t==nil,isPane {t=QuickController.shared.mainDesk?.threads.first{$0.id==id}}
                if t==nil {
                    let file=store.appendingPathComponent(id.uuidString+".json")
                    if let data=try? Data(contentsOf:file){t=try? JSONDecoder().decode(ThreadLog.self,from:data)}
                }
                guard var log=t,log.root==key.root,log.id==id,(log.direct==true)==isPane,(!isPane || log.mode==mode) else{
                    throw Failure("That conversation isn’t available. Copy its draft to start a new chat.")
                }
                if log.status=="Running" || log.status=="Stopping…" {log.status="Interrupted · check files";log.activeSteps=nil}
                load(log)
            }else{
                if isPane && key.root != root {throw Failure("Choose this draft’s original folder first.")}
                if selected != nil || key.root != root {
                    newChat(enteringHistory:true)
                    root=key.root
                    if !isPane && !quick {mode="Team";UserDefaults.standard.set(root,forKey:"root")}
                }
            }
        }
        guard draftKey==key else{throw Failure("The draft belongs to a different chat.")}
        restoreTextIfAvailable()
        guard !draft.isEmpty else{throw Failure("This draft is no longer available.")}
        focusComposer()
    }
}
