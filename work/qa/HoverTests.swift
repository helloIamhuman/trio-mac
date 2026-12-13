import SwiftUI
import Foundation
import ImageIO
@main struct HoverTests {
    @MainActor static func main() async throws {
        let hints=profiles.map{_ in ModeHint()}
        let cancel=ModeHint(),switcher=ModeHint()
        let start=Date()
        for (h,profile) in zip(hints,profiles) {
            precondition(symbols[profile] != nil && explanations[profile]?.isEmpty==false)
            h.entered(profile)
        }
        cancel.entered("Serious");cancel.exited("Serious")
        switcher.entered("All Out")
        try await Task.sleep(nanoseconds:500_000_000)
        precondition(hints.allSatisfy{$0.visible==nil})
        switcher.entered("Auto");switcher.exited("All Out")
        try await Task.sleep(nanoseconds:480_000_000)
        for (h,profile) in zip(hints,profiles){precondition(h.visible==profile)}
        precondition(cancel.visible==nil && switcher.visible==nil)
        print("All five hints visible by", Date().timeIntervalSince(start), "seconds. No stale or cancelled hints.")
        try await Task.sleep(nanoseconds:500_000_000)
        precondition(switcher.visible=="Auto")
        let d=Desk()
        d.profile="Auto";d.autoCeiling="Serious"
        for text in ["simple typo","architecture review","Change the navigation",String(repeating:"long ",count:900)] {
            d.draft=text;precondition(d.resolved=="Auto" && d.maximumCalls==9)
        }
        d.autoCeiling="Balanced";precondition(d.maximumCalls==5)
        d.autoCeiling="All Out";precondition(d.maximumCalls==13)
        d.autoCeiling="Serious"
        if CommandLine.arguments.count>1{
            for i in profiles.indices {
                let view=VStack(spacing:0){
                    ModeControls(d:d,hints:hints[i])
                    Color.clear
                }.padding(16).frame(width:748,height:236).background(Palette.canvas)
                let render=ImageRenderer(content:view)
                render.scale=1.5
                guard let cg=render.cgImage else{fatalError("No image")}
                let url=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("Hint-\(i).png")
                let dest=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
                CGImageDestinationAddImage(dest,cg,nil)
                precondition(CGImageDestinationFinalize(dest))
            }
        }
        for h in hints {h.reset();precondition(h.visible==nil && h.hovering==nil)}
        print("Passed mode switching, immediate exit and deferred AI selection with cost ceilings.")
        let rack=SessionRack.shared
        let c=rack.get("Codex","",.local)
        let a=rack.get("Antigravity","",.local)
        let deep=rack.get("DeepSeek","",.local)
        precondition(c !== a && c !== deep && a !== deep)
        precondition(rack.get("Codex","",.local)===c)
        precondition(rack.get("Codex","",.web) !== c)
        precondition(rack.get("Codex","/tmp",.local) !== c)
        precondition(rack.get("DeepSeek","/tmp",.local)===deep)
        precondition(HarnessSession.bootstrap("Listen at http://127.0.0.1:40000/?t=example")?.port==40000)
        precondition(HarnessSession.bootstrap("http://0.0.0.0:40000/?t=example")==nil)
        precondition(HarnessSession.bootstrap("http://127.0.0.1:40000/")==nil)
        precondition(HarnessSession.bootstrap("http://127.0.0.1:123456/?t=example")==nil)
        let note=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("work/qa/fixtures/Note.txt")
        let sample=try Attachment.from(note)
        let picture=try Attachment.from(note.deletingLastPathComponent().appendingPathComponent("Shape.png"))
        precondition(sample.excerpt?.contains("cedar-490")==true && picture.picture?.width==256)
        let quick=Desk(quick:true)
        quick.append(sample);quick.append(sample);quick.append(picture)
        precondition(quick.attachments.count==2 && quick.canSend && !quick.edit)
        let staging=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:staging,withIntermediateDirectories:false)
        defer{try? FileManager.default.removeItem(at:staging)}
        let wire=try picture.wire(in:staging)
        precondition(wire["kind"]=="image" && FileManager.default.fileExists(atPath:wire["path"]!))
        let copy=try Attachment.from(URL(fileURLWithPath:wire["path"]!))
        precondition(copy.picture?.width==256 && copy.picture?.height==256)
        quick.newChat()
        precondition(quick.attachments.count==2 && quick.canSend)
        quick.attachments=[]
        precondition(quick.attachments.isEmpty && !quick.canSend)
        let privateBoard=NSPasteboard.withUniqueName()
        defer{privateBoard.releaseGlobally()}
        let png=try Data(contentsOf:picture.origin!)
        precondition(privateBoard.setData(png,forType:.png))
        quick.showCaptureHelp=true
        precondition(quick.paste(privateBoard))
        precondition(!quick.showCaptureHelp && quick.attachments.first?.picture?.height==256 && quick.canSend)
        privateBoard.clearContents()
        privateBoard.setString("plain text",forType:.string)
        precondition(!quick.pasteImage(privateBoard) && quick.attachments.count==1)
        print("Passed session reuse and isolation, local-only bootstrap, staging, file previews and isolated image paste.")
        let hub=PaneHub()
        let folder=staging.path
        let codex=hub.get("Codex",folder)
        let agy=hub.get("Antigravity",folder)
        let simple=hub.get("DeepSeek",folder)
        precondition(names.allSatisfy{rack.preferred($0) == .chat})
        precondition(agy.writesProject && codex.writesProject && !simple.writesProject)
        precondition(agy.acceptsFiles && simple.acceptsFiles && !simple.permitsPictures)
        precondition(hub.get("Codex",folder) === codex && hub.get("Codex","") !== codex)
        precondition(hub.get("Codex","") === hub.get("Codex",rack.scratch))
        rack.use(.web,for:"DeepSeek")
        precondition(rack.preferred("DeepSeek") == .web && rack.preferred("Antigravity") == .chat)
        rack.use(.chat,for:"DeepSeek")
        rack.use(.local,for:"DeepSeek")
        precondition(rack.preferred("DeepSeek") == .chat)
        rack.use(.local,for:"Codex")
        precondition(rack.preferred("Codex") == .local)
        rack.use(.chat,for:"Codex")
        simple.edit=true
        precondition(!simple.writesProject)
        simple.setMode("Codex")
        precondition(simple.mode=="DeepSeek")
        simple.append(picture)
        precondition(simple.attachments.isEmpty && !simple.warning.isEmpty)
        var saved=ThreadLog(root:folder,title:"First",mode:"Codex",direct:true,providerSession:UUID().uuidString,allowChanges:false)
        let original=saved
        codex.draft="unsent";codex.append(picture)
        codex.load(saved)
        precondition(codex.selected==saved.id && codex.draft.isEmpty && !codex.writesProject)
        codex.draft="draft in saved chat";codex.append(sample)
        saved.id=UUID();saved.title="Second";saved.allowChanges=true
        codex.load(saved)
        precondition(codex.draft.isEmpty && codex.attachments.isEmpty && codex.writesProject)
        codex.newChat()
        precondition(codex.draft=="unsent" && codex.attachments.first?.picture != nil)
        codex.load(original)
        precondition(codex.draft=="draft in saved chat" && codex.attachments.count==1)
        precondition(codex.attachments[0].id==sample.id && codex.attachments[0].origin==note.standardizedFileURL.resolvingSymlinksInPath())
        precondition(agy.draft.isEmpty && agy.selected==nil && agy.attachments.isEmpty)
        agy.load(original)
        precondition(agy.selected==nil)
        let other=hub.get("Codex","/other")
        other.load(original)
        precondition(other.selected==nil)
        let legacy=ThreadLog(root:folder,title:"Previous version",items:[Entry(who:"You",step:"Team",kind:"prompt",text:"Hello")])
        let data=try JSONEncoder().encode(legacy)
        let before=try JSONDecoder().decode(ThreadLog.self,from:data)
        precondition(before.direct==nil && before.items[0].actions==nil && before.providerSession==nil)
        codex.running=true;hub.update(codex)
        precondition(hub.jobs.count==1 && !hub.jobs[0].pending)
        codex.receive(Wire(who:"Codex",step:"",kind:"begin",text:""))
        codex.receive(Wire(who:"Codex",step:"",kind:"delta",text:"in progress"))
        codex.receive(Wire(who:"Codex",step:"blocked",kind:"activity",text:"Command"))
        precondition(codex.streaming=="in progress" && codex.activities.first?.blocked==true)
        codex.receive(Wire(who:"Codex",step:"",kind:"gate",text:#"{"id":"sample","title":"Review","detail":"printf ok","kind":"approval"}"#))
        hub.update(codex)
        precondition(hub.jobs[0].pending && codex.question?.id=="sample")
        codex.receive(Wire(who:"Codex",step:"",kind:"gateClosed",text:""))
        codex.running=false;hub.update(codex)
        precondition(hub.jobs.isEmpty && codex.question==nil)
        print("Passed chat defaults, project identity, history compatibility, draft restoration, file ownership, streaming and approval state.")
        try WorkspaceTests.run(staging,picture)
        let queue=ProjectLanes()
        var calls=[Int]()
        let ids=(0..<7).map{_ in UUID()}
        func submit(_ n:Int,_ path:String)->Bool{
            queue.submit(ids[n],folder:folder+"/"+path){calls.append(n)}
        }
        precondition(submit(0,"client"))
        precondition(!submit(1,"client/tests") && !submit(2,"client"))
        precondition(submit(3,"client-two"))
        precondition(!submit(4,"client/tmp") && queue.cancelQueued(ids[4]))
        precondition(!queue.cancelQueued(ids[0]))
        precondition(!submit(5,".") && !submit(6,"third"))
        queue.finish(ids[0]);precondition(calls==[0,3,1])
        queue.finish(ids[1]);precondition(calls==[0,3,1,2])
        queue.finish(ids[3]);precondition(calls==[0,3,1,2])
        queue.finish(ids[2]);precondition(calls==[0,3,1,2,5])
        queue.finish(ids[5]);precondition(calls==[0,3,1,2,5,6])
        queue.finish(ids[6]);queue.finish(ids[6])
        print("Passed overlapping project locks, fairness, distinct directories, queued cancellation and release.")
    }
}
