import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ScreenCaptureKit
import PDFKit
import ImageIO

/// Images are held in memory while the user decides what to send.
struct Attachment: Identifiable {
    let id = UUID()
    let name: String
    var origin: URL?
    var picture: CGImage?
    var kind: String
    var detail: String
    var excerpt: String?
    var icon: NSImage {
        if kind=="page" {return NSImage(systemSymbolName:"globe",accessibilityDescription:"Web page")!}
        if let picture { return NSImage(cgImage: picture, size: .zero) }
        if let origin { return NSWorkspace.shared.icon(forFile: origin.path) }
        return NSImage(systemSymbolName:"doc",accessibilityDescription:nil)!
    }
    static func image(_ raw: CGImage, name: String, url: URL?=nil) -> Attachment {
        Attachment(name:name, origin:url, picture:raw, kind:"image", detail:"\(raw.width) × \(raw.height)")
    }
    static func downsample(_ source: CGImageSource) -> CGImage? {
        let opts:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                kCGImageSourceThumbnailMaxPixelSize:3200,
                                kCGImageSourceCreateThumbnailWithTransform:true,
                                kCGImageSourceShouldCacheImmediately:true]
        return CGImageSourceCreateThumbnailAtIndex(source,0,opts as CFDictionary)
    }
    static func from(_ url:URL) throws -> Attachment {
        guard url.isFileURL else {throw Failure("Choose a local file.")}
        let u=url.standardizedFileURL.resolvingSymlinksInPath()
        let attrs=try u.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isDirectoryKey,.contentTypeKey])
        if attrs.isDirectory==true {
            guard u.path != home.path && u.path != "/" else {throw Failure("Choose a specific folder.")}
            return Attachment(name:u.lastPathComponent,origin:u,kind:"folder",detail:"Folder reference")
        }
        guard attrs.isRegularFile==true,FileManager.default.isReadableFile(atPath:u.path) else {throw Failure("Can't read \(url.lastPathComponent).")}
        if attrs.contentType?.conforms(to:.image)==true,
           let source=CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache:false] as CFDictionary),
           let image=downsample(source) {
            return .image(image,name:u.lastPathComponent,url:u)
        }
        var text:String?
        if u.pathExtension.lowercased()=="pdf",let pdf=PDFDocument(url:u),!pdf.isLocked {
            var content=""
            for i in 0..<min(pdf.pageCount,80) {
                if let t=pdf.page(at:i)?.string {content+=String(t.prefix(16001))+"\n"}
                if content.count>16000 {break}
            }
            text=String(content.prefix(16001))
        }else if attrs.contentType?.conforms(to:.text)==true || ["md","txt","json","csv","yaml","yml","py","swift","ts","rs","tex","log"].contains(u.pathExtension.lowercased()){
            let handle=try FileHandle(forReadingFrom:u)
            defer{try? handle.close()}
            if let bytes=try handle.read(upToCount:64008),!bytes.contains(0){
                text=String(String(decoding:bytes,as:UTF8.self).prefix(16001))
            }
        }
        return Attachment(name:u.lastPathComponent,origin:u,kind:"file",
                          detail:ByteCountFormatter.string(fromByteCount:Int64(attrs.fileSize ?? 0),countStyle:.file),excerpt:text)
    }
    func wire(in staging:URL) throws -> [String:String] {
        var ref=["name":name,"kind":kind]
        if let picture {
            let url=staging.appendingPathComponent(id.uuidString+".png")
            guard let dest=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil) else {throw Failure("Could not prepare image.")}
            CGImageDestinationAddImage(dest,picture,nil)
            guard CGImageDestinationFinalize(dest) else{throw Failure("Couldn't write screenshot.")}
            ref["path"]=url.path
            if let origin {ref["original"]=origin.path}
        } else if let origin {
            ref["path"]=origin.path
            if let excerpt {ref["excerpt"]=excerpt}
        } else if kind=="page",let excerpt,!excerpt.isEmpty{
            ref["excerpt"]=String(excerpt.prefix(16000))
        } else {throw Failure("Missing attachment.")}
        return ref
    }
}
struct Failure:LocalizedError {
    let text:String
    init(_ text:String){self.text=text}
    var errorDescription:String?{text}
}

