import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct DirectPane:View {
    @ObservedObject var d:Desk
    @ObservedObject var stage:Stage
    @ObservedObject var hub=PaneHub.shared
    let index:Int
    @State private var drop=false
    @State private var history=false
    private var name:String{d.mode}
    private var tint:Color{Palette.ink(name)}
    private func change(_ next:String){
        if stage.arrangement.kind == .single {stage.single(next)}
        else{stage.arrangement.assign(next,to:index);stage.change()}
    }
    private var picker:some View{
        Menu{
            ForEach(["Codex","Antigravity","DeepSeek"],id:\.self){item in
                Button{change(item)}label:{
                    if item==name {Label(item,systemImage:"checkmark")}
                    else {Text(item+(stage.arrangement.selected.contains(item) ? "  ·  swap":""))}
                }
            }
        }label:{
            HStack(spacing:5){
                Text(name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                Image(systemName:"chevron.down").font(.caption2)
            }
        }.menuStyle(.borderlessButton).fixedSize().menuIndicator(.hidden)
            .accessibilityLabel("Switch "+name+" in this pane").help("Switch the harness in this pane")
    }
    private var sessionOptions:some View{
        Menu{
            Button("New "+name+" chat"){d.newChat();d.focusComposer()}.disabled(d.running || d.capturing)
            Button("Trio chat history…"){history=true}.disabled(d.running)
            Button("Projects & chats…"){QuickController.shared.mainDesk?.library(name=="Codex" ? .codex:.trio)}
            Button("Full "+name+"…"){if let main=QuickController.shared.mainDesk{Original.shared.enter(name,in:main,chat:d.thread?.fromLibrary==true ? d.thread?.providerSession:nil)}}
            if name=="Codex" && d.root != SessionRack.shared.scratch {
                Button("New Full Codex chat in this project…"){
                    if let main=QuickController.shared.mainDesk {Original.shared.enter("Codex",in:main,project:d.root)}
                }
            }
            Button("Focus input"){d.focusComposer()}
            Divider()
            Button { }label:{Label("Chat",systemImage:"checkmark")}.disabled(true)
            if name != "DeepSeek" {
                Button {hub.focus(name);SessionRack.shared.use(.local,for:name)}label:{Label("Terminal",systemImage:"terminal")}
            }
            Button {hub.focus(name);SessionRack.shared.use(.web,for:name)}label:{Label("Web app",systemImage:"globe")}
            if stage.arrangement.kind != .single {
                Divider()
                Button("Focus "+name){stage.single(name)}
            }
            Divider()
            Button("Show project in Finder"){
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:d.root)])
            }.disabled(!FileManager.default.fileExists(atPath:d.root))
            if !d.currentModel.isEmpty{Text(d.currentModel)}
        }label:{Image(systemName:"ellipsis.circle").font(.system(size:14))}
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(name+" chat options").help(name=="DeepSeek" ? "Chat history and DeepSeek’s local Web app":"Chat history, Terminal and Web")
    }
    private func header(_ width:CGFloat)->some View{
        HStack(spacing:5){
            if width>203 {AppMark(name:name,size:23)}
            picker
            if d.running && width>258 {ProgressView().controlSize(.mini).padding(.leading,1)}
            Spacer(minLength:0)
            if name=="Codex" && width>285 {
                Button{
                    QuickController.shared.mainDesk?.library(.codex)
                }label:{
                    if width>385 {Label("Chats",systemImage:"bubble.left.and.bubble.right").font(.system(size:12,weight:.medium))}
                    else{Image(systemName:"bubble.left.and.bubble.right").font(.system(size:13))}
                }.buttonStyle(HoverButton(pad:5)).accessibilityLabel("Codex chats")
                    .help("Find an original Codex or Trio conversation")
                if width>412 {
                    Button{
                        if let main=QuickController.shared.mainDesk{Original.shared.enter("Codex",in:main,chat:d.thread?.fromLibrary==true ? d.thread?.providerSession:nil)}
                    }label:{
                        Label("Full Codex",systemImage:"macwindow").font(.system(size:12,weight:.semibold)).foregroundStyle(Palette.mint)
                    }.buttonStyle(HoverButton(active:true,tint:Palette.mint,pad:5)).help("Reuse the original desktop app with its projects, model menu and ChatGPT browser")
                }
            }
            if width>(name=="Codex" ? 540:344) {
                ToolButton("clock.arrow.circlepath",name+" history"){history.toggle()}.disabled(d.running)
            }
            if width>266 {
                ToolButton("square.and.pencil","New "+name+" chat"){d.newChat();d.focusComposer()}.disabled(d.running || d.capturing)
            }
            if stage.arrangement.kind != .single && width>295 {
                ToolButton("arrow.up.left.and.arrow.down.right","Focus "+name){stage.single(name)}
            }
            sessionOptions
        }.padding(.horizontal,width<252 ? 7:11).frame(height:42)
        .popover(isPresented:$history){
            if let main=QuickController.shared.mainDesk {
                PaneHistory(main:main,d:d,history:$history)
            }
        }
    }
    private func prompt(_ text:String,symbol:String,suggestion:String)->some View{
        Button{d.draft=suggestion;d.focusComposer()}label:{
            Label(text,systemImage:symbol).font(.system(size:12,weight:.medium))
                .padding(.horizontal,11).padding(.vertical,8)
                .background(Palette.surface,in:Capsule()).overlay(Capsule().stroke(Palette.rule,lineWidth:0.8))
        }.buttonStyle(HoverButton(pad:0,radius:16)).disabled(!d.draft.isEmpty)
    }
    @ViewBuilder private func welcome(_ size:CGSize)->some View {
        let roomy=size.height>430 && size.width>366
        let isCodex=name=="Codex"
        let simple=name=="DeepSeek"
        let project=d.root != SessionRack.shared.scratch
        VStack(spacing:0){
            Spacer(minLength:0)
            if size.height>222 {
                AppMark(name:name,size:roomy ? 54:33).shadow(color:tint.opacity(0.19),radius:12,y:5)
                    .padding(.bottom,roomy ? 12:4)
            }
            if size.height>191 && size.width>241 {
                Text("Ask "+name)
                    .font(.system(size:roomy ? 22:16,weight:.semibold,design:.rounded))
                    .lineLimit(1)
            }
            if size.height>282 && size.width>285 {
                Text(simple ? (project ? "List, sort or count in "+d.projectName : "Sort a list, count items or format text.") : project ? "Working in "+d.projectName : isCodex ? "Ask a question, attach a file or choose a project." : "Explore an idea, plan a change or start building.")
                    .font(.system(size:13)).foregroundStyle(Palette.secondary)
                    .multilineTextAlignment(.center).lineLimit(2).padding(.top,6).padding(.horizontal,14).frame(maxWidth:380)
            }
            if roomy {
                HStack(spacing:7){
                    if simple {
                        prompt("Sort a list",symbol:"text.line.first.and.arrowtriangle.forward",suggestion:"Sort these items alphabetically. Keep their original wording.\n")
                        if project {
                            prompt("List files",symbol:"doc.on.doc",suggestion:"List the top-level filenames in this project. Skip hidden and generated files.")
                        }else{
                            prompt("Make a table",symbol:"tablecells",suggestion:"Put these items into a simple table.\n")
                        }
                    }else if project {
                        prompt("Explore project",symbol:"folder",suggestion:"Give me a quick tour of this project and explain how to run it.")
                        if isCodex{prompt("Run tests",symbol:"checkmark.circle",suggestion:"Run the project’s tests and explain any failures.")}
                        else{prompt("Review changes",symbol:"doc.text.magnifyingglass",suggestion:"Review the latest project changes and flag any issues.")}
                    }else{
                        prompt(isCodex ? "Explain code":"Explore an idea",symbol:isCodex ? "chevron.left.forwardslash.chevron.right":"lightbulb",suggestion:isCodex ? "Explain this code and suggest how to improve it.\n":"Help me explore this idea.\n")
                        prompt(isCodex ? "Troubleshoot":"Make a plan",symbol:isCodex ? "wrench.and.screwdriver":"list.bullet",suggestion:isCodex ? "Help me diagnose this issue.\n":"Make a concrete plan with steps and ways to check the result.\n")
                    }
                }.padding(.top,21)
            }
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(RadialGradient(colors:[tint.opacity(0.049),.clear],center:.center,startRadius:12,endRadius:236))
    }
    var body:some View{
        GeometryReader {g in
            let size=g.size
            VStack(spacing:0){
                header(size.width)
                Line()
                if let t=d.thread,t.fromLibrary==true {
                    HStack(spacing:6){
                        Text(t.previewBusy==true ? "Active or unfinished chat. Continue in Full Codex." : (t.moreMessages==true ? "Recent messages · Send to branch in Trio":"Desktop preview · Send to branch in Trio"))
                            .font(.system(size:11,weight:.medium)).foregroundStyle(Palette.secondary).lineLimit(2)
                        Spacer(minLength:0)
                        Button("Original"){if let main=QuickController.shared.mainDesk{Original.shared.enter("Codex",in:main,chat:t.providerSession)}}.buttonStyle(.link).font(.caption)
                    }.padding(.horizontal,10).padding(.vertical,6).background(Palette.mint.opacity(0.065))
                }
                if let question=d.question {
                    ApprovalBox(d:d,question:question).id(question.id)
                }else{
                    if d.thread==nil && d.warning.isEmpty && !d.showCaptureHelp {
                        welcome(size)
                    }else if d.thread != nil {
                        ChatStream(d:d,person:nil,compact:size.width<620)
                            .environment(\.openURL,OpenURLAction{url in
                                guard name=="Codex",WebAddress.safe(url),let main=QuickController.shared.mainDesk else{return .systemAction}
                                BrowserShelf.shared.open(main,url:url)
                                return .handled
                            })
                    }else{Spacer(minLength:0)}
                    PaneComposer(d:d,size:size)
                        .frame(maxWidth:875).padding(.horizontal,size.width<295 ? 5:size.width<585 ? 10:20)
                        .padding(.top,5).padding(.bottom,size.height<240 ? 6:11)
                }
            }.frame(width:size.width,height:size.height)
            .background(Palette.canvas)
            .clipShape(RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(tint.opacity(drop ? 1:hub.focused==name ? 0.48:0.20),lineWidth:drop ? 2:1).allowsHitTesting(false))
            .onDrop(of:[UTType.fileURL,UTType.image],isTargeted:$drop){d.drop($0)}
        }.background(WindowProbe{w in d.owner=w})
        .onAppear{
            d.owner=QuickController.shared.mainDesk?.owner
            if index==0 && !stage.arrangement.selected.contains(hub.focused) {
                DispatchQueue.main.async{if d.input?.window != nil {hub.focus(name)}}
            }
        }
    }
}

