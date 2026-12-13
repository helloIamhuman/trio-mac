import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// A plain text editor keeps the system's selection, dictation and IME behavior.
final class InputArea:NSTextView {
    weak var desk:Desk?
    var onSend:(()->Void)?
    override var needsPanelToBecomeKey:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {isEditable}
    // Set only this window's responder. Quick Codex is a nonactivating
    // panel, so its dismissal may leave the main window temporarily inactive.
    // Setting the responder still works then and never brings Trio forward.
    func focusForChat(whenVacant:Bool){
        guard let window,let desk,desk.input === self,
              window.attachedSheet==nil,!desk.capturing,desk.question==nil,
              isEditable,acceptsFirstResponder,window.firstResponder !== self,
              !isHiddenOrHasHiddenAncestor else{return}
        if desk.isPane {
            guard PaneHub.shared.target==desk.mode,
                  SessionRack.shared.preferred(desk.mode) == .chat else{return}
            if let main=QuickController.shared.mainDesk {
                guard main.native,!main.desktopLayout,Original.shared.name==nil,
                      PaneHub.shared.current(main) === desk else{return}
            }
        }
        // A remount or completed request must not hijack the browser,
        // an approval field, or another editor with ongoing marked text.
        if whenVacant,let other=window.firstResponder,other !== window {
            guard let area=other as? InputArea,area.desk === desk,!area.hasMarkedText() else{return}
        }
        window.makeFirstResponder(self)
    }
    override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        guard let window,let desk else{return}
        desk.input=self;desk.owner=window
        if !desk.isPane || PaneHub.shared.target==desk.mode {window.initialFirstResponder=self}
        DispatchQueue.main.async{[weak self] in self?.focusForChat(whenVacant:true)}
    }
    override func becomeFirstResponder()->Bool{
        let ok=super.becomeFirstResponder()
        if ok,let desk,desk.isPane {
            DispatchQueue.main.async { [weak self, weak desk] in
                if let self,let desk,self.window?.firstResponder === self {PaneHub.shared.focus(desk.mode)}
            }
        }
        return ok
    }
    override func keyDown(with event:NSEvent){
        if let desk,desk.isPane || desk.quick,!hasMarkedText(),event.keyCode==36 || event.keyCode==76 {
            let flags=event.modifierFlags.intersection([.shift,.command,.control,.option])
            if desk.running && flags.isEmpty {insertNewline(nil);return}
            if flags.isEmpty || flags == .command{onSend?();return}
            if flags == .shift || flags == .option {insertNewline(nil);return}
        }
        super.keyDown(with:event)
    }
    override func paste(_ sender:Any?){
        if desk?.paste(.general)==true {return}
        pasteAsPlainText(sender)
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        guard window?.firstResponder === self else{return super.performKeyEquivalent(with:event)}
        let flags=event.modifierFlags.intersection([.command,.shift,.control,.option])
        if flags == .command {
            if event.keyCode==36 || event.keyCode==76 {onSend?();return true}
            switch event.charactersIgnoringModifiers?.lowercased(){
            case "v":paste(nil);return true
            case "a":selectAll(nil);return true
            case "x":cut(nil);return true
            case "c":copy(nil);return true
            case "z":undoManager?.undo();return true
            default:break
            }
        }
        return super.performKeyEquivalent(with:event)
    }
    override func cancelOperation(_ sender:Any?){
        if desk?.quick==true {window?.orderOut(nil)}else{super.cancelOperation(sender)}
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation{
        if let desk,desk.acceptsFiles,sender.draggingPasteboard.availableType(from:[.fileURL,.png,.tiff]) != nil{return .copy}
        return super.draggingEntered(sender)
    }
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool{
        if desk?.paste(sender.draggingPasteboard)==true{return true}
        return super.performDragOperation(sender)
    }
}
struct Input: NSViewRepresentable {
    @ObservedObject var d:Desk
    class Coordinator:NSObject,NSTextViewDelegate{
        let d:Desk
        var lastFocus = -1
        init(_ d:Desk){self.d=d}
        func textDidChange(_ notification:Notification){
            guard let area=notification.object as? InputArea else{return}
            if d.draft != area.string {d.draft=area.string}
        }
    }
    func makeCoordinator()->Coordinator{Coordinator(d)}
    func makeNSView(context:Context)->NSScrollView{
        let view=NSScrollView()
        view.drawsBackground=false;view.hasVerticalScroller=true;view.autohidesScrollers=true
        view.scrollerStyle = .overlay
        let field=InputArea(frame:NSRect(x:0,y:0,width:200,height:52))
        field.delegate=context.coordinator;field.desk=d
        field.onSend={ [weak d] in d?.send() }
        field.textContainerInset=NSSize(width:0,height:2)
        field.font=NSFont.systemFont(ofSize:d.quick || d.isPane ? 14:15)
        field.textColor = .textColor;field.insertionPointColor = .textColor
        field.isRichText=false;field.drawsBackground=false;field.allowsUndo=true
        field.isAutomaticDashSubstitutionEnabled=false;field.isAutomaticQuoteSubstitutionEnabled=false
        field.isAutomaticTextReplacementEnabled=false;field.isAutomaticSpellingCorrectionEnabled=false
        field.isVerticallyResizable=true;field.isHorizontallyResizable=false
        field.autoresizingMask=[.width];field.textContainer?.widthTracksTextView=true
        field.textContainer?.containerSize=NSSize(width:200,height:CGFloat.greatestFiniteMagnitude)
        field.registerForDraggedTypes([.fileURL,.tiff,.png])
        field.setAccessibilityLabel(d.quick ? "Message Quick Codex":d.isPane ? "Message "+d.mode:"Message")
        view.documentView=field
        return view
    }
    func updateNSView(_ view:NSScrollView,context:Context){
        guard let field=view.documentView as? InputArea else{return}
        if field.string != d.draft && !field.hasMarkedText(){field.string=d.draft;field.undoManager?.removeAllActions(withTarget:field)}
        // A new draft is independent from the immutable request in flight.
        // The send gate still allows only one turn at a time.
        let editable=d.thread?.previewBusy != true
        if field.isEditable != editable {field.isEditable=editable}
        if context.coordinator.lastFocus != d.inputFocus {
            context.coordinator.lastFocus=d.inputFocus
            DispatchQueue.main.async { [weak field] in field?.focusForChat(whenVacant:true) }
        }
    }
}
struct AttachmentRow:View {
    @ObservedObject var d:Desk
    @State var preview:Attachment?
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:8){
                ForEach(d.attachments){a in
                    HStack(spacing:4){
                        Button{preview=a} label:{
                            HStack(spacing:7){
                                Image(nsImage:a.icon).resizable().aspectRatio(contentMode:a.picture==nil ? .fit:.fill)
                                    .frame(width:34,height:34).clipShape(RoundedRectangle(cornerRadius:6))
                                VStack(alignment:.leading,spacing:3){
                                    Text(a.name).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.middle).frame(maxWidth:116,alignment:.leading)
                                    Text(a.detail).font(.system(size:10)).foregroundStyle(Palette.secondary)
                                }
                            }
                        }.buttonStyle(.plain).help("Preview "+a.name)
                        Button{d.attachments.removeAll{$0.id==a.id}}label:{
                            Image(systemName:"xmark.circle.fill").symbolRenderingMode(.hierarchical).foregroundStyle(.secondary).font(.system(size:14))
                        }.buttonStyle(.plain).accessibilityLabel("Remove "+a.name).help("Remove from draft")
                    }.padding(6).background(Palette.subtle,in:RoundedRectangle(cornerRadius:10))
                }
                if d.loadingFiles>0 || d.capturing {ProgressView().controlSize(.small).padding(6)}
            }.padding(.horizontal,2)
        }.frame(height:48)
        .popover(item:$preview){item in
            VStack(alignment:.leading,spacing:10) {
                HStack {Text(item.name).bold().lineLimit(1).truncationMode(.middle);Spacer();Button("Done"){preview=nil}}
                if item.picture != nil {Image(nsImage:item.icon).resizable().scaledToFit().frame(maxWidth:560,maxHeight:380)}
                else if item.kind=="page",let text=item.excerpt{
                    ScrollView{Text(verbatim:text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(10)}
                        .frame(height:240).background(Palette.subtle,in:RoundedRectangle(cornerRadius:9))
                }
                else if let u=item.origin {
                    HStack{Image(nsImage:item.icon).resizable().frame(width:52,height:52);Text(u.path).font(.callout).textSelection(.enabled)}
                    if let text=item.excerpt,!text.isEmpty {
                        ScrollView{Text(verbatim:String(text.prefix(1800))).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(9)}
                            .frame(maxHeight:165).background(Palette.subtle,in:RoundedRectangle(cornerRadius:9))
                    }
                    Button("Show in Finder"){NSWorkspace.shared.activateFileViewerSelecting([u])}
                }
                Text(item.kind=="page" ? "Only this excerpt will accompany your message. Check for private information." : item.kind=="folder" ? "The assistant receives the location of this folder." : item.picture==nil ? "The assistant receives a local reference and an excerpt when available." : "Codex will receive this image with your next message.").font(.caption).foregroundStyle(Palette.secondary)
            }.padding(15).frame(width:d.quick ? 360:480)
        }
    }
}
struct Composer:View{
    @ObservedObject var d:Desk
    @State private var target=false
    var hint:String{
        if d.quick {return "Ask Codex about a file or window…"}
        if d.mode=="Team" {return "What should the team work on?"}
        return "Message "+d.mode+"…"
    }
    var body:some View{
        VStack(alignment:.leading,spacing:8){
            if d.showCaptureHelp && d.acceptsFiles {
                VStack(alignment:.leading,spacing:6){
                    HStack{
                        Text("Allow Trio to capture a window").font(.system(size:12.5,weight:.semibold))
                        Spacer()
                        ToolButton("xmark","Dismiss capture help"){d.showCaptureHelp=false}
                    }
                    Text("Enable Trio in Screen & System Audio Recording. Or press ⌃⇧⌘4, then Space, click a window and paste it here.")
                        .font(.system(size:12)).foregroundStyle(Palette.secondary).fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:10){
                        Button("Open Settings"){d.openScreenSettings()}
                        Button("Paste screenshot"){d.pasteCapture()}
                    }.controlSize(.small)
                }.padding(.horizontal,11).padding(.bottom,9)
                    .background(Palette.accent.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
            }
            if !d.warning.isEmpty {
                HStack{
                    Image(systemName:"exclamationmark.circle").foregroundStyle(Palette.amber)
                    Text(d.warning).lineLimit(4).font(.callout).textSelection(.enabled)
                    Spacer();ToolButton("xmark","Dismiss"){d.warning=""}
                }
            }
            if !d.acceptsFiles && !d.attachments.isEmpty {
                Label("Switch to Codex or Collaboration to send these attachments, or remove them from this draft.",systemImage:"paperclip")
                    .font(.callout).foregroundStyle(Palette.amber)
            }
            if d.running || !d.status.isEmpty {
                HStack(spacing:7){
                    if d.running {ProgressView().controlSize(.small)}
                    else{Image(systemName:d.status.contains("passed") || d.status=="Complete" ? "checkmark.circle.fill":"info.circle").foregroundStyle(d.status.hasPrefix("Needs") ? Palette.amber:Palette.mint)}
                    Text(d.running && !d.busy.isEmpty ? d.busy.values.sorted().joined(separator:"  ·  ") : d.status)
                        .font(.system(size:12,weight:.medium)).lineLimit(3).help(d.status).textSelection(.enabled)
                    Spacer(minLength:3)
                    if d.used>0 && !d.quick {Text("\(d.used) / \(d.cap) calls").font(.caption).monospacedDigit().foregroundStyle(Palette.secondary)}
                    if !d.running && d.draft.isEmpty && d.attachments.isEmpty && (!d.initialText.isEmpty || !d.suspendedFiles.isEmpty) {
                        Button("Restore draft"){d.recoverDraft()}.buttonStyle(.link).font(.caption)
                    }
                }.padding(.horizontal,4)
            }
            if d.mode=="Team" && !d.quick {TeamModelBar(d:d).padding(.horizontal,2)}
            VStack(spacing:7){
                if !d.attachments.isEmpty || d.loadingFiles>0 || d.capturing {AttachmentRow(d:d)}
                ZStack(alignment:.topLeading){
                    Input(d:d)
                    if d.draft.isEmpty{
                        Text(d.running ? "Draft a follow-up…" : hint).font(.system(size:d.quick || d.isPane ? 14:15)).foregroundStyle(Palette.muted).padding(.horizontal,5).padding(.vertical,2).allowsHitTesting(false)
                    }
                }.frame(height:d.quick ? 48:64)
                HStack(spacing:4){
                    if d.acceptsFiles {
                        Group{
                            ToolButton("paperclip","Attach files or folders"){d.pickFiles()}
                            ToolButton("macwindow.badge.plus","Appshot · choose a window"){d.capture(false)}
                            ToolButton("viewfinder","Capture an area"){d.capture(true)}
                        }.disabled(d.running || d.capturing)
                    }
                    if !d.quick {
                        Divider().frame(height:16).padding(.horizontal,3)
                        Button {d.library(.projects)} label:{
                            HStack(spacing:6){
                                Image(systemName:"folder")
                                Text(d.projectName).lineLimit(1).truncationMode(.middle).font(.system(size:12,weight:.medium)).frame(maxWidth:120,alignment:.leading)
                            }
                        }.buttonStyle(HoverButton(pad:5)).disabled(d.running).help(d.root.isEmpty ? "Choose a project":d.root)
                    }
                    if d.usesCodex && d.mode != "Team" {
                        if d.quick {ModelChooser(d:d,compact:true)}
                        else{ModelChooser(d:d,compact:true).padding(.leading,5)}
                    }
                    Spacer(minLength:1)
                    if d.running{
                        Button{d.stop()}label:{Label("Stop",systemImage:"stop.fill").fontWeight(.semibold).padding(.horizontal,10).frame(height:32).background(Color.red.opacity(0.14),in:Capsule()).foregroundStyle(.red)}
                            .buttonStyle(.plain).disabled(d.status=="Stopping…")
                    }else{
                        if !d.quick && d.mode=="Team" {
                            if d.profile=="Auto" {AutoCeilingMenu(d:d).padding(.trailing,4)}
                            else {Text("Up to \(d.maximumCalls) calls")
                                .font(.system(size:12,weight:.medium)).foregroundStyle(Palette.secondary)
                                .lineLimit(1).fixedSize().padding(.trailing,6)}
                        }
                        Button{d.send()}label:{
                            HStack(spacing:8){
                                if !d.quick {Text(d.mode=="Team" ? "Run team":"Send").font(.system(size:13,weight:.semibold))}
                                Image(systemName:"arrow.up").font(.system(size:14,weight:.bold))
                            }.padding(.horizontal,d.quick ? 10:15).frame(height:34)
                                .foregroundStyle(d.canSend ? Color.white:Palette.muted)
                                .background((d.canSend ? Palette.fill:Palette.ghost).gradient,in:Capsule())
                        }.buttonStyle(.plain).keyboardShortcut(.return,modifiers:.command)
                        .disabled(!d.canSend).help("Send  ⌘↵").accessibilityLabel(d.mode=="Team" ? "Run team":"Send")
                    }
                }
            }.padding(d.quick ? 10:13)
                .background(Palette.surface,in:RoundedRectangle(cornerRadius:18))
                .overlay(RoundedRectangle(cornerRadius:18).stroke(target ? Palette.accent:Palette.rule,lineWidth:target ? 2:1))
                .shadow(color:.black.opacity(0.055),radius:9,y:4)
                .onDrop(of:[UTType.fileURL,UTType.image],isTargeted:$target){d.drop($0)}
            if !d.quick {
                HStack(spacing:5) {
                    Text(!d.attachments.isEmpty && d.mode=="Team" ? "Files go to Codex. Reviewers may see its report." : d.mode=="Team" ? "Codex can edit the selected folder. Provider usage applies." : d.edit ? "Project edits enabled" : "Read only · Uses your CLI account")
                    Button("Details"){d.openInfo=true}.buttonStyle(.link)
                    Spacer();Text("⌘↵  Send")
                }.lineLimit(1).font(.system(size:11.5)).foregroundStyle(Palette.muted).padding(.horizontal,5)
            }
        }
    }
}