extension Desk {
    var acceptsFiles:Bool {permitsPictures || isPane}
    func append(_ attachment:Attachment) {
        guard !running,acceptsFiles else {return}
        if attachment.picture != nil && !permitsPictures {warning="Choose Codex for images. "+mode+" accepts files and folders.";return}
        if let source=attachment.origin,attachments.contains(where:{$0.origin==source}) {return}
        guard attachments.count<12 else {warning="You can add up to 12 items.";return}
        attachments.append(attachment)
        if attachment.picture != nil {showCaptureHelp=false}
    }
    func addFiles(_ files:[URL]){
        guard !running && acceptsFiles else {return}
        guard attachments.count<12 else {warning="You can add up to 12 items.";return}
        let batch=contextID
        let chosen=Array(files.filter{url in !attachments.contains{$0.origin==url}}.prefix(12-attachments.count))
        if files.count+attachments.count>12 {warning="You can add up to 12 items."}
        guard !chosen.isEmpty else{return}
        loadingFiles+=1
        DispatchQueue.global(qos:.userInitiated).async {
            let results=chosen.map{ u in Result {try Attachment.from(u)} }
            DispatchQueue.main.async{
                self.loadingFiles-=1
                guard batch==self.contextID else{return}
                for result in results {
                    switch result {case .success(let a): self.append(a)
                    case .failure(let err): self.warning=err.localizedDescription}
                }
            }
        }
    }
    func pickFiles() {
        guard !running && acceptsFiles && !capturing else{return}
        let dialog=NSOpenPanel()
        dialog.allowsMultipleSelection=true
        dialog.canChooseFiles=true;dialog.canChooseDirectories=true
        dialog.prompt="Attach"
        dialog.title="Attach files or folders"
        presentPicker(dialog){ [weak self] urls in self?.addFiles(urls) }
    }
    func paste(_ pb:NSPasteboard) -> Bool {
        guard !running && acceptsFiles else {return false}
        if let urls=pb.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],!urls.isEmpty {addFiles(urls);return true}
        return pasteImage(pb)
    }
    func pasteImage(_ pb:NSPasteboard) -> Bool{
        guard !running && acceptsFiles else{return false}
        if let data=pb.data(forType:.png) ?? pb.data(forType:.tiff) ?? pb.data(forType:.init("public.jpeg")),
           let source=CGImageSourceCreateWithData(data as CFData,nil),let image=Attachment.downsample(source) {
            append(.image(image,name:"Pasted image \(attachments.count+1)"));return true
        }
        return false
    }
    func drop(_ items:[NSItemProvider]) -> Bool {
        guard acceptsFiles && !running else{return false}
        let batch=contextID
        if items.count+attachments.count>12 {warning="You can add up to 12 items."}
        for item in items.prefix(max(0,12-attachments.count)) {
            if item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                loadingFiles+=1
                item.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier) {data,error in
                    DispatchQueue.main.async {
                        self.loadingFiles-=1
                        guard self.contextID==batch else{return}
                        if let data,let url=URL(dataRepresentation:data,relativeTo:nil){self.addFiles([url])}
                        else{self.warning="Drop a local file or paste an image."}
                    }
                }
            }else if item.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                loadingFiles+=1
                item.loadDataRepresentation(forTypeIdentifier:UTType.image.identifier){data,_ in
                    let image=data.flatMap{CGImageSourceCreateWithData($0 as CFData,nil)}.flatMap{Attachment.downsample($0)}
                    DispatchQueue.main.async {
                        self.loadingFiles-=1
                        guard self.contextID==batch else{return}
                        if let image {self.append(.image(image,name:"Dropped image"))}
                        else {self.warning="Unable to read the image."}
                    }
                }
            }
        }
        return true
    }
    func capture(_ region:Bool) {
        guard !running && !capturing else{return}
        guard attachments.count<12 else {warning="You can add up to 12 items.";return}
        let batch=contextID
        capturing=true;showCaptureHelp=false;warning=""
        Capture.shared.take(region:region,from:owner){ [weak self] result in
            guard let self else{return}
            self.capturing=false
            guard self.contextID==batch else{return}
            switch result {
            case .success(let shot): if let shot {self.append(shot)}
            case .failure(let error):
                let reason=error as NSError
                if reason.code==SCStreamError.Code.userDeclined.rawValue || reason.localizedDescription.localizedCaseInsensitiveContains("TCC") || error is CaptureAccessIssue {
                    self.showCaptureHelp=true
                }else{self.warning=error.localizedDescription}
            }
            self.focusComposer()
        }
    }
    func openScreenSettings(){
        if let u=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"){
            NSWorkspace.shared.open(u)
        }
    }
    func pasteCapture(){
        warning=""
        if !pasteImage(.general){warning="Copy a screenshot first, then paste it here."}
        focusComposer()
    }
}

