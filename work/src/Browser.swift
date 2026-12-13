import AppKit
import WebKit
import SwiftUI

/// This is Trio's own WebKit view. It never attaches to the ChatGPT app,
/// imports its cookies, or exposes a bridge from a website to the local tools.
enum WebAddress {
    static func safe(_ url:URL)->Bool{
        guard let scheme=url.scheme?.lowercased(),["https","http"].contains(scheme),
              let host=url.host,!host.isEmpty,url.user==nil,url.password==nil else{return false}
        return true
    }
    static func resolve(_ raw:String)->URL?{
        let s=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !s.isEmpty,s.count<=8000,!s.hasPrefix("/"),!s.hasPrefix("~") else{return nil}
        let lower=s.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://"){
            guard let url=URL(string:s),safe(url) else{return nil};return url
        }
        if lower.contains("://") || lower.hasPrefix("javascript:") || lower.hasPrefix("file:") || lower.hasPrefix("data:") || lower.hasPrefix("about:") {return nil}
        let local=["localhost","127.0.0.1","[::1]"].contains {ip in lower==ip || lower.hasPrefix(ip+":") || lower.hasPrefix(ip+"/")}
        if !s.contains(where:\.isWhitespace),local || s.contains(".") {
            if let url=URL(string:(local ? "http://":"https://")+s),safe(url){return url}
        }
        if s.range(of:"^[a-zA-Z][a-zA-Z0-9+.-]*:",options:.regularExpression) != nil || s.contains("://"){return nil}
        var components=URLComponents(string:"https://www.google.com/search")!
        components.queryItems=[URLQueryItem(name:"q",value:s)]
        return components.url
    }
    static func reference(_ url:URL)->String? {
        guard safe(url),var c=URLComponents(url:url,resolvingAgainstBaseURL:false) else{return nil}
        c.query=nil;c.fragment=nil;c.user=nil;c.password=nil
        return c.url?.absoluteString
    }
}

