import SwiftUI
import AppKit

struct StepRecord: Codable, Equatable, Identifiable {
    var id=UUID()
    var title:String
    var blocked:Bool
}
struct PaneRequest:Decodable,Identifiable {
    let id:String
    let title:String
    let detail:String
    let kind:String
}

/// Independent chats survive SwiftUI layout changes and closing the main window.
/// The main history has one copy of a saved conversation. Each pane only holds
/// its current transcript, so making panes does not rescan the history directory.
final class PaneHub:ObservableObject {
    static let shared=PaneHub()
    struct Job:Identifiable, Equatable {
        let id:UUID
        let name:String
        let folder:String
        let pending:Bool
    }
    private var chats=[String:Desk]()
    @Published var focused=""
    @Published var jobs=[Job]()
    var target:String? {
        let panes=Stage.shared.arrangement.selected
        return panes.contains(focused) ? focused:panes.first
    }
    func focusActive(_ main:Desk){
        guard let name=target,main.native,!main.desktopLayout else{return}
        focus(name)
        if SessionRack.shared.preferred(name) == .chat {
            guard let d=chats[Self.key(name,main.paneRoot)],d.input?.window != nil else{return}
            d.focusComposer()
        }
    }
    static func key(_ name:String,_ root:String)->String{name+"\n"+SessionRack.shared.root(root)}
    func get(_ name:String,_ root:String)->Desk {
        let key=Self.key(name,root)
        if let d=chats[key] {return d}
        let d=Desk(paneName:name,project:SessionRack.shared.root(root))
        chats[key]=d
        return d
    }
    var folders:[String]{
        Set(chats.values.filter{$0.thread != nil || !$0.draft.isEmpty || !$0.attachments.isEmpty || $0.running}.map(\.root)).sorted()
    }
    func current(_ main:Desk)->Desk?{
        guard main.native && !main.desktopLayout else{return nil}
        guard let name=target,SessionRack.shared.preferred(name) == .chat else{return nil}
        return chats[Self.key(name,main.paneRoot)]
    }
    func update(_ d:Desk){
        defer{if self===PaneHub.shared {QuickController.shared.updateIndicator()}}
        guard d.isPane,let id=d.selected else{return}
        let index=jobs.firstIndex(where:{$0.id==id})
        if d.running {
            let value=Job(id:id,name:d.mode,folder:d.root,pending:d.question != nil)
            if let index{if jobs[index] != value {jobs[index]=value}}
            else{jobs.append(value)}
        }else if let index {jobs.remove(at:index)}
    }
    func focus(_ name:String){
        if focused != name {focused=name}
    }
    func show(_ t:ThreadLog,in main:Desk){
        guard t.direct==true,names.contains(t.mode),!main.capturing,main.loadingFiles==0 else{return}
        let path=t.root==SessionRack.shared.scratch ? "":t.root
        let d=get(t.mode,path)
        guard (!d.running || d.selected==t.id) && !d.capturing && d.loadingFiles==0 else{return}
        if main.paneRoot != path {main.useWorkspace(path)}
        if d.selected != t.id {d.load(t)}
        SessionRack.shared.use(.chat,for:t.mode)
        focus(t.mode)
        if !main.native || main.desktopLayout || !Stage.shared.arrangement.selected.contains(t.mode) {Stage.shared.single(t.mode)}
        main.native=true;main.desktopLayout=false;main.google=false
        d.owner=main.owner;d.focusComposer()
    }
    func stopAll(){for d in chats.values where d.running{d.stop()}}
}

/// Queue overlapping project writers while unrelated projects and reads run in
/// parallel. The scope is Trio-managed jobs, never other apps on the computer.
final class ProjectLanes {
    static let shared=ProjectLanes()
    private struct Waiter {
        let id:UUID
        let folder:String
        let resume:()->Void
    }
    private var writers=[UUID:String]()
    private var waiting=[Waiter]()
    static func overlaps(_ a:String,_ b:String)->Bool {
        a==b || a.hasPrefix(b+"/") || b.hasPrefix(a+"/")
    }
    func submit(_ id:UUID,folder:String,run:@escaping ()->Void)->Bool{
        let root=URL(fileURLWithPath:folder).standardizedFileURL.resolvingSymlinksInPath().path
        if writers.values.contains(where:{Self.overlaps($0,root)}) || waiting.contains(where:{Self.overlaps($0.folder,root)}) {
            waiting.append(Waiter(id:id,folder:root,resume:run))
            return false
        }
        writers[id]=root;run();return true
    }
    func cancelQueued(_ id:UUID)->Bool {
        guard let index=waiting.firstIndex(where:{$0.id==id}) else{return false}
        waiting.remove(at:index)
        dispatchReady()
        return true
    }
    func finish(_ id:UUID) {
        guard writers.removeValue(forKey:id) != nil else{return}
        dispatchReady()
    }
    private func dispatchReady(){
        var keep=[Waiter](),ready=[Waiter]()
        for w in waiting{
            if writers.values.contains(where:{Self.overlaps($0,w.folder)}) || keep.contains(where:{Self.overlaps($0.folder,w.folder)}) {
                keep.append(w)
            }else{
                writers[w.id]=w.folder;ready.append(w)
            }
        }
        waiting=keep
        for w in ready {w.resume()}
    }
}

extension Desk {
    var isPane:Bool {paneName != nil}
    var writesProject:Bool {mode=="Team" || (edit && (mode=="Codex" || (mode=="Antigravity" && isPane)))}
    var permitsPictures:Bool {mode=="Codex" || mode=="Team"}
    var accessLabel:String {
        if mode=="Antigravity" {return edit ? "Auto" : "Plan"}
        return edit ? "Auto" : "Read only"
    }
    func answer(_ question:PaneRequest,_ value:String) {
        guard self.question?.id==question.id,let writer=inputPipe,let data=try? JSONSerialization.data(withJSONObject:["id":question.id,"answer":value]) else{return}
        self.question=nil;PaneHub.shared.update(self)
        DispatchQueue.global(qos:.userInitiated).async{
            do{try writer.write(contentsOf:data+Data([10]))}
            catch{DispatchQueue.main.async{if self.running{self.warning="Couldn’t deliver your response. Stop this turn and try again."}}}
        }
    }
    func publishToSidebar(_ log:ThreadLog){
        guard isPane,let library=QuickController.shared.mainDesk,library !== self else{return}
        if library.threads.first?.id==log.id {library.threads[0]=log}
        else{
            library.threads.removeAll{$0.id==log.id}
            library.threads.insert(log,at:0)
        }
    }
}