private struct CaptureAccessIssue:Error {}
/// System selection only. No background screen polling or shared-screen history.
final class Capture:NSObject,SCContentSharingPickerObserver {
    static let shared=Capture()
    var busy:Bool {completion != nil}
    typealias Completion=(Result<Attachment?,Error>)->Void
    private var completion:Completion?
    private var selected=false
    private weak var owner:NSWindow?
    private var wasFront=false
    private var activePicker=false
    private var regionProcess:Process?
    private var token=UUID()
    func take(region:Bool,from window:NSWindow?,completion:@escaping Completion){
        guard self.completion==nil,!LiveSelector.shared.busy else{completion(.failure(Failure("Finish the current capture first.")));return}
        owner=window;wasFront=window?.isVisible==true
        self.completion=completion;selected=false;token=UUID()
        let current=token
        DispatchQueue.main.asyncAfter(deadline:.now()+120) { [weak self] in
            guard let self,self.token==current,self.completion != nil else{return}
            self.cancel()
        }
        if wasFront {window?.orderOut(nil)}
        DispatchQueue.main.asyncAfter(deadline:.now()+0.16) {
            guard current==self.token,self.completion != nil else{return}
            if region {self.selectRegion()}
            else {
                let picker=SCContentSharingPicker.shared
                var cfg=SCContentSharingPickerConfiguration()
                cfg.allowedPickerModes=[.singleWindow];cfg.allowsChangingSelectedContent=false
                if let number=self.owner?.windowNumber {cfg.excludedWindowIDs=[number]}
                picker.defaultConfiguration=cfg
                picker.add(self);picker.isActive=true
                self.activePicker=true
                picker.present(using:.window)
            }
        }
    }
    private func selectRegion(){
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png")
        let proc=Process()
        let current=token
        proc.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
        proc.arguments=["-i","-s","-x","-t","png",url.path]
        proc.standardError=FileHandle.nullDevice
        proc.terminationHandler={p in
            let img=CGImageSourceCreateWithURL(url as CFURL,nil).flatMap{Attachment.downsample($0)}
            if FileManager.default.fileExists(atPath:url.path){try? FileManager.default.removeItem(at:url)}
            DispatchQueue.main.async {
                guard self.token==current else{return}
                self.regionProcess=nil
                if let img {self.finish(.success(.image(img,name:"Screen region")))}
                else if p.terminationStatus==1 && !CGPreflightScreenCaptureAccess() {self.finish(.failure(CaptureAccessIssue()))}
                else if p.terminationStatus==0 || p.terminationStatus==1 {self.finish(.success(nil))}
                else {self.finish(.failure(Failure("Couldn't capture. Use ⇧⌃⌘4 and paste the screenshot with ⌘V.")))}
            }
        }
        regionProcess=proc
        do{try proc.run()}catch{finish(.failure(error))}
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?){
        DispatchQueue.main.async {if !self.selected{self.finish(.success(nil))}}
    }
    func contentSharingPickerStartDidFailWithError(_ error:Error){
        DispatchQueue.main.async {self.finish(.failure(error))}
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?){
        DispatchQueue.main.async {
            guard self.completion != nil,self.activePicker,!self.selected else{return}
            self.selected=true
            let current=self.token
            let config=SCStreamConfiguration()
            let r=filter.contentRect
            let scale=min(CGFloat(filter.pointPixelScale),3200/max(1,max(r.width,r.height)))
            config.width=max(1,Int(r.width*scale))
            config.height=max(1,Int(r.height*scale))
            config.showsCursor=false;config.ignoreShadowsSingleWindow=true
            SCScreenshotManager.captureImage(contentFilter:filter,configuration:config){img,err in
                DispatchQueue.main.async{
                    guard self.token==current else{return}
                    if let img {self.finish(.success(.image(img,name:"Appshot")))}
                    else {self.finish(.failure(err ?? Failure("Capture failed. Try pasting a screenshot.")))}
                }
            }
        }
    }
    func cancel(){
        guard completion != nil else{return}
        if regionProcess?.isRunning==true {regionProcess?.terminate()}
        regionProcess=nil
        finish(.success(nil))
    }
    func finish(_ result:Result<Attachment?,Error>){
        guard let cb=completion else{return}
        completion=nil;token=UUID()
        if activePicker {
            SCContentSharingPicker.shared.remove(self)
            SCContentSharingPicker.shared.isActive=false
            activePicker=false
        }
        if wasFront {owner?.makeKeyAndOrderFront(nil)}
        owner=nil
        cb(result)
    }
}
