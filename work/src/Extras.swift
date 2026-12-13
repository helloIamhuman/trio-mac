import SwiftUI
import WebKit
let groups:[(String,[(String,String)])]=[
 ("Assistants & research",[("Gemini","gemini.google.com/app"),("Gemini Tasks","gemini.google.com/scheduled"),("Gemini Notebook / NotebookLM","notebooklm.google.com/"),("Search AI Mode","www.google.com/search?udm=50"),("Earth","earth.google.com/web/")]),
 ("Build",[("AI Studio","aistudio.google.com/"),("Colab","colab.research.google.com/"),("Antigravity","antigravity.google/"),("Developer Program","developers.google.com/program"),("Android Studio · setup","developer.android.com/studio/gemini/get-started")]),
 ("Create",[("Flow","flow.google.com/"),("Flow Music","www.flowmusic.app/"),("Playground","playground.google/"),("Photos","photos.google.com/"),("Dreambeans · US guide","support.google.com/googleone/answer/14534406")]),
 ("Workspace",[("Gmail","mail.google.com/"),("Docs","docs.google.com/"),("Sheets","sheets.google.com/"),("Slides","slides.google.com/"),("Drive","drive.google.com/"),("Vids","vids.google.com/"),("Meet","meet.google.com/"),("Calendar","calendar.google.com/")]),
 ("Device features & guides",[("Gemini in Chrome","www.google.com/chrome/ai-innovations/"),("Home Premium","home.google.com/"),("Health Premium","health.google/"),("TV Create Hub & Search calling · US","support.google.com/googleone/answer/14534406")]),
 ("Usage & plan",[("Google AI credits","one.google.com/ai/credits"),("AI Studio usage","aistudio.google.com/usage"),("Gemini limits","support.google.com/gemini/answer/16275805"),("All plan benefits","support.google.com/googleone/answer/14534406"),("Google One","one.google.com/")])]
