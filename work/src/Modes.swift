import SwiftUI

let profiles=["Efficiency","Auto","Balanced","Serious","All Out"]
let caps=["Efficiency":3,"Balanced":5,"Serious":9,"All Out":13]
let symbols=["Auto":"wand.and.stars","Efficiency":"bolt.fill","Balanced":"scale.3d","Serious":"shield.lefthalf.filled","All Out":"flame.fill"]
let explanations=[
    "Efficiency":"For a small, focused change. Antigravity plans and reviews. Codex implements and tests in one pass.",
    "Auto":"Antigravity judges difficulty while planning. Trio matches the workflow, Codex model and reasoning to the job. You can pin a model and set a call limit.",
    "Balanced":"Codex and Antigravity plan separately, then both review Codex’s implementation. No automatic repair rounds.",
    "Serious":"Adds a read-only file inventory from DeepSeek. If a reviewer finds a fix, Codex can repair it once and both reviewers check again.",
    "All Out":"Adds a second design check before coding, a DeepSeek inventory, and up to two repair rounds with both reviewers."
]
extension Desk {
    var resolved:String {profile}
    var autoMaximum:Int {caps[autoCeiling] ?? 9}
    var maximumCalls:Int {profile=="Auto" ? autoMaximum:(caps[profile] ?? 5)}
}
struct AutoCeilingMenu:View {
    @ObservedObject var d:Desk
    var body:some View{
        Menu {
            Text("Highest workflow Auto can choose")
            ForEach(["Balanced","Serious","All Out"],id:\.self){name in
                Button {
                    d.autoCeiling=name
                    UserDefaults.standard.set(name,forKey:"autoCeiling")
                }label:{
                    Label(name+"  ·  up to "+String(caps[name] ?? 0)+" calls",systemImage:d.autoCeiling==name ? "checkmark":symbols[name]!)
                }
            }
        }label:{
            HStack(spacing:4) {
                Text("Auto · ≤\(d.autoMaximum) calls").font(.system(size:11.5,weight:.medium))
                Image(systemName:"chevron.down").font(.system(size:9,weight:.medium))
            }.foregroundStyle(Palette.secondary).padding(.vertical,5)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Limit the workflow. The AI chooses up to "+d.autoCeiling+" after you send.")
            .accessibilityLabel("Auto limit, "+d.autoCeiling+", up to "+String(d.autoMaximum)+" calls")
    }
}
@MainActor final class ModeHint:ObservableObject {
    @Published private(set) var hovering:String?
    @Published private(set) var visible:String?
    private var pending:Task<Void,Never>?
    func entered(_ profile:String){
        guard hovering != profile else{return}
        pending?.cancel()
        hovering=profile;visible=nil
        pending=Task{[weak self] in
            do{try await Task.sleep(nanoseconds:900_000_000)}catch{return}
            guard !Task.isCancelled,self?.hovering==profile else{return}
            self?.visible=profile
        }
    }
    func exited(_ profile:String){
        if hovering==profile {reset()}
    }
    func reset(){
        pending?.cancel();pending=nil
        hovering=nil;visible=nil
    }
}
struct ModeStrip:View {
    @ObservedObject var d:Desk
    @StateObject var hints=ModeHint()
    var body:some View{
        ModeControls(d:d,hints:hints)
            .onDisappear{hints.reset()}
    }
}
struct ModeControls:View {
    @ObservedObject var d:Desk
    @ObservedObject var hints:ModeHint
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        HStack(spacing:4) {
            ForEach(profiles,id:\.self){profile in
                let selected=profile==d.profile
                let color=Palette.ink(profile)
                Button {
                    if !d.running {d.profile=profile}
                } label:{
                    HStack(spacing:7) {
                        Image(systemName:symbols[profile]!).foregroundStyle(color).font(.system(size:13,weight:.semibold))
                        Text(profile).font(.system(size:12.5,weight:selected ? .semibold:.medium))
                    }.foregroundStyle(selected ? color:Palette.secondary)
                        .frame(maxWidth:.infinity).frame(height:32)
                        .background(RoundedRectangle(cornerRadius:9).fill(selected ? Palette.raised:hints.hovering==profile ? Color.primary.opacity(0.055) : Color.clear)
                            .shadow(color:.black.opacity(selected ? 0.10:0),radius:2,y:1))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityLabel(profile)
                .accessibilityValue(selected ? "Selected":"")
                .accessibilityHint(explanations[profile]!)
                .onHover{on in
                    if on {hints.entered(profile)}else{hints.exited(profile)}
                }
            }
        }.padding(4).background(Palette.subtle,in:RoundedRectangle(cornerRadius:13))
        .overlay(alignment:.top) {
            if let name=hints.visible {
                let index=profiles.firstIndex(of:name) ?? 2
                GeometryReader{proxy in
                    let w=min(318,proxy.size.width)
                    let center=(CGFloat(index)+0.5)*proxy.size.width/5
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Image(systemName:symbols[name]!)
                            Text(name).font(.headline);Spacer()
                            Text(name=="Auto" ? "3–\(d.autoMaximum) calls":"Up to \(caps[name] ?? 0) calls").font(.caption.weight(.semibold))
                        }.foregroundStyle(Palette.ink(name))
                        Text(explanations[name]!).font(.system(size:13)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                    }.padding(15).frame(width:w,alignment:.leading)
                        .background(Palette.raised,in:RoundedRectangle(cornerRadius:14))
                        .overlay(RoundedRectangle(cornerRadius:14).stroke(Palette.rule))
                        .shadow(color:.black.opacity(0.18),radius:16,y:5)
                        .offset(x:max(0,min(proxy.size.width-w,center-w/2)),y:proxy.size.height+6)
                }.allowsHitTesting(false).transition(.opacity)
            }
        }
        .opacity(d.running ? 0.65:1).animation(reduced ? nil:.easeOut(duration:0.14),value:hints.visible)
        .animation(reduced ? nil : .easeInOut(duration:0.16),value:d.profile)
    }
}
