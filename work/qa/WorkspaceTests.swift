import AppKit
import SwiftUI
import Foundation

enum WorkspaceTests {
    @MainActor static func run(_ staging:URL,_ picture:Attachment)throws {
        let links = groups.flatMap { $0.1 }
        let toolCatalog = Dictionary(uniqueKeysWithValues: links)
        precondition(toolCatalog["AI Studio"] == "aistudio.google.com/")
        precondition(toolCatalog["Android Studio · setup"] == "developer.android.com/studio/gemini/get-started")
        precondition(toolCatalog["Flow"] == "flow.google.com/")
        for (_, address) in links {
            guard let url = URL(string: "https://" + address), let host = url.host else {
                preconditionFailure("Invalid catalog URL")
            }
            precondition(url.user == nil && url.password == nil && url.port == nil)
            precondition(host.hasSuffix(".google.com") || host.hasSuffix(".google") ||
                         host == "developer.android.com" || host == "www.flowmusic.app")
        }
        print("PASS \(links.count) Google tool entries, distinct names, HTTPS destinations and setup links")
        let testFile=staging.appendingPathComponent("journal/text.json")
        let journal=DraftJournal(file:testFile,enabled:true)
        let saved=DraftJournal.shared
        DraftJournal.shared=journal
        defer{DraftJournal.shared=saved}
        let root=staging.path
        let first=Desk(paneName:"Codex",project:root)
        let second=Desk(paneName:"Codex",project:root+"/other")
        let another=Desk(paneName:"Antigravity",project:root)
        let scratch=first.draftKey
        let page=Attachment(name:"web-attachment",kind:"page",detail:"Selected text",excerpt:"Source · https://example.org/\nPRIVATE-PAGE-EXCERPT")
        let payload=try page.wire(in:staging)
        precondition(payload["path"]==nil && payload["kind"]=="page" && payload["excerpt"]==page.excerpt)
        let start=Date()
        for n in 0..<1500{first.draft="Testing typing \(n)"}
        first.draft="recover my text 你好 👋";first.append(page);first.append(picture)
        first.chosenModel="sample";first.chosenEffort="high";first.edit=false
        let end=Date()
        precondition(second.draft.isEmpty && another.draft.isEmpty)
        let selected=ThreadLog(root:root,title:"Previous",mode:"Codex",direct:true,allowChanges:false)
        first.load(selected)
        precondition(first.selected==selected.id && first.draft.isEmpty && first.attachments.isEmpty)
        first.draft="For the previous chat"
        second.draft="For another folder"
        another.draft="Separate harness"
        let key=first.draftKey
        precondition(journal.count==4)
        first.newChat()
        precondition(first.draft=="recover my text 你好 👋" && first.attachments.count==2 && first.chosenModel=="sample" && first.chosenEffort=="high" && !first.edit)
        journal.flush()
        let content=try String(contentsOf:testFile,encoding:.utf8)
        precondition(!content.contains("PRIVATE-PAGE-EXCERPT") && !content.contains("web-attachment") && !content.contains(picture.name))
        let attributes=try FileManager.default.attributesOfItem(atPath:testFile.path)
        precondition((attributes[.posixPermissions] as? Int)==0o600)
        let reopened=DraftJournal(file:testFile,enabled:true)
        DraftJournal.shared=reopened
        precondition(reopened.get(key)?.text=="For the previous chat" && reopened.get(scratch)?.attachmentCount==2)
        let same=Desk(paneName:"Codex",project:root)
        precondition(same.draft==first.draft && same.attachments.isEmpty && same.warning.contains("Reattach"))
        same.load(selected)
        precondition(same.draft=="For the previous chat")
        same.clearSentDraft()
        precondition(reopened.get(key)==nil && reopened.count==3 && same.draft.isEmpty)
        try same.reopenDraft(reopened.get(scratch)!)
        precondition(same.selected==nil && same.draft==first.draft && same.attachments.isEmpty)
        same.draft=""
        reopened.flush()
        let final=DraftJournal(file:testFile,enabled:true)
        precondition(final.count==2 && final.get(key)==nil && final.get(scratch)==nil)
        let paused=DraftJournal(file:testFile,enabled:false)
        precondition(paused.get(second.draftKey)==nil)
        let team=Desk()
        team.append(picture)
        team.newChat()
        precondition(team.attachments.count==1 && team.canSend)
        let specific=ThreadLog(root:root,title:"Team choices",mode:"Team",profile:"Serious",requestedModel:"test-codex",
                              reasoning:"xhigh",geminiModel:"gemini-4-neon-high",deepseekModel:"deepseek-v4-pro")
        let encoded=try JSONEncoder().encode(specific)
        team.load(try JSONDecoder().decode(ThreadLog.self,from:encoded))
        precondition(team.geminiModel=="gemini-4-neon-high" && team.inventoryModel == .pro && team.chosenModel=="test-codex" && team.usesInventory)
        team.running=true
        team.pickGemini("");team.pickInventory(.flash)
        precondition(team.geminiModel=="gemini-4-neon-high" && team.inventoryModel == .pro)
        team.running=false
        team.pickGemini("unlisted");precondition(team.geminiModel=="gemini-4-neon-high")
        team.pickGemini("");team.pickInventory(.flash)
        precondition(team.geminiModel.isEmpty && team.inventoryModel == .flash)
        let oldTeam=ThreadLog(root:root,title:"Older team",mode:"Team",profile:"Balanced")
        team.load(try JSONDecoder().decode(ThreadLog.self,from:JSONEncoder().encode(oldTeam)))
        precondition(team.geminiModel.isEmpty && team.inventoryModel == .flash && !team.usesInventory)
        team.profile="Auto";team.autoCeiling="Balanced";precondition(!team.usesInventory)
        team.autoCeiling="All Out";precondition(team.usesInventory)
        for (name,id) in ids{
            let size=CGSize(width:1300,height:820)
            func check(_ expected:pid_t?,_ bundle:String,_ layer:Int,_ dimensions:CGSize)->Bool{
                LivePolicy.accepts(pid:42,expected:expected,bundle:bundle,provider:name,layer:layer,size:dimensions)
            }
            precondition(check(42,id,0,size))
            precondition(!check(41,id,0,size) && !check(nil,id,0,size) && !check(42,"wrong",0,size) && !check(42,id,1,size))
            precondition(!check(42,id,0,CGSize(width:630,height:134)))
        }
        for (index,bound) in [2560,1800,1440].enumerated(){
            for size in [CGSize(width:900,height:783),CGSize(width:3198,height:5093),CGSize(width:4350,height:2261)]{
                let actual=LivePolicy.outputSize(points:size,scale:2,count:index+1)
                precondition(max(actual.width,actual.height)<=CGFloat(bound) && Int(actual.width)%2==0 && Int(actual.height)%2==0)
                precondition(abs(actual.width/actual.height-size.width/size.height)<0.01)
            }
        }
        let visible=CGRect(x:-1620,y:-136,width:1600,height:1000)
        let body=DirectGeometry.body(in:visible)
        let rail=DirectGeometry.strip(above:body,visible:visible)!
        precondition(!body.intersects(rail) && visible.contains(rail) && rail.height==DirectGeometry.height)
        precondition(DirectGeometry.strip(above:visible,visible:visible)==nil)
        let high=body.offsetBy(dx:0,dy:DirectGeometry.reserve)
        precondition(DirectGeometry.strip(above:high,visible:visible)!.maxY<high.minY)
        let roundTrip=DirectGeometry.fromAX(DirectGeometry.fromAX(body,ceiling:900),ceiling:900)
        precondition(roundTrip==body)
        for style in SplitKind.allCases{
            var arrangement=Arrangement()
            arrangement.layout(style)
            let positions=DirectGeometry.slots(arrangement,in:body)
            precondition(positions.count==style.count && positions.allSatisfy{body.contains($0)})
            for grip in arrangement.plan(body.size).grips {
                let moved=DirectGeometry.adjusted(arrangement,grip:grip,start:.zero,point:CGPoint(x:18,y:-18),size:body.size)
                precondition(grip.id==0 ? moved.a>arrangement.a : moved.b>arrangement.b)
            }
        }
        print("PASS per-chat model choices, legacy defaults, running lock, process/window isolation, stream limits and Direct tabs on secondary display")
        let quick=Desk(quick:true)
        quick.draft="only in quick"
        quick.useFolder(root)
        precondition(quick.draft=="only in quick" && !quick.edit)
        quick.useFolder(root+"/other")
        precondition(quick.draft=="")
        quick.useFolder(root)
        precondition(quick.draft=="only in quick" && !quick.edit)
        let badFile=staging.appendingPathComponent("bad.json")
        try Data("broken".utf8).write(to:badFile)
        let failed=DraftJournal(file:badFile)
        failed.put(scratch,text:"do not overwrite",attachments:0,preview:false)
        failed.flush()
        let check=try Data(contentsOf:badFile)
        precondition(check==Data("broken".utf8) && !failed.issue.isEmpty)
        let output=staging.appendingPathComponent("journal/log.json")
        let writer=HistoryWriter()
        var log=selected
        for i in 0..<100{
            log.status=String(i)
            writer.save(log,to:output){_ in preconditionFailure("I/O failure")}
        }
        writer.flush()
        let latest=try JSONDecoder().decode(ThreadLog.self,from:Data(contentsOf:output))
        precondition(latest.status=="99" && latest.id==selected.id)
        reopened.flush()
        print("PASS text-only recovery, folder, chat, provider & Quick isolation, quit flush, recovery failure, ordered history. 1,500 draft updates:",Int(1000*end.timeIntervalSince(start)),"ms")

        // Off-screen only. The app can restore its own typing target without
        // taking foreground focus away from the user's active application.
        _ = NSApplication.shared
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:310,height:130),
                            styleMask:.titled,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let editor=InputArea(frame:NSRect(x:0,y:0,width:300,height:60))
        let other=NSTextView(frame:NSRect(x:0,y:70,width:300,height:40))
        editor.desk=quick
        window.contentView?.addSubview(editor)
        window.contentView?.addSubview(other)
        precondition(!window.isKeyWindow && !window.isVisible && quick.input===editor)
        precondition(window.makeFirstResponder(other))
        editor.focusForChat(whenVacant:true)
        precondition(window.firstResponder===other)
        quick.focusComposer()
        precondition(window.firstResponder===editor && !window.isKeyWindow && !window.isVisible)
        precondition(window.makeFirstResponder(nil))
        editor.focusForChat(whenVacant:true)
        precondition(window.firstResponder===editor)
        precondition(window.makeFirstResponder(other))
        editor.isEditable=false
        quick.focusComposer()
        precondition(window.firstResponder===other)
        editor.removeFromSuperview()
        window.close()
        print("PASS inactive editor restoration, no focus theft from other fields, preview gating")