struct PaneHistory:View{
    @ObservedObject var main:Desk
    @ObservedObject var d:Desk
    @Binding var history:Bool
    var body:some View{
        let recent=main.threads.filter{$0.direct==true && $0.root==d.root && $0.mode==d.mode && !main.hiddenRecent.contains($0.id)}
        VStack(alignment:.leading,spacing:10){
            Text(d.mode+" chats in Trio").font(.headline)
            Text(Projects.short(d.root)).font(.caption).foregroundStyle(Palette.secondary)
            Button("All projects & chats…"){history=false;main.library(d.mode=="Codex" ? .codex:.trio)}.buttonStyle(.link)
            if recent.isEmpty{Text("No saved chats in this project.").font(.callout).padding(.vertical,12)}
            else{
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:3){
                        ForEach(recent){log in
                            Button{history=false;if log.id != d.selected{d.load(log)}}label:{
                                HStack{
                                    Image(systemName:log.id==d.selected ? "checkmark.circle.fill":"bubble.left")
                                    Text(log.title).lineLimit(1).truncationMode(.tail)
                                    Spacer()
                                    Text(log.date,style:.date).font(.caption).foregroundStyle(Palette.secondary)
                                }.contentShape(Rectangle())
                            }.buttonStyle(HoverButton(active:d.selected==log.id,tint:Palette.ink(d.mode)))
                        }
                    }
                }.frame(height:min(246,CGFloat(recent.count)*34))
            }
        }.frame(width:316).padding(15)
    }
}

