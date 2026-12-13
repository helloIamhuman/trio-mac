import AppKit
import ScreenCaptureKit
import AVFoundation

/// Independent limits for one, two or three live windows. Never receive
/// system audio, microphone data or an image of the desktop.
enum LivePolicy {
    static func accepts(pid:pid_t,expected:pid_t?,bundle:String,provider:String,layer:Int,size:CGSize)->Bool{
        expected != nil && pid==expected && ids[provider]==bundle && layer==0 && size.width>=400 && size.height>=260
    }
    static func outputSize(points:CGSize,scale:CGFloat,count:Int)->CGSize{
        let bound:CGFloat=count==1 ? 2560:(count==2 ? 1800:1440)
        let factor=min(max(scale,1),bound/max(1,max(points.width,points.height)))
        return CGSize(width:max(2,floor(points.width*factor/2)*2),height:max(2,floor(points.height*factor/2)*2))
    }
    static func configuration(_ filter:SCContentFilter,count:Int)->SCStreamConfiguration{
        let cfg=SCStreamConfiguration()
        let size=outputSize(points:filter.contentRect.size,scale:CGFloat(filter.pointPixelScale),count:count)
        cfg.width=Int(size.width);cfg.height=Int(size.height)
        cfg.capturesAudio=false;cfg.queueDepth=3;cfg.showsCursor=false
        cfg.ignoreShadowsSingleWindow=true;cfg.preservesAspectRatio=true
        if #available(macOS 14.2,*){cfg.includeChildWindows=false}
        if #available(macOS 15,*){cfg.captureMicrophone=false}
        cfg.minimumFrameInterval=CMTime(value:1,timescale:count==1 ? 30:20)
        return cfg
    }
    static func accepts(_ win:SCWindow,provider:String,pid:pid_t)->Bool{
        guard let app=win.owningApplication else{return false}
        return accepts(pid:app.processID,expected:pid,bundle:app.bundleIdentifier,provider:provider,layer:win.windowLayer,size:win.frame.size)
    }
}