        let pageURL=URL(string:"https://example.org/post/1?token=xyz#letter")!
        precondition(WebAddress.reference(pageURL)=="https://example.org/post/1")
        for invalid in ["javascript:alert('test')","file:///tmp/page.html","data:text/plain,abc","about:blank","https://user@example.org/","custom://example.org","/Users/user/file","~/Downloads",""]{
            precondition(WebAddress.resolve(invalid)==nil,invalid)
        }
        precondition(WebAddress.resolve("localhost:8777/preview")?.absoluteString=="http://localhost:8777/preview")
        precondition(WebAddress.resolve("example.org")?.host=="example.org")
        precondition(WebAddress.resolve("compare design choices")?.host=="www.google.com")
        precondition(WebAddress.resolve("127.0.0.1.other.org")?.scheme=="https")
        let catalog=Projects.list([root,root,home.path,"/",SessionRack.shared.scratch,"relative",root+"/other"],starred:[root+"/other"])
        precondition(catalog.count==2 && catalog[0].starred && catalog[1].id==root)
        let chat=DesktopChat(id:UUID().uuidString,title:"Local",root:root,model:"sample",effort:"persistent",date:42,project:true,active:true)
        let options=OptionsReply(models:[CodexOption(id:"sample",label:"Sample",levels:["low","persistent"],effort:"low",primary:true)],defaultModel:"sample",defaultEffort:"low")
        let preview=PreviewLog(chat:chat,messages:[PreviewLog.Message(user:true,text:"read only")],latest:UUID().uuidString,active:true,more:true)
        let t=try preview.makeLog(root:root,options:options)
        precondition(t.previewBusy==true && t.moreMessages==true && t.fromLibrary==true && t.requestedModel=="sample" && t.reasoning==nil && t.allowChanges==false)
        same.load(t);same.draft="This cannot send"
        precondition(!same.canSend)
        precondition(OriginalGeometry.link(chat.id)?.absoluteString=="codex://threads/"+chat.id.lowercased())
        precondition(OriginalGeometry.link("wrong-id?launch=1")==nil)
        let a=CGRect(x:-1024,y:24,width:800,height:480)
        let b=OriginalGeometry.viewport(screen:1200,appKitRect:a)
        precondition(b==CGRect(x:-1024,y:696,width:800,height:480))
        precondition(OriginalGeometry.aligned(b,b.offsetBy(dx:2,dy:-3)))
        precondition(!OriginalGeometry.aligned(b,b.offsetBy(dx:6,dy:0)))
        print("PASS browser URL validation, explicit attachment payload, project pinning, active preview and multi-monitor placement")
        reopened.flush()
    }
}