final class PageTab:NSObject,ObservableObject,Identifiable,WKNavigationDelegate,WKUIDelegate{
    let id=UUID()
    let web:WKWebView
    weak var owner:BrowserShelf?
    @Published var title="New tab"
    @Published var address=""
    @Published var issue=""
    @Published var loading=false
    @Published var progress=0.0
    @Published var back=false
    @Published var forward=false
    @Published var isBlank=true
    private var observations=[NSKeyValueObservation]()
    private var syncPending=false
    private(set) var revision=UUID()
    init(config:WKWebViewConfiguration=WKWebViewConfiguration()){
        web=WKWebView(frame:.zero,configuration:config)
        super.init()
        web.uiDelegate=self;web.navigationDelegate=self
        web.allowsBackForwardNavigationGestures=true
        web.allowsMagnification=true
        func observe<T>(_ path:KeyPath<WKWebView,T>){
            observations.append(web.observe(path,options:[.new]){[weak self] _,_ in
                guard let self,!self.syncPending else{return}
                self.syncPending=true
                DispatchQueue.main.async{[weak self] in self?.syncPending=false;self?.sync()}
            })
        }
        observe(\.title);observe(\.url);observe(\.estimatedProgress);observe(\.canGoForward);observe(\.canGoBack);observe(\.isLoading)
    }
    func sync(){
        let label=(web.title ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        let next=label.isEmpty ? (web.url?.host ?? "New tab"):String(label.prefix(150))
        if title != next {title=next}
        if let url=web.url,(WebAddress.safe(url) || url.absoluteString=="about:blank"),address != url.absoluteString{address=url.absoluteString}
        if loading != web.isLoading{loading=web.isLoading}
        if back != web.canGoBack{back=web.canGoBack}
        if forward != web.canGoForward{forward=web.canGoForward}
        if abs(progress-web.estimatedProgress)>0.01 {progress=web.estimatedProgress}
    }
    func navigate(_ url:URL){
        guard WebAddress.safe(url) else{issue="Enter a web address or a search.";return}
        issue="";address=url.absoluteString;isBlank=false;revision=UUID()
        web.load(URLRequest(url:url))
    }
    func close(){
        observations=[];web.stopLoading();web.uiDelegate=nil;web.navigationDelegate=nil
    }
    func webView(_ view:WKWebView,didStartProvisionalNavigation nav:WKNavigation!){
        issue="";revision=UUID();isBlank=false;sync()
    }
    func webView(_ view:WKWebView,didFinish nav:WKNavigation!){sync()}
    func webView(_ view:WKWebView,didFailProvisionalNavigation nav:WKNavigation!,withError error:Error){
        if (error as NSError).code != NSURLErrorCancelled {issue=error.localizedDescription};sync()
    }
    func webView(_ view:WKWebView,didFail nav:WKNavigation!,withError error:Error){self.webView(view,didFailProvisionalNavigation:nav,withError:error)}
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){issue="Web page paused. Reload to reconnect."}
    func webView(_ view:WKWebView,decidePolicyFor nav:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        if nav.targetFrame?.isMainFrame != false{
            guard let u=nav.request.url,WebAddress.safe(u) || u.absoluteString=="about:blank" else{
                issue="This link needs another app. Trio keeps browser tabs in this window."
                decisionHandler(.cancel);return
            }
        }
        decisionHandler(.allow)
    }
    func webView(_ view:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for action:WKNavigationAction,windowFeatures:WKWindowFeatures)->WKWebView?{
        guard action.targetFrame==nil,let url=action.request.url,WebAddress.safe(url) || url.absoluteString=="about:blank" else{return nil}
        return owner?.newTab(config:configuration)?.web
    }
    func webViewDidClose(_ webView:WKWebView){owner?.close(self)}
    func webView(_ view:WKWebView,runOpenPanelWith parameters:WKOpenPanelParameters,initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping ([URL]?)->Void){
        guard let w=view.window,w.attachedSheet==nil else{completionHandler(nil);return}
        let picker=NSOpenPanel();picker.allowsMultipleSelection=parameters.allowsMultipleSelection
        picker.canChooseDirectories=parameters.allowsDirectories
        picker.message="Choose files to share with "+(frame.securityOrigin.host)
        picker.beginSheetModal(for:w){answer in completionHandler(answer == .OK ? picker.urls:nil)}
    }
    enum ShareKind {case selection,text,link,image}
    func attach(_ kind:ShareKind,to d:Desk){
        guard !d.running,d.attachments.count<12,!loading,let url=web.url,
              let reference=WebAddress.reference(url),!isBlank else{issue="Wait for the page to finish loading before attaching it.";return}
        let context=d.contextID,request=revision
        let origin=url.host ?? "Page"
        let label=String((title.hasPrefix("http://") || title.hasPrefix("https://") ? origin:title).prefix(80))
        let finish:(Attachment?)->Void={ [weak self,weak d] item in
            guard let self,let d,d.contextID==context,d.root==self.owner?.currentRoot,self.owner?.visible==true,
                self.owner?.active===self,self.revision==request,self.web.url==url,!d.running else{return}
            guard let item else{self.issue=kind == .selection ? "Select text on the page first.":"Couldn’t read this page. Try attaching a screenshot.";return}
            d.append(item);self.issue="";d.focusComposer()
        }
        if kind == .image{
            let config=WKSnapshotConfiguration();config.rect=web.bounds
            web.takeSnapshot(with:config){image,_ in
                guard let image,let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else{finish(nil);return}
                finish(.image(cg,name:"Page · "+origin))
            }
            return
        }
        func record(_ content:String,_ hint:String){
            let extra=content.isEmpty ? "":"\n\n"+String(content.prefix(15000))
            finish(Attachment(name:label,kind:"page",detail:hint,excerpt:"Source · "+reference+extra))
        }
        if kind == .link {record("","Page link");return}
        // Only an explicit attach action reads page text. The isolated world
        // cannot invoke page-defined code. Do not read form values or cookies.
        let script=kind == .selection ? "String(window.getSelection() || '').slice(0,15000)" : "(document.body?.innerText || '').slice(0,15000)"
        web.evaluateJavaScript(script,in:nil,in:.defaultClient){result in
            guard case .success(let text)=result,let s=text as? String,!s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{finish(nil);return}
            record(s,kind == .selection ? "Selected text":"Page text")
        }
    }
}