struct PaneComposer:View{
    @ObservedObject var d:Desk
    let size:CGSize
    @State private var capturePopover=false
    @State private var attachmentPopover=false
    var tint:Color{Palette.ink(d.mode)}
    private var access:some View{
        Menu{
            Button{d.edit=true}label:{Label("Auto · project edits and commands",systemImage:d.edit ? "checkmark":"hammer")}
            Button{d.edit=false}label:{Label(d.mode=="Codex" ? "Read only":"Plan without editing",systemImage:!d.edit ? "checkmark":"eye")}
        }label:{
            HStack(spacing:3){
                if size.width>290 {Image(systemName:d.edit ? "bolt.fill":"eye").font(.system(size:10,weight:.medium)).foregroundStyle(d.edit ? tint:Palette.secondary)}
                if size.width<263 && d.mode=="Codex" && !d.edit {
                    Image(systemName:"eye").font(.system(size:11,weight:.medium))
                }else{Text(d.accessLabel).font(.system(size:11,weight:.medium)).lineLimit(1)}
            }
        }.menuStyle(.borderlessButton).fixedSize().disabled(d.running)
        .accessibilityLabel(d.mode+" access, "+d.accessLabel)
        .help(d.edit ? "Work on this project using the provider’s automatic checks. Sensitive requests may still need review.":"Explain or plan without project edits.")
    }
    private var send:some View{
        Group{
            if d.running{
                Button{d.stop()}label:{
                    Image(systemName:"stop.fill").font(.system(size:12,weight:.bold)).foregroundStyle(Palette.rose)
                        .frame(width:28,height:28).background(Palette.rose.opacity(0.13),in:Circle())
                }.buttonStyle(.plain).disabled(d.status=="Stopping…").help("Stop "+d.mode).accessibilityLabel("Stop "+d.mode)
            }else{
                Button{d.send()}label:{
                    Image(systemName:"arrow.up").font(.system(size:14,weight:.bold)).foregroundStyle(d.canSend ? Palette.canvas:Palette.muted)
                        .frame(width:28,height:28).background((d.canSend ? tint:Palette.ghost).gradient,in:Circle())
                }.buttonStyle(.plain).disabled(!d.canSend)
                    .help("Send to "+d.mode+"  ↵  ·  Shift + Return for a new line").accessibilityLabel("Send to "+d.mode)
            }
        }
    }
    @ViewBuilder private var attachmentTools:some View {
        Group{
            ToolButton("paperclip","Attach files to "+d.mode){d.pickFiles()}
            if d.permitsPictures {
                if size.width>445 {
                    ToolButton("macwindow.badge.plus","Attach a window to Codex"){d.capture(false)}
                    ToolButton("viewfinder","Capture an area for Codex"){d.capture(true)}
                }else{
                    Menu{
                        Button("Attach a window"){d.capture(false)}
                        Button("Capture an area"){d.capture(true)}
                    }label:{Image(systemName:"viewfinder").font(.system(size:14))}.menuStyle(.borderlessButton)
                        .menuIndicator(.hidden).fixedSize().accessibilityLabel("Capture for Codex")
                }
            }
        }.disabled(d.running || d.capturing)
    }
    @ViewBuilder private var notice:some View{
        if d.showCaptureHelp {
            HStack{
                Button("Capture help"){capturePopover=true}.buttonStyle(.link)
                Spacer()
                Button("Paste"){d.pasteCapture()}.buttonStyle(.link)
                ToolButton("xmark","Dismiss capture help"){d.showCaptureHelp=false}
            }.popover(isPresented:$capturePopover){
                VStack(alignment:.leading,spacing:10){
                    Text("Attach a screenshot").font(.headline)
                    Text("Allow Trio in Screen & System Audio Recording, or press ⌃⇧⌘4, tap Space and click a window. Then paste with ⌘V.")
                        .font(.callout).fixedSize(horizontal:false,vertical:true)
                    Button("Open Settings"){d.openScreenSettings()}
                }.frame(width:250).padding(14)
            }
        }else if !d.warning.isEmpty {
            HStack{
                Text(d.warning).font(.caption).foregroundStyle(Palette.amber).lineLimit(2).help(d.warning)
                Spacer(minLength:0)
                ToolButton("xmark","Dismiss notice"){d.warning=""}
            }
        }else if !d.running && (!d.initialText.isEmpty || !d.suspendedFiles.isEmpty) && d.draft.isEmpty && d.attachments.isEmpty {
            HStack{
                Text(d.status=="Stopped" ? "Stopped":d.status.hasPrefix("Needs attention") ? d.status:"Needs attention")
                    .font(.caption).foregroundStyle(Palette.secondary).lineLimit(2).help(d.status)
                Spacer(minLength:3)
                Button("Restore draft"){d.recoverDraft()}.buttonStyle(.link).font(.caption)
            }
        }
    }
    var body:some View {
        let low=size.height<255
        let tight=size.width<310
        let inputHeight:CGFloat=low ? 26:size.height<370 ? 32:size.height<570 ? 44:55
        VStack(alignment:.leading,spacing:low ? 2:5){
            notice
            VStack(alignment:.leading,spacing:low ? 2:5){
                if d.loadingFiles>0 || d.capturing || !d.attachments.isEmpty {
                    if low{
                        Button{attachmentPopover.toggle()}label:{Label("\(d.attachments.count) attached",systemImage:"paperclip")}.font(.caption).buttonStyle(.link)
                            .popover(isPresented:$attachmentPopover){AttachmentRow(d:d).frame(width:325).padding(12)}
                    }else{AttachmentRow(d:d)}
                }
                ZStack(alignment:.topLeading){
                    Input(d:d)
                    if d.draft.isEmpty{
                        Text(d.running ? "Draft a follow-up…":d.thread?.previewBusy==true ? "This preview is read-only":d.thread?.fromLibrary==true ? "Continue in a Trio branch…":"Message "+d.mode+"…")
                            .font(.system(size:14)).foregroundStyle(Palette.muted)
                            .lineLimit(low ? 1:2).padding(.horizontal,5).padding(.vertical,2).allowsHitTesting(false)
                    }
                }.frame(height:inputHeight)
                HStack(spacing:tight ? 3:5){
                    attachmentTools
                    if !tight {Divider().frame(height:14).padding(.horizontal,2)}
                    if d.mode=="DeepSeek" {
                        Label("Read only",systemImage:"lock").font(.system(size:11,weight:.medium)).foregroundStyle(tint)
                            .help("Clerical tasks only. Use Codex or Antigravity for planning, project changes and review.")
                    } else {access}
                    Spacer(minLength:1)
                    if d.mode=="Codex" {
                        ModelChooser(d:d,compact:size.width<545,tiny:size.width<365,minimum:size.width<283)
                    }else if size.width>490 && !d.currentModel.isEmpty{
                        Text(d.currentModel).font(.system(size:11)).lineLimit(1).foregroundStyle(Palette.muted)
                    }else if size.width>545 && !d.running {
                        Text("⇧↵  New line").font(.system(size:11)).foregroundStyle(Palette.muted)
                    }
                    send
                }
            }.padding(.horizontal,tight ? 6:9).padding(.vertical,low ? 4:8)
                .background(Palette.surface,in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).stroke(Palette.rule,lineWidth:1))
                .shadow(color:.black.opacity(0.05),radius:6,y:3)
        }
    }
}