/// Deliver frames straight to the renderer, without redrawing SwiftUI,
/// retaining a screenshot history, or queueing a closure for every frame.
final class LiveDelivery:NSObject,SCStreamOutput,SCStreamDelegate {
    let renderer:AVSampleBufferVideoRenderer
    let queue=DispatchQueue(label:"trio.live.frames",qos:.userInteractive)
    private var announced=false
    private var stopped=false
    private let ready:()->Void
    private let failed:()->Void
    init(_ layer:AVSampleBufferDisplayLayer,ready:@escaping ()->Void,failed:@escaping ()->Void){
        renderer=layer.sampleBufferRenderer;self.ready=ready;self.failed=failed
    }
    func stream(_ stream:SCStream,didStopWithError error:Error){
        DispatchQueue.main.async(execute:failed)
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer buffer:CMSampleBuffer,of type:SCStreamOutputType) {
        guard !stopped,type == .screen,buffer.isValid,
              let attachments=CMSampleBufferGetSampleAttachmentsArray(buffer,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
              let value=attachments.first?[.status] as? Int,
              let status=SCFrameStatus(rawValue:value) else{return}
        if status == .blank || status == .stopped || status == .suspended {
            stopped=true;renderer.flush(removingDisplayedImage:true)
            DispatchQueue.main.async(execute:failed);return
        }
        guard status == .complete,buffer.imageBuffer != nil else{return}
        if renderer.requiresFlushToResumeDecoding || renderer.status == .failed {renderer.flush()}
        guard renderer.isReadyForMoreMediaData else{return}
        renderer.enqueue(buffer)
        if !announced {announced=true;DispatchQueue.main.async(execute:ready)}
    }
    func finish(){
        queue.async { [self] in
            stopped=true
            renderer.flush(removingDisplayedImage:true)
        }
    }
}

/// The system picker is used if several normal windows exist or full
/// recording access is off. A mismatched selection never starts a stream.
final class LiveSelector:NSObject,SCContentSharingPickerObserver {
    static let shared=LiveSelector()
    private(set) weak var owner:LiveFeed?
    private var attempt=UUID()
    var busy:Bool {owner != nil}
    func show(for feed:LiveFeed){
        guard !busy,!Capture.shared.busy else{feed.note="Finish choosing the other window first.";return}
        guard #available(macOS 15.2,*) else{feed.note="Use Screen Recording access and leave just one main window open.";return}
        let picker=SCContentSharingPicker.shared
        var cfg=SCContentSharingPickerConfiguration()
        cfg.allowedPickerModes=[.singleWindow];cfg.allowsChangingSelectedContent=false
        cfg.excludedBundleIDs=NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter{$0 != ids[feed.provider]}
        picker.defaultConfiguration=cfg
        owner=feed;attempt=UUID();let current=attempt
        picker.add(self);picker.isActive=true
        picker.present(using:.window)
        DispatchQueue.main.asyncAfter(deadline:.now()+90){[weak self] in
            guard let self,self.attempt==current else{return}
            self.finish(nil)
        }
    }
    func cancel(_ feed:LiveFeed){if owner===feed {finish(nil,notify:false)}}
    private func finish(_ filter:SCContentFilter?,notify:Bool=true){
        let subscriber=owner
        attempt=UUID();owner=nil
        let picker=SCContentSharingPicker.shared
        picker.remove(self);picker.isActive=false
        if notify {subscriber?.picked(filter)}
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?){
        DispatchQueue.main.async{if self.busy {self.finish(nil)}}
    }
    func contentSharingPickerStartDidFailWithError(_ error:Error){
        DispatchQueue.main.async{if self.busy {self.finish(nil)}}
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?){
        DispatchQueue.main.async{if self.busy && stream==nil {self.finish(filter)}}
    }
}

final class LiveFeed:ObservableObject {
    let provider:String
    let count:Int
    @Published private(set) var showing=false
    @Published private(set) var loading=false
    @Published var note=""
    @Published private(set) var choose=false
    private(set) var display=AVSampleBufferDisplayLayer()
    private var stream:SCStream?
    private var output:LiveDelivery?
    private var token=UUID()
    private var expected:pid_t?
    private var windowID:CGWindowID?
    private var paused=false
    private var lookup:Task<Void,Never>?
    init(_ provider:String,count:Int){self.provider=provider;self.count=count}
    func appear(visible:Bool){
        guard !loading,!showing else{return}
        if visible{start()}
        else{paused=true;note="Open Trio to start live view."}
    }
    func start(){
        guard !loading,!showing else{return}
        paused=false
        guard let pid=InstalledHarness.running(provider)?.processIdentifier else{
            note="Open "+provider+" in Direct first, then switch to Live view.";return
        }
        expected=pid
        guard CGPreflightScreenCaptureAccess() else{
            note="Choose just the "+provider+" window in the macOS picker."
            choose=true;return
        }
        loading=true;note="Finding "+provider+"…"
        let current=token,target=provider,known=windowID
        lookup=Task{ @MainActor [weak self] in
            do {
                let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:false)
                guard let self,self.token==current,!Task.isCancelled else{return}
                let candidates=content.windows.filter{LivePolicy.accepts($0,provider:target,pid:pid)}
                let selected=known.flatMap{key in candidates.first{$0.windowID==key}} ?? (known==nil && candidates.count==1 ? candidates.first:nil)
                guard let selected else{
                    self.loading=false;self.choose=true
                    self.note=candidates.isEmpty ? "No regular window is visible. Restore it, then retry.":"Choose which "+target+" window to show."
                    return
                }
                self.windowID=selected.windowID
                self.begin(SCContentFilter(desktopIndependentWindow:selected))
            }catch{
                guard let self,self.token==current else{return}
                self.loading=false;self.choose=true;self.note="Choose a window in macOS to start."
            }
        }
    }
    func pick(){
        guard let pid=InstalledHarness.running(provider)?.processIdentifier else{note="Open "+provider+" first.";return}
        stop();expected=pid;paused=false;choose=true
        note="Select "+provider+" in the macOS picker."
        LiveSelector.shared.show(for:self)
    }
    func picked(_ filter:SCContentFilter?){
        guard let filter else{note="No window selected.";return}
        guard #available(macOS 15.2,*),filter.includedWindows.count==1,let selected=filter.includedWindows.first,
              let pid=expected,LivePolicy.accepts(selected,provider:provider,pid:pid) else{
            note="Select a regular "+provider+" window. Other apps are excluded.";return
        }
        windowID=selected.windowID
        begin(filter)
    }
    private func begin(_ filter:SCContentFilter){
        guard let expected,InstalledHarness.running(provider)?.processIdentifier==expected,!paused else{
            loading=false;note="Window changed. Select it again.";return
        }
        let current=token
        loading=true;note="Starting live view…";choose=false
        display=AVSampleBufferDisplayLayer();display.videoGravity = .resizeAspect
        let sink=LiveDelivery(display,ready:{[weak self] in
            guard let self,current==self.token else{return}
            self.loading=false;self.showing=true;self.note=""
        },failed:{[weak self] in self?.failed(current)})
        let source=SCStream(filter:filter,configuration:LivePolicy.configuration(filter,count:count),delegate:sink)
        do {
            try source.addStreamOutput(sink,type:.screen,sampleHandlerQueue:sink.queue)
            stream=source;output=sink
            source.startCapture{[weak self,weak source] error in
                DispatchQueue.main.async{
                    guard let self,self.token==current else{source?.stopCapture(completionHandler:nil);return}
                    if error != nil {self.failed(current)}
                }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+8){[weak self] in
                guard let self,self.token==current,self.loading else{return}
                self.failed(current)
            }
        }catch{failed(current)}
    }
    private func failed(_ current:UUID){
        guard token==current else{return}
        stop();choose=true;note="Live view stopped. Restore the window or choose it again."
    }
    func suspend(){
        guard LiveSelector.shared.owner !== self else{return}
        guard showing || loading else{return}
        stop();paused=true;note="Paused while Trio is covered."
    }
    func resume(){if paused {start()}}
    func reset(){stop();windowID=nil;start()}
    func stop(){
        LiveSelector.shared.cancel(self)
        token=UUID();paused=false;lookup?.cancel();lookup=nil
        showing=false;loading=false;choose=false
        let previous=stream,receiver=output
        stream=nil;output=nil
        if let receiver {try? previous?.removeStreamOutput(receiver,type:.screen);receiver.finish()}
        previous?.stopCapture(completionHandler:nil)
        display.removeFromSuperlayer()
    }
    deinit {
        lookup?.cancel()
        output?.finish()
        stream?.stopCapture(completionHandler:nil)
    }
}
