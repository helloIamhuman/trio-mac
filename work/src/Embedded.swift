import AppKit
import SwiftUI
import SwiftTerm
import WebKit

// Each panel owns the actual interactive provider interface. Detaching a view during
// navigation does not quit the task, reset scrollback or make another window.
enum Surface:String,CaseIterable {case chat="Chat",local="Terminal",web="Web"}

// Web clients often focus their composer after loading. Honor explicit mouse
// and keyboard navigation, but don't let a late load redirect another draft.
final class HarnessWebView:WKWebView {
    var provider=""
    override func becomeFirstResponder()->Bool {
        let event=NSApp.currentEvent
        let click=event?.type == .leftMouseDown && event?.window === window &&
            bounds.contains(convert(event?.locationInWindow ?? .zero,from:nil))
        let tab=event?.type == .keyDown && event?.keyCode==48
        if Stage.shared.arrangement.kind != .single && PaneHub.shared.target != provider && !click && !tab {
            return false
        }
        guard super.becomeFirstResponder() else{return false}
        DispatchQueue.main.async { [weak self] in
            guard let self,self.window?.firstResponder === self else{return}
            PaneHub.shared.focus(self.provider)
        }
        return true
    }
}

final class SessionRack:ObservableObject {
    static let shared=SessionRack()
    private var sessions=[String:HarnessSession]()
    @Published private var choices=[String:Surface]()
    let scratch=support.appendingPathComponent("Workspace",isDirectory:true).path
    func root(_ folder:String)->String {folder.isEmpty ? scratch:folder}
    func preferred(_ name:String)->Surface {choices[name] ?? .chat}
    func use(_ kind:Surface,for name:String){
        guard name != "DeepSeek" || kind != .local else{return}
        if preferred(name) != kind {choices[name]=kind}
    }
    func get(_ name:String,_ folder:String,_ kind:Surface)->HarnessSession {
        precondition(kind != .chat)
        let directory=root(folder)
        let key=name+"\n"+kind.rawValue+"\n"+(name=="DeepSeek" || kind == .web ? "":directory)
        if let session=sessions[key]{return session}
        let session=HarnessSession(name:name,folder:directory,kind:kind)
        sessions[key]=session;return session
    }
    func stopAll(){for s in sessions.values {s.end()};sessions.removeAll()}
    var activeFolders:[String]{
        let roots=sessions.values.filter{$0.running && !$0.isSite}.map(\.folder)
        return Array(Set(roots)).sorted()
    }
}

