import Foundation
import AppKit
import SwiftUI

/// The helper returns restricted, typed data. Model refreshes do not create
/// sessions. A transcript is requested only after a user selects one row.
enum LocalIndex {
    struct ErrorInfo:Decodable { var error:String }
    static func read<T:Decodable>(_ request:[String:String],_ type:T.Type,reply:@escaping (Result<T,Error>)->Void) {
        DispatchQueue.global(qos:.userInitiated).async {
            let result:Result<T,Error>=Result {
                guard let path=Bundle.main.path(forResource:"library",ofType:"py") else{throw Failure("The Codex library helper is missing.")}
                let p=Process(),input=Pipe(),output=Pipe()
                p.executableURL=pythonURL
                p.arguments=["-I","-B","-u",path]
                p.currentDirectoryURL=URL(fileURLWithPath:"/")
                p.standardOutput=output;p.standardInput=input;p.standardError=FileHandle.nullDevice
                let data=try JSONEncoder().encode(request)+Data([10])
                try p.run()
                try? input.fileHandleForWriting.write(contentsOf:data)
                try? input.fileHandleForWriting.close()
                let payload=output.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if let error=try? JSONDecoder().decode(ErrorInfo.self,from:payload){throw Failure(error.error)}
                guard p.terminationStatus==0,let value=try? JSONDecoder().decode(T.self,from:payload) else{
                    throw Failure("Codex returned an unreadable response. Check the installed app and refresh.")
                }
                return value
            }
            DispatchQueue.main.async {reply(result)}
        }
    }
}
struct CodexOption:Identifiable,Decodable {
    let id,label:String
    let levels:[String]
    let effort:String
    let primary:Bool
    var summary:String?
    var images:Bool?
    var short:String{label.replacingOccurrences(of:"-Astra",with:" Astra").replacingOccurrences(of:"-Sol",with:" Sol").replacingOccurrences(of:"-Luna",with:" Luna")}
}
struct OptionsReply:Decodable {let models:[CodexOption];let defaultModel,defaultEffort:String}
final class ModelBank:ObservableObject {
    static let shared=ModelBank()
    @Published var choices:OptionsReply?
    @Published var loading=false
    @Published var failure=""
    private var fetched=Date.distantPast
    func refresh(force:Bool=false) {
        guard !loading,force || Date().timeIntervalSince(fetched)>300 else{return}
        loading=true;failure="";fetched=Date()
        LocalIndex.read(["action":"models"],OptionsReply.self){[weak self] reply in
            guard let self else{return}
            self.loading=false
            switch reply {
            case .success(let snapshot): self.choices=snapshot
            case .failure(let error): self.failure=error.localizedDescription
            }
        }
    }
    func selected(_ id:String)->CodexOption? {
        guard let choices else{return nil}
        return choices.models.first{$0.id==(id.isEmpty ? choices.defaultModel:id)}
    }
    static func effortTitle(_ level:String)->String{
        switch level{
        case "xhigh":return "Extra high"
        case "":return "Default"
        default:return level.capitalized
        }
    }
}
extension Desk {
    var usesCodex:Bool { mode=="Codex" || mode=="Team" }
    func pickModel(_ value:String,effort:String="",automatic:Bool=false){
        guard !running,usesCodex else{return}
        chosenModel=value;chosenEffort=effort;automaticModel=automatic
        if selected==nil {
            // Each surface has an independent preference for future chats.
            UserDefaults.standard.set(automatic,forKey:preferenceKey+".matchModel")
            UserDefaults.standard.set(value,forKey:preferenceKey+".model")
            UserDefaults.standard.set(effort,forKey:preferenceKey+".effort")
        }
        warning=""
    }
    var preferenceKey:String {quick ? "quickCodex":(isPane ? "paneCodex":"teamCodex")}
    func loadPreferences(){
        if !quick && !isPane {
            geminiModel=UserDefaults.standard.string(forKey:"teamGemini.model") ?? ""
            inventoryModel=InventoryModel(rawValue:UserDefaults.standard.string(forKey:"teamDeepSeek.model") ?? "") ?? .flash
        }
        chosenModel=UserDefaults.standard.string(forKey:preferenceKey+".model") ?? ""
        chosenEffort=UserDefaults.standard.string(forKey:preferenceKey+".effort") ?? ""
        automaticModel=UserDefaults.standard.object(forKey:preferenceKey+".matchModel") as? Bool ?? chosenModel.isEmpty
    }
}
struct ModelChooser:View {
    @ObservedObject var d:Desk
    @ObservedObject var bank=ModelBank.shared
    var compact=false
    var tiny=false
    var minimum=false
    var teamLabel=false
    var entry:CodexOption? {bank.selected(d.chosenModel)}
    var caption:String {if d.adaptiveModel{return "Auto model"};return entry?.short ?? (!d.chosenModel.isEmpty ? d.chosenModel:bank.loading ? "Models…":"Model")}
    var level:String {
        if !d.chosenEffort.isEmpty {return ModelBank.effortTitle(d.chosenEffort)}
        if d.profile=="Auto" && d.mode=="Team" {return "Adaptive"}
        let value=entry?.id==bank.choices?.defaultModel ? bank.choices?.defaultEffort:entry?.effort
        return ModelBank.effortTitle(value ?? "")
    }
    var body:some View {
        Menu{
            Text("Codex model")
            if d.mode=="Team" && d.profile=="Auto" {
                Button{d.pickModel("",automatic:true)}label:{
                    Label("Match model to task",systemImage:d.adaptiveModel ? "checkmark":"wand.and.stars")
                }
            }
            Button{d.pickModel("")}label:{
                Label("Codex default"+(bank.choices.map{" · "+$0.defaultModel} ?? ""),systemImage:d.chosenModel.isEmpty && !d.adaptiveModel ? "checkmark":"gearshape")
            }
            if let snapshot=bank.choices{
                Divider()
                ForEach(snapshot.models){m in
                    Button{d.pickModel(m.id)}label:{
                        if d.chosenModel==m.id {Label(m.short,systemImage:"checkmark")}else{Text(m.short)}
                    }.help(m.summary ?? m.id)
                }
                if let entry,!entry.levels.isEmpty{
                    Divider()
                    Menu("Reasoning · "+level){
                        Button{d.pickModel(d.chosenModel,effort:"",automatic:d.automaticModel)}label:{
                            Label(d.mode=="Team" && d.profile=="Auto" ? "Adapt to difficulty":"Use default",systemImage:d.chosenEffort.isEmpty ? "checkmark":"slider.horizontal.3")
                        }
                        ForEach(entry.levels,id:\.self){tier in
                            Button{d.pickModel(entry.id,effort:tier)}label:{
                                if d.chosenEffort==tier {Label(ModelBank.effortTitle(tier),systemImage:"checkmark")}else{Text(ModelBank.effortTitle(tier))}
                            }
                        }
                    }
                }
            }
            Divider()
            if !d.currentModel.isEmpty {Text((d.mode=="Team" ? "Last selected · ":"Last response · ")+d.currentModel)}
            if !bank.failure.isEmpty{Text(bank.failure)}
            Button(bank.loading ? "Refreshing…":"Refresh models"){bank.refresh(force:true)}.disabled(bank.loading)
        }label:{
            if teamLabel {
                TeamModelLabel(provider:"Codex",caption:d.adaptiveModel ? "Auto":caption,missing:!d.chosenModel.isEmpty && entry==nil)
            } else {
            HStack(spacing:4){
                if tiny {
                    let name=caption.replacingOccurrences(of:"GPT-",with:"")
                    Text(minimum || name.count>13 ? "Model":name).lineLimit(1).font(.system(size:11,weight:.medium))
                }
                else{
                    Text(caption).font(.system(size:11.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.87)
                    if !compact {Text("· "+level).font(.system(size:11)).foregroundStyle(Palette.secondary).lineLimit(1)}
                }
                Image(systemName:"chevron.down").font(.system(size:9,weight:.medium))
            }.foregroundStyle(d.chosenModel.isEmpty || entry != nil ? Palette.ink("Codex"):Palette.amber)
                .padding(.vertical,4).contentShape(Rectangle())
            }
        }.modifier(ModelMenuStyle(team:teamLabel)).disabled(d.running)
            .accessibilityLabel("Codex model, "+caption+", "+level)
            .help(d.adaptiveModel ? "Trio picks a model for the task. Choose a specific Codex model to keep it fixed.":"Choose a Codex model and reasoning level for this chat. Current choice · "+caption+" · "+level)
            .onAppear{bank.refresh()}
    }
}
