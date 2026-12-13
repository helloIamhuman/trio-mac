import SwiftUI
import AppKit

struct Limit:Codable {
    let name:String
    let percent:Double?
    let reset:Double?
    let stamp:String
    var remainingValue:Double? {
        guard let percent,reset == nil || reset! > Date().timeIntervalSince1970 else{return nil}
        return max(0,min(100,percent))
    }
    var remaining:String {
        guard let n=remainingValue else{return "—"}
        return n>0 && n<1 ? "<1%" : String(format:"%.0f%%",n)
    }
    var next:String {
        guard let reset else{return "Reset unavailable"}
        let t=Date(timeIntervalSince1970:reset)
        if t<Date() {return "Window ended · refresh"}
        return "Resets "+t.formatted(.dateTime.month().day().hour().minute())
    }
    var checked:String {
        let f=ISO8601DateFormatter()
        f.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        guard let t=f.date(from:stamp) ?? ISO8601DateFormatter().date(from:stamp) else{return stamp}
        return t.formatted(.dateTime.month().day().hour().minute())
    }
    var shortTitle:String {
        let t=name.components(separatedBy:" · ").last ?? name
        if t=="Weekly" {return "7d"}
        if t=="5 hours" {return "5h"}
        if t=="Daily" {return "1d"}
        return t
    }
}
struct UsageGroup:Identifiable {
    var name:String
    var provider:String
    var rows:[Limit]
    var id:String{name}
    var tint:Color {Palette.ink(name)}
    var detail:String{
        let heading=provider==name ? name:provider+" · "+name
        guard !rows.isEmpty else{return heading+" · No quota reported"}
        return heading+"\n"+rows.map{$0.name+" · "+$0.remaining+" left · "+$0.next}.joined(separator:"\n")
    }
}
extension Desk {
    private static let usageCacheQueue=DispatchQueue(label:"trio.usage-cache",qos:.utility)
    var usageGroups:[UsageGroup] {
        var groups=[UsageGroup(name:"Codex",provider:"Codex",rows:limits["Codex"] ?? [])]
        let a=limits["Antigravity"] ?? []
        if a.isEmpty {
            groups.append(UsageGroup(name:"Antigravity",provider:"Antigravity",rows:[]))
        }else{
            var seen=Set<String>()
            for r in a {
                let key=r.name.components(separatedBy:" · ").first!
                if seen.insert(key).inserted {
                    groups.append(UsageGroup(name:key,provider:"Antigravity",rows:a.filter{$0.name.components(separatedBy:" · ").first==key}))
                }
            }
        }
        groups.append(UsageGroup(name:"DeepSeek",provider:"DeepSeek",rows:[]))
        return groups
    }
    var usageStale:Bool {
        Date().timeIntervalSince(lastRefresh)>300 || limits.values.joined().contains {
            guard let reset=$0.reset else{return false}
            return reset<=Date().timeIntervalSince1970 && reset>lastRefresh.timeIntervalSince1970
        }
    }
    private func scheduleUsageRefresh(){
        scheduledUsageRefresh?.cancel()
        let next=limits.values.joined().compactMap(\.reset).filter{$0>Date().timeIntervalSince1970}.min()
        let delay=min(300,max(10,(next ?? Date().timeIntervalSince1970+300)-Date().timeIntervalSince1970+2))
        let work=DispatchWorkItem{[weak self] in
            guard let self,NSApp.isActive,self.owner?.isVisible==true,self.owner?.isMiniaturized==false else{return}
            self.refresh()
        }
        scheduledUsageRefresh=work
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:work)
    }
    func refresh(afterRun:Bool=false){
        guard !loading else{if afterRun {pendingRefresh=true};return}
        scheduledUsageRefresh?.cancel()
        loading=true;lastRefresh=Date()
        let script=Bundle.main.path(forResource:"limits",ofType:"py")!
        DispatchQueue.global(qos:.utility).async {
            let proc=Process(),output=Pipe()
            proc.executableURL=pythonURL
            proc.arguments=["-I","-B",script];proc.standardOutput=output;proc.standardError=FileHandle.nullDevice
            proc.environment=ProcessInfo.processInfo.environment.merging(["PATH":"/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"]){_,b in b}
            do {
                try proc.run()
                var buf=Data()
                var seen=Set<String>()
                while true{
                    let bytes=output.fileHandleForReading.availableData
                    if bytes.isEmpty {break};buf.append(bytes)
                    while let n=buf.firstIndex(of:10){
                        let line=buf[..<n];buf.removeSubrange(...n)
                        if let r=try? JSONDecoder().decode([String:[Limit]].self,from:line){
                            seen.formUnion(r.keys)
                            DispatchQueue.main.async{
                                for (key,rows) in r {
                                    if rows.isEmpty {self.failedLimits.insert(key)}
                                    else {self.failedLimits.remove(key);self.limits[key]=rows}
                                }
                            }
                        }
                    }
                }
                proc.waitUntilExit()
                let absent=Set(["Codex","Antigravity"]).subtracting(seen)
                if !absent.isEmpty {DispatchQueue.main.async {self.failedLimits.formUnion(absent)}}
            }catch{DispatchQueue.main.async{self.failedLimits=["Codex","Antigravity"]}}
            DispatchQueue.main.async{
                self.loading=false
                let snapshot=self.limits
                Self.usageCacheQueue.async {
                    try? PrivateFile.save(snapshot,to:support.appendingPathComponent("limits.json"))
                }
                if self.pendingRefresh {self.pendingRefresh=false;self.refresh()}
                else{self.scheduleUsageRefresh()}
            }
        }
    }
}
struct UsageIcon:View {
    let group:UsageGroup
    var body:some View {
        ZStack{
            RoundedRectangle(cornerRadius:8).fill(group.tint.opacity(0.14))
            if group.name=="Claude & GPT" || group.name=="Gemini" {
                Image(systemName:group.name=="Gemini" ? "sparkle":"sun.max.fill")
                    .font(.system(size:15,weight:.semibold)).foregroundStyle(group.tint)
            }else {
                AppMark(name:group.name,size:20)
            }
        }.frame(width:26,height:26)
        .overlay(alignment:.bottomTrailing){Circle().fill(group.tint).frame(width:7,height:7).overlay(Circle().stroke(Palette.surface,lineWidth:1)).offset(x:1,y:1)}
    }
}
struct Meter:View {
    let value:Double?
    let color:Color
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View{
        GeometryReader {g in
            ZStack(alignment:.leading) {
                Capsule().fill(.primary.opacity(0.09))
                Capsule().fill(color.gradient).frame(width:g.size.width*CGFloat((value ?? 0)/100.0))
            }
        }.frame(height:4).animation(reduced ? nil:.easeOut(duration:0.26),value:value).accessibilityHidden(true)
    }
}
struct Quotas:View {
    @ObservedObject var d:Desk
    var body:some View{
        VStack(spacing:8) {
            HStack(spacing:6){
                Button{d.openQuota=true}label:{HStack(spacing:4){SectionCaption("Usage left");Image(systemName:"chevron.right").font(.system(size:9,weight:.bold)).foregroundStyle(Palette.muted)}}
                    .buttonStyle(.plain).help("Usage details and reset times")
                Spacer()
                if d.loading{ProgressView().controlSize(.mini).frame(width:21,height:21)}else{
                    Button{d.refresh()}label:{Image(systemName:"arrow.clockwise").font(.system(size:11)).frame(width:15,height:15)}.buttonStyle(HoverButton(pad:3)).help("Refresh limits").accessibilityLabel("Refresh limits")
                }
            }.padding(.horizontal,3)
            TimelineView(.periodic(from:.now,by:60)){_ in
                VStack(alignment:.leading,spacing:6) {
                    ForEach(d.usageGroups){group in
                        Button {d.openQuota=true} label:{
                            HStack(spacing:8){
                                UsageIcon(group:group)
                                VStack(alignment:.leading,spacing:4){
                                    HStack(spacing:4){
                                        Text(group.name).font(.system(size:12.5,weight:.semibold)).foregroundStyle(group.tint)
                                        if d.failedLimits.contains(group.provider) && !group.rows.isEmpty {Text("Cached").font(.caption2).foregroundStyle(Palette.amber)}
                                        if group.rows.count>2 {Text("+\(group.rows.count-2)").font(.caption2).foregroundStyle(Palette.secondary)}
                                        Spacer()
                                        if group.provider=="Antigravity" && group.name != "Antigravity" {Image(nsImage:icons["Antigravity"]!).resizable().frame(width:14,height:14)}
                                    }
                                    if group.rows.isEmpty{
                                        Text(group.name=="DeepSeek" ? "No quota reported":d.loading ? "Checking…":"Unavailable").font(.system(size:11)).foregroundStyle(Palette.muted)
                                    }else {
                                        HStack(spacing:10) {
                                            ForEach(Array(group.rows.prefix(2).enumerated()),id:\.offset){_,row in
                                                VStack(spacing:3){
                                                    HStack(spacing:4){
                                                        Text(row.shortTitle).foregroundStyle(Palette.muted)
                                                        Spacer(minLength:1)
                                                        Text(row.remaining).fontWeight(.semibold).monospacedDigit()
                                                    }.font(.system(size:11))
                                                    Meter(value:row.remainingValue,color:group.tint)
                                                }
                                            }
                                        }
                                    }
                                }
                            }.contentShape(Rectangle())
                        }.buttonStyle(HoverButton(pad:4))
                        .help(group.detail)
                    }
                }
            }
        }.padding(.horizontal,2)
    }
}
struct LimitSheet:View{
    @ObservedObject var d:Desk
    var body:some View{
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text("Usage left").font(.title2.bold())
                Spacer()
                if d.loading{ProgressView().controlSize(.small)}
                Button("Refresh"){d.refresh()}.disabled(d.loading)
                Button("Done"){d.openQuota=false}.keyboardShortcut(.defaultAction)
            }
            Text("Reset times use your Mac’s time zone. An em dash means Trio has no current figure.").font(.callout).foregroundStyle(Palette.secondary)
            ScrollView{
                VStack(alignment:.leading,spacing:16){
                    ForEach(d.usageGroups){group in
                        VStack(alignment:.leading,spacing:9){
                            HStack{
                                UsageIcon(group:group)
                                Text(group.name).font(.headline).foregroundStyle(group.tint)
                                if group.provider != group.name {Text("·  "+group.provider).foregroundStyle(Palette.secondary)}
                                Spacer()
                                if let row=group.rows.first {
                                    Text((d.failedLimits.contains(group.provider) ? "Cached ":"As of ")+row.checked).font(.caption).foregroundStyle(Palette.secondary)
                                }
                            }
                            if group.rows.isEmpty {Text(group.name=="DeepSeek" ? "DeepSeek does not provide a remaining percentage here. Choose Web app from its pane menu to check your account.":"No current usage reported.").font(.callout).foregroundStyle(Palette.secondary)}
                            ForEach(group.rows.indices,id:\.self){i in
                                let row=group.rows[i]
                                HStack{
                                    Text(row.name).font(.callout)
                                    Spacer()
                                    Text(row.next).font(.caption).foregroundStyle(Palette.secondary)
                                    Text(row.remaining).monospacedDigit().bold().frame(width:48,alignment:.trailing)
                                }
                                Meter(value:row.remainingValue,color:group.tint)
                            }
                        }.padding(14).background(Palette.surface,in:RoundedRectangle(cornerRadius:13))
                    }
                }
            }
            Text("Trio checks your Codex and Antigravity accounts. Cached values show the last successful check. Google AI Pro lists separate web product limits.").font(.caption).foregroundStyle(Palette.secondary)
        }.padding(22).frame(width:544,height:618).background(Palette.canvas)
    }
}