struct ApprovalBox:View{
    @ObservedObject var d:Desk
    let question:PaneRequest
    @State private var answer=""
    var body:some View{
        ScrollView {
            VStack(alignment:.leading,spacing:10){
                Label(question.title,systemImage:question.kind=="text" ? "questionmark.bubble":"lock.shield")
                    .font(.headline).foregroundStyle(Palette.ink(d.mode))
                Text(verbatim:question.detail).font(.system(size:12,design:.monospaced)).lineSpacing(2)
                    .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    .padding(9).frame(maxWidth:.infinity,alignment:.leading).background(Palette.subtle,in:RoundedRectangle(cornerRadius:9))
                if question.kind=="text"{
                    TextField("Your answer",text:$answer,axis:.vertical).lineLimit(1...5).textFieldStyle(.roundedBorder)
                }
                HStack{
                    Button(question.kind=="text" ? "Skip":"Decline"){d.answer(question,"")}
                    Spacer()
                    Button(question.kind=="text" ? "Reply":"Allow once"){d.answer(question,question.kind=="text" ? answer:"accept")}
                        .buttonStyle(.borderedProminent).disabled(question.kind=="text" && answer.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                Button("Stop this turn"){d.stop()}.font(.caption).buttonStyle(.link)
            }.frame(maxWidth:650,alignment:.leading).padding(15)
        }
    }
}
