import SwiftUI
import AppKit
import ApplicationServices

struct AccessSheet:View {
    @ObservedObject var d:Desk
    @State private var screen=CGPreflightScreenCaptureAccess()
    @State private var windows=AXIsProcessTrusted()
    @State private var requested=false
    private func check() {
        screen=CGPreflightScreenCaptureAccess()
        windows=AXIsProcessTrusted()
    }
    private func status(_ text:String,_ tint:Color)->some View{
        Text(text).font(.system(size:11,weight:.semibold)).foregroundStyle(tint)
            .padding(.horizontal,9).padding(.vertical,4).background(tint.opacity(0.11),in:Capsule())
    }
    private func row(_ name:String,_ text:String,_ label:String,_ color:Color)->some View {
        HStack(alignment:.top,spacing:11){
            AppMark(name:name,size:30)
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(name).font(.system(size:14,weight:.semibold))
                    Spacer()
                    status(label,color)
                }
                Text(text).font(.callout).foregroundStyle(Palette.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack{
                Image(systemName:"lock.shield").foregroundStyle(Palette.accent).font(.title2)
                Text("Access & permissions").font(.title2.bold())
                Spacer()
                Button("Done"){d.openAccess=false}.keyboardShortcut(.defaultAction)
            }
            VStack(alignment:.leading,spacing:13){
                Text("In-window chats").font(.headline)
                Text("Choose a project to work on your files. Without a project, chats use Trio’s own workspace. Use the menu next to the paperclip to change a chat’s access.")
                    .font(.callout).foregroundStyle(Palette.secondary).fixedSize(horizontal:false,vertical:true)
                row("Codex","Auto allows project edits and commands with Codex’s automatic review. Choose Read only to prevent project edits.","Auto by default",Palette.mint)
                row("Antigravity","Auto lets Antigravity run project tools in its sandbox. Choose Plan to discuss changes before editing.","Auto by default",Palette.ink("Antigravity"))
                row("DeepSeek","Chat is for simple clerical tasks. In Collaboration it only sorts filenames. Its optional Web app has separate controls.","Read only",Palette.ink("DeepSeek"))
            }.padding(15).background(Palette.surface,in:RoundedRectangle(cornerRadius:14))
            VStack(alignment:.leading,spacing:10){
                HStack{
                    Label("Appshots & Live view",systemImage:"macwindow.badge.plus").font(.headline)
                    Spacer()
                    status(screen ? "Screen access on":"Screen access off",screen ? Palette.mint:Palette.secondary)
                }
                Text("Appshots attach one image to your draft. Live view displays selected harness windows locally without audio or saved video. Both start only when you choose them.")
                    .font(.callout).foregroundStyle(Palette.secondary).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:10) {
                    if !screen && !requested {
                        Button("Request screen access"){
                            requested=true
                            screen=CGRequestScreenCaptureAccess()
                        }
                    }
                    Button("Open Screen Recording settings"){d.openScreenSettings()}
                    Spacer()
                    Button("Check again"){check()}.buttonStyle(.link)
                }.controlSize(.small)
                if requested && !screen {
                    Text("In System Settings, enable Trio and restart it if macOS asks.").font(.caption).foregroundStyle(Palette.amber)
                }
            }.padding(15).background(Palette.surface,in:RoundedRectangle(cornerRadius:14))
            VStack(alignment:.leading,spacing:6){
                HStack{
                    Label("Full Codex & original apps",systemImage:"macwindow.on.rectangle").font(.headline)
                    Spacer()
                    status(windows ? "Accessibility on":"Optional",windows ? Palette.mint:Palette.secondary)
                    if !windows {
                        Button("Set up"){Original.shared.request()}.controlSize(.small)
                    }
                }
                Text("Direct tabs use Accessibility to arrange selected windows once and follow their movement. In-window chats work without it.")
                    .font(.callout).foregroundStyle(Palette.secondary).fixedSize(horizontal:false,vertical:true)
            }.padding(.horizontal,5)
        }.padding(22).frame(width:536).background(Palette.canvas)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in check()}
    }
}