final class BrowserShelf:ObservableObject {
    static let shared=BrowserShelf()
    @Published var pages=[PageTab]()
    @Published var selected:UUID?
    @Published var visible=false
    @Published var focusID=0
    var currentRoot:String {SessionRack.shared.root(QuickController.shared.mainDesk?.paneRoot ?? "")}
    var active:PageTab?{pages.first{$0.id==selected}}
    @discardableResult func newTab(config:WKWebViewConfiguration?=nil)->PageTab?{
        guard pages.count<12 else{active?.issue="Close a tab before opening another.";return nil}
        let configuration=config ?? WKWebViewConfiguration()
        if config==nil{
            configuration.websiteDataStore=WKWebsiteDataStore(forIdentifier:UUID(uuidString:"000AF1D3-7B1B-4F9D-BC07-D2DA2107055A")!)
            configuration.preferences.javaScriptCanOpenWindowsAutomatically=false
        }
        let tab=PageTab(config:configuration)
        tab.owner=self;pages.append(tab);selected=tab.id;focusID+=1
        return tab
    }
    func close(_ tab:PageTab){
        guard let i=pages.firstIndex(where:{$0===tab}) else{return}
        tab.close();pages.remove(at:i)
        if pages.isEmpty {
            selected=nil;visible=false
            DispatchQueue.main.async { [weak self] in
                guard self?.visible==false,let main=QuickController.shared.mainDesk,
                    main.native,!main.desktopLayout,Original.shared.name==nil,Stage.shared.arrangement.selected==["Codex"],
                    SessionRack.shared.preferred("Codex") == .chat else{return}
                PaneHub.shared.focusActive(main)
            }
        }
        else if selected==tab.id{selected=pages[min(i,pages.count-1)].id}
    }
    func open(_ d:Desk,url:URL?=nil){
        Original.shared.leave()
        d.desktopLayout=false;d.native=true;d.google=false
        if Stage.shared.arrangement.selected != ["Codex"] {Stage.shared.single("Codex")}
        SessionRack.shared.use(.chat,for:"Codex");PaneHub.shared.focus("Codex")
        visible=true
        if let url {newTab()?.navigate(url)}
        else if active==nil{newTab()}else{focusID+=1}
    }
    func showing(_ d:Desk)->Bool{
        visible && d.native && !d.desktopLayout && Original.shared.name==nil &&
            Stage.shared.arrangement.selected==["Codex"] && SessionRack.shared.preferred("Codex") == .chat
    }
    func attachSelection(_ main:Desk){
        guard showing(main),let tab=active else{return}
        tab.attach(.selection,to:PaneHub.shared.get("Codex",main.paneRoot))
    }
    func toggle(_ d:Desk){
        if showing(d){
            visible=false;DispatchQueue.main.async{[weak self] in
                if self?.visible==false {PaneHub.shared.focusActive(d)}
            }
        }
        else{open(d)}
    }
}
struct TabLabel:View {
    @ObservedObject var tab:PageTab
    @ObservedObject var shelf:BrowserShelf
    var body:some View{
        HStack(spacing:1){
            Button{shelf.selected=tab.id}label:{
                HStack(spacing:5){
                    Image(systemName:tab.loading ? "ellipsis.circle":"globe").font(.caption)
                    Text(verbatim:tab.title).font(.system(size:11.5,weight:.medium)).lineLimit(1).frame(maxWidth:122)
                }
            }.buttonStyle(HoverButton(pad:5)).help(tab.title)
            Button{shelf.close(tab)}label:{Image(systemName:"xmark").font(.system(size:10)).frame(width:15,height:16)}
                .buttonStyle(HoverButton(pad:2)).accessibilityLabel("Close "+tab.title)
        }.padding(.horizontal,4).frame(height:28).background(shelf.selected==tab.id ? Palette.raised:Color.clear,in:RoundedRectangle(cornerRadius:7))
    }
}
struct BrowserPanel:View {
    @ObservedObject var shelf=BrowserShelf.shared
    @ObservedObject var d:Desk
    @ObservedObject var main:Desk
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:3){
                ScrollViewReader{proxy in
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack(spacing:3){
                            ForEach(shelf.pages){p in TabLabel(tab:p,shelf:shelf).id(p.id)}
                        }
                    }.onChange(of:shelf.selected){_,id in if let id{proxy.scrollTo(id,anchor:.trailing)}}
                }
                ToolButton("plus","New tab"){shelf.newTab()}
                ToolButton("xmark","Hide browser"){shelf.visible=false;d.focusComposer()}
            }.padding(.horizontal,7).frame(height:42).background(Palette.subtle)
            Line()
            if let tab=shelf.active {PageBody(tab:tab,shelf:shelf,d:d,main:main).id(tab.id)}
        }.background(Palette.surface).clipShape(RoundedRectangle(cornerRadius:14))
        .overlay(RoundedRectangle(cornerRadius:14).stroke(Palette.rule).allowsHitTesting(false))
    }
}
struct PageBody:View {
    @ObservedObject var tab:PageTab
    @ObservedObject var shelf:BrowserShelf
    @ObservedObject var d:Desk
    @ObservedObject var main:Desk
    @State private var address=""
    @FocusState private var editing:Bool
    private func go(){
        guard let dest=WebAddress.resolve(address) else{tab.issue="Enter a web address or a search.";return}
        editing=false;tab.navigate(dest)
    }
    private var navigation:some View{
        HStack(spacing:1){
            ToolButton("chevron.left","Back"){tab.web.goBack()}.disabled(!tab.back)
            ToolButton("chevron.right","Forward"){tab.web.goForward()}.disabled(!tab.forward)
            ToolButton(tab.loading ? "xmark":"arrow.clockwise",tab.loading ? "Stop loading":"Reload"){
                if tab.loading{tab.web.stopLoading()}else if tab.web.url==nil{go()}else{tab.web.reload()}
            }.disabled(tab.isBlank)
            TextField("Search Google or enter an address",text:$address).textFieldStyle(.plain).focused($editing)
                .font(.system(size:12.5)).padding(.horizontal,9).frame(height:29)
                .background(Palette.subtle,in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(editing ? Palette.accent.opacity(0.6):Palette.rule))
                .onSubmit{go()}.accessibilityLabel("Search or address")
            Menu{
                Button("Selected text    ⇧⌘A"){tab.attach(.selection,to:d)}
                Button("Page text"){tab.attach(.text,to:d)}
                Button("Page link"){tab.attach(.link,to:d)}
                Button("Screenshot of this tab"){tab.attach(.image,to:d)}
            }label:{Image(systemName:"paperclip").font(.system(size:14)).frame(width:24)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Attach page to Codex").help("Attach this page to your draft").disabled(tab.isBlank || tab.loading || d.running || d.attachments.count>=12)
            Menu{
                Button("ChatGPT on the web"){tab.navigate(URL(string:"https://chatgpt.com/")!)}
                Button("Full Codex · ChatGPT browser"){Original.shared.enter("Codex",in:main,browser:true)}
                Button("Copy link without query or fragment"){
                    if let url=tab.web.url,let ref=WebAddress.reference(url) {
                        NSPasteboard.general.clearContents();NSPasteboard.general.setString(ref,forType:.string)
                    }
                }.disabled(tab.isBlank || tab.loading)
                Divider()
                Button("Zoom in"){tab.web.pageZoom=min(2.5,tab.web.pageZoom+0.1)}
                Button("Zoom out"){tab.web.pageZoom=max(0.5,tab.web.pageZoom-0.1)}
                Button("Actual size"){tab.web.pageZoom=1}
            }label:{Image(systemName:"ellipsis.circle").font(.system(size:14)).frame(width:21)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Browser options")
        }.padding(.horizontal,5).frame(height:42)
    }
    var body:some View {
        VStack(spacing:0){
            navigation
            if tab.loading {ProgressView(value:tab.progress).progressViewStyle(.linear).frame(height:2).tint(Palette.mint)}
            else{Line()}
            if !tab.issue.isEmpty{
                HStack{Text(tab.issue).font(.callout).lineLimit(4);Spacer();ToolButton("xmark","Dismiss browser notice"){tab.issue=""}}
                    .foregroundStyle(Palette.amber).padding(.horizontal,10)
            }
            if tab.isBlank{
                VStack(spacing:11){
                    Image(systemName:"globe").font(.system(size:32,weight:.light)).foregroundStyle(Palette.mint)
                    Text("Browse alongside Codex").font(.system(size:18,weight:.semibold)).multilineTextAlignment(.center)
                    Text("Use the paperclip above to attach a page, selected text or a screenshot. Review it in your draft before sending.")
                        .font(.callout).foregroundStyle(Palette.secondary).lineSpacing(2).multilineTextAlignment(.center).frame(maxWidth:305)
                    Button("Open ChatGPT on the web"){tab.navigate(URL(string:"https://chatgpt.com/")!)}.controlSize(.large)
                    Button("Use the desktop browser in Full Codex"){Original.shared.enter("Codex",in:main,browser:true)}.buttonStyle(.link).font(.callout)
                }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.canvas)
            }else{PageHost(tab:tab).frame(maxWidth:.infinity,maxHeight:.infinity)}
        }
        .onAppear{address=tab.address;if tab.isBlank{DispatchQueue.main.async{editing=true}}}
        .onChange(of:tab.address){_,value in if !editing{address=value}}
        .onChange(of:shelf.focusID){_,_ in editing=true}
        .onChange(of:editing){_,yes in if !yes && !tab.address.isEmpty {address=tab.address}}
    }
}
struct PageHost:NSViewRepresentable {
    let tab:PageTab
    func makeNSView(context:Context)->HostedSession.Mount{HostedSession.Mount()}
    func updateNSView(_ mount:HostedSession.Mount,context:Context){mount.attach(tab.web)}
}
