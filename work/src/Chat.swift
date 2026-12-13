import SwiftUI
import AppKit

// Only a user's scroll gesture changes follow mode. Appending a large
// response never masquerades as the reader deliberately scrolling away.
private struct ReadingPosition:NSViewRepresentable {
    let report:(Bool)->Void
    func makeNSView(context:Context)->Probe {let p=Probe();p.report=report;return p}
    func updateNSView(_ p:Probe,context:Context){p.report=report}
    final class Probe:NSView {
        var report:((Bool)->Void)?
        private var observation:NSObjectProtocol?
        private weak var scroll:NSScrollView?
        override func hitTest(_ p:NSPoint)->NSView?{nil}
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            if let observation{NotificationCenter.default.removeObserver(observation)}
            observation=nil
            guard window != nil,let scroll=enclosingScrollView else{return}
            self.scroll=scroll
            observation=NotificationCenter.default.addObserver(forName:NSScrollView.didLiveScrollNotification,object:scroll,queue:.main){[weak self] _ in
                guard let self,let scroll=self.scroll,let doc=scroll.documentView else{return}
                let visible=scroll.documentVisibleRect
                let remaining=doc.isFlipped ? doc.bounds.maxY-visible.maxY:visible.minY-doc.bounds.minY
                self.report?(remaining<48)
            }
        }
        deinit{if let observation {NotificationCenter.default.removeObserver(observation)}}
    }
}
struct ChatStream:View {
    @ObservedObject var d:Desk
    let person:String?
    var compact=false
    @State private var following=true
    var entries:[Entry]{
        let all=d.thread?.items ?? []
        if let person{return all.filter{$0.who==person || ($0.kind=="route" && person=="Antigravity") || ($0.who=="You" && ($0.step==person || $0.step=="Team"))}}
        return all
    }
    var body:some View {
        ScrollViewReader{proxy in
            ScrollView{
                LazyVStack(alignment:.leading,spacing:compact ? 14:18){
                    ForEach(entries){e in
                        MessageView(entry:e,compact:compact).equatable().id(e.id)
                    }
                    ForEach(d.busy.keys.sorted().filter{person==nil || person==$0},id:\.self){name in
                        VStack(alignment:.leading,spacing:8){
                            HStack(spacing:6){
                                AppMark(name:name,size:22)
                                if !d.isPane{Text(name).fontWeight(.semibold)}
                                Text(d.busy[name] ?? "").font(.callout).foregroundStyle(Palette.secondary)
                                ProgressView().controlSize(.mini)
                            }
                            if !d.activities.isEmpty {ActionList(items:d.activities)}
                            if !d.streaming.isEmpty {
                                Text(verbatim:d.streaming).font(.system(size:compact ? 13.5:14.5))
                                    .textSelection(.enabled).lineSpacing(3)
                                    .fixedSize(horizontal:false,vertical:true)
                            }
                        }.padding(.horizontal,3)
                    }
                    Color.clear.frame(height:1).id("end")
                }.padding(compact ? 13:22).frame(maxWidth:900,alignment:.leading).frame(maxWidth:.infinity)
                .background(ReadingPosition{value in if following != value{following=value}})
            }
            .overlay(alignment:.bottom){
                if !following {
                    Button{following=true;proxy.scrollTo("end",anchor:.bottom)}label:{
                        Label("Latest",systemImage:"arrow.down").font(.system(size:12,weight:.semibold))
                            .padding(.horizontal,11).padding(.vertical,6)
                            .background(.regularMaterial,in:Capsule()).overlay(Capsule().stroke(Palette.rule))
                            .shadow(color:.black.opacity(0.1),radius:4,y:2)
                    }.buttonStyle(.plain).padding(.bottom,8).help("Jump to the latest reply and follow new messages")
                }
            }
            .onAppear{following=true;proxy.scrollTo("end",anchor:.bottom)}
            .onChange(of:d.streaming.utf8.count / 72){_,_ in
                if following && d.running && !d.streaming.isEmpty {proxy.scrollTo("end",anchor:.bottom)}
            }
            .onChange(of:d.activities.count){_,_ in
                if following && d.running {proxy.scrollTo("end",anchor:.bottom)}
            }
            .onChange(of:entries.last?.id){_,value in
                if entries.last?.who=="You" {following=true}
                if let value,following {DispatchQueue.main.async{if following{proxy.scrollTo(value,anchor:.top)}}}
            }
            .onChange(of:d.selected){_,_ in following=true;DispatchQueue.main.async{proxy.scrollTo("end",anchor:.bottom)}}
        }
    }
}
struct MessageView:View,Equatable {
    let entry:Entry
    let compact:Bool
    static func ==(a:Self,b:Self)->Bool{a.entry.id==b.entry.id && a.compact==b.compact}
    var user:Bool{entry.who=="You"}
    @State var copied=false
    var body:some View{
        VStack(alignment:.leading,spacing:7){
            HStack(spacing:6) {
                if entry.kind=="route" {Logo(size:23)}else if !user{AppMark(name:entry.who,size:23)}
                Text(entry.who).font(.system(size:13,weight:.semibold)).foregroundStyle(user ? Color.primary:Palette.ink(entry.who))
                if !user && !compact && entry.step != "Reply" {Text(entry.step).foregroundStyle(Palette.secondary).font(.caption)}
                if let model=entry.modelLabel,!compact{
                    Text(model).font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(Palette.muted).help("Selected model · "+model)
                }
                Spacer()
                Button{
                    NSPasteboard.general.clearContents();NSPasteboard.general.setString(entry.text,forType:.string)
                    copied=true;DispatchQueue.main.asyncAfter(deadline:.now()+1.2){copied=false}
                }label:{Image(systemName:copied ? "checkmark":"doc.on.doc").font(.caption).foregroundStyle(Palette.muted)}
                .buttonStyle(.plain).help("Copy message").accessibilityLabel("Copy message")
            }
            if let actions=entry.actions,!actions.isEmpty {ActionList(items:actions)}
            if let files=entry.fileNames,!files.isEmpty{
                Label(files.joined(separator:"  ·  "),systemImage:"paperclip").font(.caption).foregroundStyle(Palette.secondary).lineLimit(3)
            }
            Group {
                if !user,entry.kind != "route",entry.text.count<55000,let formatted=try? AttributedString(markdown:entry.text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace)){
                    Text(formatted)
                }else{Text(verbatim:entry.text)}
            }.font(.system(size:compact ? 13.5:14.5)).textSelection(.enabled).lineSpacing(3)
                .foregroundStyle(entry.kind=="error" ? Color.red:.primary)
                .fixedSize(horizontal:false,vertical:true)
        }.padding(user ? (compact ? 10:14):3)
            .background(user ? Palette.accent.opacity(0.08):entry.kind=="route" ? Palette.mint.opacity(0.08):Color.clear,in:RoundedRectangle(cornerRadius:14))
    }
}

struct ActionList:View {
    let items:[StepRecord]
    @State private var open=false
    var body:some View{
        let count=items.count
        let failed=items.filter(\.blocked).count
        let title=String(count)+(count==1 ? " action":" actions")+(failed==0 ? "":" · "+String(failed)+" need attention")
        VStack(alignment:.leading,spacing:5){
            Button{open.toggle()}label:{
                HStack(spacing:5){
                    Image(systemName:"chevron.right").font(.system(size:9,weight:.semibold)).rotationEffect(.degrees(open ? 90:0))
                    Text(title).font(.system(size:11.5,weight:.medium))
                }.foregroundStyle(failed==0 ? Palette.secondary:Palette.amber).padding(.vertical,3)
            }.buttonStyle(.plain).help("Show or hide work done in the background")
            if open{
                ForEach(items){item in
                    Label(item.title,systemImage:item.blocked ? "exclamationmark.circle":"checkmark.circle")
                        .font(.caption).foregroundStyle(item.blocked ? Palette.amber:Palette.secondary)
                }
            }
        }
    }
}