final class WebDesk:NSObject,ObservableObject,WKNavigationDelegate,WKUIDelegate {
    @Published var title=""
    @Published var address=""
    @Published var failure=""
    lazy var view:WKWebView={
        let v=WKWebView(frame:.zero);v.navigationDelegate=self;v.uiDelegate=self;v.allowsBackForwardNavigationGestures=true;return v
    }()
    func go(_ item:(String,String)){
        title=item.0;address="https://"+item.1;failure=""
        if let url=URL(string:address){view.load(URLRequest(url:url))}
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){address=webView.url?.absoluteString ?? address;failure=""}
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        if (error as NSError).code != NSURLErrorCancelled {failure=error.localizedDescription}
    }
    func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for action:WKNavigationAction,windowFeatures:WKWindowFeatures)->WKWebView?{
        if action.targetFrame==nil,action.request.url?.scheme=="https" {webView.load(action.request)};return nil
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        let url=action.request.url
        if action.targetFrame?.isMainFrame==true {
            guard let url=url,url.scheme=="https" || url.absoluteString=="about:blank" else{decisionHandler(.cancel);return}
            address=url.absoluteString
        }
        decisionHandler(.allow)
    }
}
struct WebPane:NSViewRepresentable{
    let web:WebDesk
    func makeNSView(context:Context)->WKWebView{web.view}
    func updateNSView(_ view:WKWebView,context:Context){}
}
struct GoogleView:View{
    @ObservedObject var d:Desk
    @ObservedObject var web:WebDesk
    @State private var query=""
    @State private var library=true
    private let accents=[Palette.iris,Palette.mint,Palette.rose,Palette.ocean,Palette.accent,Palette.amber]
    private let symbols=["sparkles","chevron.left.forwardslash.chevron.right","wand.and.stars","rectangle.grid.2x2","desktopcomputer","chart.bar"]
    private var search:String {query.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var matches:[(Int,[(String,String)])] {
        groups.indices.compactMap{i in
            let group=groups[i]
            let list=group.1.filter{item in
                search.isEmpty || group.0.localizedCaseInsensitiveContains(search) || item.0.localizedCaseInsensitiveContains(search) || item.1.localizedCaseInsensitiveContains(search)
            }
            return list.isEmpty ? nil:(i,list)
        }
    }
    private var directory:some View{
        VStack(spacing:0){
            HStack(spacing:7){
                Button{d.google=false}label:{Label("Chats",systemImage:"chevron.left")}.buttonStyle(HoverButton())
                Spacer()
                if !web.title.isEmpty{
                    Button{library=false}label:{Label("Back to "+web.title,systemImage:"globe").lineLimit(1)}.buttonStyle(HoverButton())
                }
                ToolButton("rectangle.on.rectangle","Quick Codex"){QuickController.shared.toggle()}
            }.padding(.horizontal,15).frame(height:52)
            Line()
            ScrollView{
                VStack(alignment:.leading,spacing:17){
                    HStack(spacing:14){
                        Image(systemName:"sparkles").font(.system(size:24,weight:.medium)).foregroundStyle(Palette.iris)
                            .frame(width:46,height:46).background(Palette.iris.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
                        VStack(alignment:.leading,spacing:3){
                            Text("Google AI Pro").font(.system(size:24,weight:.semibold,design:.rounded))
                            Text("Apps, account limits and feature guides").font(.callout).foregroundStyle(Palette.secondary)
                        }
                        Spacer()
                        HStack(spacing:7){
                            Image(systemName:"magnifyingglass").foregroundStyle(Palette.muted)
                            TextField("Find a tool or guide",text:$query).textFieldStyle(.plain)
                            if !query.isEmpty {Button{query=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel("Clear search")}
                        }.padding(10).frame(width:239).background(Palette.surface,in:RoundedRectangle(cornerRadius:12))
                            .overlay(RoundedRectangle(cornerRadius:12).stroke(Palette.rule))
                    }
                    Text("Google may ask you to sign in. Access varies by account, region and device. AI Studio API billing is separate.").foregroundStyle(Palette.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
                    if matches.isEmpty{
                        Text("No matches for “"+search+"”.").font(.headline).foregroundStyle(Palette.secondary).padding(.top,40)
                        Button("Show all tools"){query=""}
                    }
                    ForEach(matches,id:\.0){i,list in
                        VStack(alignment:.leading,spacing:9){
                            HStack(spacing:7){
                                Image(systemName:symbols[i]).foregroundStyle(accents[i]).frame(width:20)
                                Text(groups[i].0).font(.system(size:14,weight:.semibold))
                            }
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:200),spacing:8)],spacing:8){
                                ForEach(list,id:\.0){item in
                                    Button{web.go(item);library=false}label:{
                                        HStack(spacing:8){
                                            Text(item.0).font(.system(size:13,weight:.medium)).lineLimit(2).multilineTextAlignment(.leading)
                                            Spacer(minLength:4)
                                            Image(systemName:"chevron.right").font(.caption2.bold()).foregroundStyle(accents[i])
                                        }.padding(.horizontal,12).frame(height:46).background(accents[i].opacity(0.055),in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                                    }.buttonStyle(HoverButton(pad:0,radius:10)).help(item.1)
                                }
                            }
                        }.padding(.top,5)
                    }
                }.padding(25).frame(maxWidth:1060,alignment:.leading).frame(maxWidth:.infinity)
            }
        }
    }
    private var browser:some View{
        VStack(spacing:0){
            HStack(spacing:4){
                Button{library=true}label:{Label("Google AI Pro",systemImage:"square.grid.2x2")}.buttonStyle(HoverButton())
                Divider().frame(height:18).padding(.horizontal,6)
                ToolButton("arrow.backward","Back"){web.view.goBack()}.disabled(!web.view.canGoBack)
                ToolButton("arrow.forward","Forward"){web.view.goForward()}.disabled(!web.view.canGoForward)
                ToolButton("arrow.clockwise","Reload"){web.view.reload()}
                Text(URL(string:web.address)?.host ?? "").font(.callout).lineLimit(1).textSelection(.enabled).foregroundStyle(Palette.secondary)
                Spacer()
                Button{if let u=URL(string:web.address),u.scheme=="https"{NSWorkspace.shared.open(u)}}label:{
                    Label("Open in browser",systemImage:"arrow.up.right")
                }.buttonStyle(HoverButton())
                ToolButton("rectangle.on.rectangle","Quick Codex"){QuickController.shared.toggle()}
            }.padding(.horizontal,13).frame(height:51)
            Line()
            Text(web.failure.isEmpty ? "Use Open in browser if Google requires a different browser to sign in." : web.failure).font(.caption).foregroundStyle(Palette.secondary).padding(6)
            WebPane(web:web)
        }
    }
    var body:some View{
        Group{
            if library || web.title.isEmpty {directory}
            else {browser}
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.canvas)
        .onAppear{library=web.title.isEmpty}
    }
}