final class HarnessSession:NSObject,ObservableObject,LocalProcessTerminalViewDelegate,TerminalViewDelegate,WKUIDelegate,WKNavigationDelegate {
    let name:String
    let folder:String
    let kind:Surface
    private var stamp=UUID()
    private(set) var terminal:LocalProcessTerminalView?
    private(set) var browser:WKWebView?
    private var service:Process?
    private var localPort:Int?
    private var firstLoad:URL?
    private var started=false
    private var didStop=false
    @Published private(set) var running=false
    @Published private(set) var loading=false
    @Published private(set) var problem=""
    @Published private(set) var generation=0
    @Published var pointSize:CGFloat=13
    var isSite:Bool {name=="DeepSeek" || kind == .web}
    var view:NSView? {if let terminal{return terminal};return browser}
    var directoryTitle:String{
        if name=="DeepSeek" {return "Local web"}
        if kind == .web {return "Web"}
        return folder==SessionRack.shared.scratch ? "Trio workspace":URL(fileURLWithPath:folder).lastPathComponent
    }
    init(name:String,folder:String,kind:Surface){
        self.name=name;self.folder=folder;self.kind=kind
    }
    private static let executable=[
        "Codex":InstallPaths.tool("codex",preferred:apps["Codex"]!+"/Contents/Resources/codex-cli/bin/codex"),
        "Antigravity":InstallPaths.tool("agy",preferred:home.path+"/.codex/tools/antigravity-cli/agy"),
        "DeepSeek":InstallPaths.tool("dsh",preferred:apps["DeepSeek"]!+"/Contents/Resources/runtime/cli/bin/dsh")
    ]
    private var env:[String:String]{
        var e=[String:String]()
        for key in ["HOME","USER","LOGNAME","SHELL","TMPDIR","SSH_AUTH_SOCK","__CF_USER_TEXT_ENCODING","LC_CTYPE","LANG"]{
            if let v=ProcessInfo.processInfo.environment[key]{e[key]=v}
        }
        e["PATH"]="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"+home.path+"/.local/bin"
        e["PWD"]=folder;e["TERM"]="xterm-256color";e["COLORTERM"]="truecolor";e["LANG"]="en_US.UTF-8"
        e["TERM_PROGRAM"]="Trio";e["TERM_PROGRAM_VERSION"]="2.4"
        return e
    }
    func start(){
        guard !started else{return}
        started=true;didStop=false;problem="";stamp=UUID()
        let fm=FileManager.default
        do {
            if folder==SessionRack.shared.scratch {try fm.createDirectory(atPath:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
            var directory:ObjCBool=false
            guard fm.fileExists(atPath:folder,isDirectory:&directory),directory.boolValue else{throw Failure("Select an available project folder.")}
            if isSite {
                let cfg=WKWebViewConfiguration()
                if name=="DeepSeek"{cfg.websiteDataStore = .nonPersistent()}
                let web=HarnessWebView(frame:.zero,configuration:cfg)
                web.provider=name
                web.navigationDelegate=self;web.uiDelegate=self;web.allowsBackForwardNavigationGestures=true
                browser=web;generation+=1;loading=true
                if name=="DeepSeek"{try startWebService()}
                else {
                    let target=name=="Antigravity" ? "https://antigravity.google.com/" : "https://chatgpt.com/codex/cloud"
                    firstLoad=URL(string:target)
                    web.load(URLRequest(url:firstLoad!));running=true
                }
            }else{
                guard let file=Self.executable[name],fm.isExecutableFile(atPath:file) else{throw Failure("The "+name+" command isn’t installed.")}
                let t=LocalProcessTerminalView(frame:NSRect(x:0,y:0,width:780,height:530))
                terminal=t
                t.processDelegate=self
                // Forward input and dimensions only. Terminal escape sequences
                // cannot read or overwrite the system clipboard.
                t.terminalDelegate=self
                t.optionAsMetaKey=false
                t.nativeBackgroundColor=NSColor(srgbRed:0.079,green:0.085,blue:0.104,alpha:1)
                t.nativeForegroundColor=NSColor(srgbRed:0.91,green:0.92,blue:0.95,alpha:1)
                t.caretColor=NSColor(srgbRed:0.48,green:0.88,blue:0.80,alpha:1)
                t.font=NSFont.monospacedSystemFont(ofSize:pointSize,weight:.regular)
                t.setAccessibilityLabel(name+" interactive session")
                generation+=1
                let args=name=="Codex" ? ["--cd",folder]:[]
                let vars=env.map{$0.key+"="+$0.value}
                // The provider owns its permissions, sign-in and interactive prompts.
                t.startProcess(executable:file,args:args,environment:vars,currentDirectory:folder)
                running=t.process.running
                if !running {throw Failure("Couldn’t start "+name+". Try opening a different project.")}
            }
        }catch{loading=false;problem=error.localizedDescription}
    }
    func changeSize(by delta:CGFloat){
        if let browser {browser.pageZoom=min(1.6,max(0.55,browser.pageZoom+delta*0.1))}
        if let terminal {
            pointSize=min(23,max(9,pointSize+delta))
            fitType(width:terminal.frame.width)
        }
    }
    func resetSize(){
        pointSize=13
        if let terminal {fitType(width:terminal.frame.width)}
        browser?.pageZoom=1
    }
    func fitType(width:CGFloat) {
        guard let terminal else{return}
        let adjusted=max(9,pointSize-(width<348 ? 2:width<460 ? 1:0))
        if terminal.font.pointSize != adjusted {terminal.font=NSFont.monospacedSystemFont(ofSize:adjusted,weight:.regular)}
    }
    func focus(){
        guard let v=view,let w=v.window,w.isKeyWindow,w.attachedSheet==nil else{return}
        w.makeFirstResponder(v)
    }
    func end(){
        didStop=true;stamp=UUID()
        if let t=terminal {
            t.processDelegate=nil;t.terminalDelegate=nil
            if t.process.running {t.terminate()}
        }
        terminal=nil
        browser?.stopLoading();browser?.uiDelegate=nil;browser?.navigationDelegate=nil;browser=nil
        if let p=service,p.isRunning {p.terminate()}
        service=nil;localPort=nil;firstLoad=nil
        running=false;loading=false;started=false;generation+=1
    }
    func restart(){end();start()}
    func closePane(){
        end();started=true;problem="Session closed"
    }
    func reload(){
        guard let web=browser else{return}
        problem=""
        if web.url != nil {web.reload()}else if let url=firstLoad {web.load(URLRequest(url:url))}
        else if !running {restart()}
    }
    func processTerminated(source:TerminalView,exitCode:Int32?){
        DispatchQueue.main.async { [weak self] in
            guard let self,source===self.terminal,!self.didStop else{return}
            self.running=false
            self.problem=(exitCode ?? 0)==0 ? "Session ended.":"The session ended. Check the message above, then restart."
        }
    }
    func sizeChanged(source:LocalProcessTerminalView,newCols:Int,newRows:Int){}
    func sizeChanged(source:TerminalView,newCols:Int,newRows:Int){
        terminal?.sizeChanged(source:source,newCols:newCols,newRows:newRows)
    }
    func send(source:TerminalView,data:ArraySlice<UInt8>){terminal?.send(source:source,data:data)}
    func setTerminalTitle(source:LocalProcessTerminalView,title:String){}
    func setTerminalTitle(source:TerminalView,title:String){}
    func hostCurrentDirectoryUpdate(source:TerminalView,directory:String?){}
    func scrolled(source:TerminalView,position:Double){}
    func rangeChanged(source:TerminalView,startY:Int,endY:Int){}
    func clipboardRead(source:TerminalView)->Data? {nil}
    func clipboardCopy(source:TerminalView,content:Data){}
    func requestOpenLink(source:TerminalView,link:String,params:[String:String]){
        guard let url=URL(string:link),url.scheme=="https" else{return}
        NSWorkspace.shared.open(url)
    }
    // Extract only the URL issued by this process. Don't print or persist the
    // one-use sign-in URL, launch a browser or bind to a network interface.
    static func bootstrap(_ line:String)->URL? {
        guard let r=line.range(of:#"http://127\.0\.0\.1:\d+/\?[A-Za-z0-9._~%&=+/-]+"#,options:.regularExpression),
              let url=URL(string:String(line[r])),let port=url.port,(1...65535).contains(port),
              url.host=="127.0.0.1",url.scheme=="http",url.query != nil else{return nil}
        return url
    }
    private func startWebService()throws {
        guard let file=Self.executable["DeepSeek"],FileManager.default.isExecutableFile(atPath:file) else{throw Failure("Install DeepSeek Harness to use this panel.")}
        let p=Process(),out=Pipe(),current=stamp
        p.executableURL=URL(fileURLWithPath:file)
        p.arguments=["--profile","web","--host","127.0.0.1","--port","0","--no-open"]
        p.environment=env;p.currentDirectoryURL=URL(fileURLWithPath:folder)
        p.standardOutput=out;p.standardError=out;p.standardInput=FileHandle.nullDevice
        service=p
        try p.run()
        running=true
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buffer=Data(),found=false
            while true{
                let data=out.fileHandleForReading.availableData
                if data.isEmpty {break}
                guard !found else{continue}
                buffer.append(data)
                while let pos=buffer.firstIndex(of:10){
                    let line=String(decoding:buffer[..<pos],as:UTF8.self);buffer.removeSubrange(...pos)
                    if let url=Self.bootstrap(line) {
                        found=true;buffer=Data()
                        DispatchQueue.main.async {[weak self] in
                            guard let self,self.stamp==current else{return}
                            self.localPort=url.port
                            self.browser?.load(URLRequest(url:url))
                        }
                        break
                    }
                }
                if buffer.count>65536{buffer=Data()}
            }
            p.waitUntilExit()
            DispatchQueue.main.async {[weak self] in
                guard let self,self.stamp==current else{return}
                self.running=false;self.loading=false
                self.problem="DeepSeek’s local interface closed. Restart it to reconnect."
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+22){[weak self] in
            guard let self,self.stamp==current,self.localPort==nil,self.running else{return}
            self.loading=false
            self.problem="DeepSeek hasn’t returned a local address. Try restarting this panel."
        }
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){loading=false;problem=""}
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        guard (error as NSError).code != NSURLErrorCancelled else{return}
        loading=false;problem="Unable to connect. Reload the panel or choose Local."
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){
        self.webView(webView,didFailProvisionalNavigation:navigation,withError:error)
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){problem="Web content paused. Reload to reconnect.";loading=false}
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        if action.targetFrame?.isMainFrame==true || action.targetFrame==nil{
            guard let url=action.request.url else{decisionHandler(.cancel);return}
            let local=name=="DeepSeek" && url.scheme=="http" && url.host=="127.0.0.1" && localPort != nil && url.port==localPort
            if !local && url.scheme != "https" && url.absoluteString != "about:blank" {decisionHandler(.cancel);return}
        }
        decisionHandler(.allow)
    }
    func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for action:WKNavigationAction,windowFeatures:WKWindowFeatures)->WKWebView?{
        if action.targetFrame==nil,let u=action.request.url,u.scheme=="https" || (u.host=="127.0.0.1" && u.port==localPort) {webView.load(action.request)}
        return nil
    }
    func webView(_ webView:WKWebView,runOpenPanelWith parameters:WKOpenPanelParameters,initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping ([URL]?)->Void){
        guard let w=webView.window,w.attachedSheet==nil else{completionHandler(nil);return}
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=parameters.allowsMultipleSelection
        panel.canChooseDirectories=parameters.allowsDirectories
        panel.beginSheetModal(for:w){r in completionHandler(r == .OK ? panel.urls:nil)}
    }
}

struct HostedSession:NSViewRepresentable {
    let session:HarnessSession
    let generation:Int
    func makeNSView(context:Context)->Mount{Mount()}
    func updateNSView(_ host:Mount,context:Context){
        host.session=session
        host.attach(session.view)
    }
    final class Mount:NSView{
        weak var hosted:NSView?
        weak var session:HarnessSession?
        func attach(_ v:NSView?){
            guard hosted !== v || v?.superview !== self else{return}
            if hosted?.superview===self {hosted?.removeFromSuperview()}
            hosted=v
            if let v{
                v.removeFromSuperview()
                v.autoresizingMask=[.width,.height]
                if bounds.width>80 && bounds.height>50 {v.frame=bounds}
                addSubview(v);needsLayout=true
            }
        }
        override func layout(){
            super.layout()
            if let v=hosted,v.superview===self,bounds.width>80,bounds.height>50 {
                if v.frame != bounds {v.frame=bounds}
                session?.fitType(width:bounds.width)
            }
        }
    }
}
