import SwiftUI

struct GeminiChoice:Decodable,Identifiable,Equatable {
    let id,label:String
    var short:String {
        label.replacingOccurrences(of:"Gemini ",with:"")
            .replacingOccurrences(of:" (",with:" · ").replacingOccurrences(of:")",with:"")
            .replacingOccurrences(of:"XHigh",with:"Extra")
    }
}

final class GeminiBank:ObservableObject {
    struct Reply:Decodable { let models:[GeminiChoice] }
    static let shared=GeminiBank()
    @Published private(set) var entries:[GeminiChoice]=[]
    @Published private(set) var loading=false
    @Published private(set) var failure=""
    private var fetched=Date.distantPast
    func lookup(_ slug:String)->GeminiChoice?{entries.first{$0.id==slug}}
    func refresh(force:Bool=false) {
        guard !loading,force || Date().timeIntervalSince(fetched)>300 else{return}
        loading=true;failure="";fetched=Date()
        LocalIndex.read(["action":"gemini"],Reply.self){[weak self] result in
            guard let self else{return}
            self.loading=false
            switch result {
            case .success(let reply): self.entries=reply.models
            case .failure(let err): self.failure=err.localizedDescription
            }
        }
    }
    var current:Bool {!entries.isEmpty && failure.isEmpty && !loading}
}
enum InventoryModel:String,CaseIterable,Identifiable {
    case flash="deepseek-flash",pro="deepseek-v4-pro"
    var id:String {rawValue}
    var label:String {self == .flash ? "Flash":"V4 Pro"}
    var detail:String {self == .flash ? "Default · recommended for sorting":"Optional · may cost more"}
}
extension Desk {
    var usesInventory:Bool {mode=="Team" && ["Serious","All Out"].contains(profile=="Auto" ? autoCeiling:profile)}
    func pickGemini(_ id:String,bank:GeminiBank = .shared){
        guard !running,mode=="Team",id.isEmpty || bank.lookup(id) != nil else{return}
        geminiModel=id
        if selected==nil {UserDefaults.standard.set(id,forKey:"teamGemini.model")}
        warning=""
    }
    func pickInventory(_ model:InventoryModel){
        guard !running,mode=="Team" else{return}
        inventoryModel=model
        if selected==nil {UserDefaults.standard.set(model.rawValue,forKey:"teamDeepSeek.model")}
        warning=""
    }
    func selectedLabel(_ who:String)->String?{
        guard mode=="Team" else{return nil}
        switch who{
        case "Antigravity":return geminiModel.isEmpty ? nil:GeminiBank.shared.lookup(geminiModel)?.label ?? geminiModel
        case "Codex":return !chosenModel.isEmpty ? chosenModel:(currentModel.isEmpty ? nil:currentModel)
        case "DeepSeek":return inventoryModel.label
        default:return nil
        }
    }
}

struct ModelMenuStyle:ViewModifier {
    let team:Bool
    @ViewBuilder func body(content:Content)->some View{
        if team{
            content.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }else{
            content.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }
}

struct TeamModelLabel:View {
    let provider:String
    let caption:String
    var missing=false
    var standby=false
    var color:Color {missing ? Palette.amber:Palette.ink(provider)}
    var body:some View {
        HStack(spacing:5) {
            AppMark(name:provider,size:20)
            Text(provider+"  ·  "+caption+(standby ? "  ·  Idle":""))
                .font(.system(size:11.5,weight:.semibold)).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.87)
            if missing {Image(systemName:"exclamationmark.triangle").font(.system(size:10)).accessibilityHidden(true)}
            Image(systemName:"chevron.down").font(.system(size:8,weight:.semibold)).accessibilityHidden(true)
        }.foregroundStyle(color).padding(.horizontal,8).frame(height:30)
            .background(color.opacity(0.075),in:RoundedRectangle(cornerRadius:9))
            .contentShape(Rectangle())
    }
}
struct TeamModelBar:View {
    @ObservedObject var d:Desk
    @ObservedObject var bank=GeminiBank.shared
    var choice:GeminiChoice? { bank.lookup(d.geminiModel) }
    var missing:Bool { !d.geminiModel.isEmpty && bank.current && choice==nil }
    var gemini:String {
        if d.geminiModel.isEmpty {return "Default"}
        return choice?.short ?? d.geminiModel.replacingOccurrences(of:"gemini-",with:"")
    }
    var inventoryHint:String{
        if !d.usesInventory{return "Idle in this workflow. Choose a model for Serious or All Out. DeepSeek only sorts filenames."}
        return (d.profile=="Auto" ? "Only if Auto chooses Serious or All Out. ":"")+"DeepSeek only sorts filenames. It cannot plan, edit or review."
    }
    var body:some View {
        HStack(spacing:7) {
            ModelChooser(d:d,compact:true,teamLabel:true)
            Menu {
                Text("Antigravity · Planning and review")
                Button{d.pickGemini("")}label:{Label("Antigravity default",systemImage:d.geminiModel.isEmpty ? "checkmark":"gearshape")}
                if !bank.entries.isEmpty {
                    Divider()
                    ForEach(bank.entries){ option in
                        Button{d.pickGemini(option.id)}label:{
                            if d.geminiModel==option.id {Label(option.label,systemImage:"checkmark")}
                            else {Text(option.label)}
                        }.help(option.id)
                    }
                }
                Divider()
                if missing {Text("This choice is unavailable. Select another model.")}
                if !bank.failure.isEmpty {Text(bank.failure)}
                Button(bank.loading ? "Refreshing…":"Refresh Gemini models"){bank.refresh(force:true)}.disabled(bank.loading)
            }label:{
                TeamModelLabel(provider:"Gemini",caption:gemini,missing:missing || !bank.failure.isEmpty)
            }.modifier(ModelMenuStyle(team:true))
                .accessibilityLabel("Gemini model, "+(choice?.label ?? gemini))
                .help("Antigravity uses this choice for difficulty assessment, planning and every review. "+(choice?.label ?? gemini))
            Menu {
                Text("DeepSeek · Filename inventory only")
                ForEach(InventoryModel.allCases){ model in
                    Button{d.pickInventory(model)}label:{
                        Label(model.label+"  ·  "+model.detail,systemImage:model==d.inventoryModel ? "checkmark":"list.bullet")
                    }.help(model.rawValue)
                }
                Divider()
                Text(d.usesInventory ? "Available in Serious and All Out":"Idle for this workflow")
                Text("No planning, editing or review")
            }label:{
                TeamModelLabel(provider:"DeepSeek",caption:d.inventoryModel.label,standby:!d.usesInventory)
            }.modifier(ModelMenuStyle(team:true))
                .accessibilityLabel("DeepSeek model, "+d.inventoryModel.label+(d.usesInventory ? ", inventory only":", idle"))
                .help(inventoryHint)
            Spacer(minLength:0)
        }.disabled(d.running).onAppear{bank.refresh()}
    }
}
