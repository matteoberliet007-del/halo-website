import AppKit
import SwiftUI
import ScreenCaptureKit
import CoreMedia
import CoreImage
import WebKit

final class CaptureModel: NSObject, ObservableObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    private static weak var pickerOwner: CaptureModel?
    @Published var image: NSImage?
    @Published var status = "Choisis une fenêtre à garder en vue."
    @Published var active = false
    @Published var choosing = false
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "halo.capture", qos: .userInitiated)
    private let context = CIContext()
    private var generation = 0
    private var invalidated = false
    override init() { super.init(); SCContentSharingPicker.shared.add(self) }
    deinit { SCContentSharingPicker.shared.remove(self) }
    func choose() {
        guard !invalidated else { return }
        guard !choosing, CaptureModel.pickerOwner == nil else { status = "Termine la sélection déjà ouverte."; return }
        CaptureModel.pickerOwner = self
        choosing = true
        let picker = SCContentSharingPicker.shared
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? "fr.matteo.halo"]
        picker.defaultConfiguration = config
        picker.isActive = true
        if let stream { picker.present(for: stream, using: .window) }
        else { picker.present(using: .window) }
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { if CaptureModel.pickerOwner === self { self.choosing = false; CaptureModel.pickerOwner = nil } }
    }
    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { if CaptureModel.pickerOwner === self { self.choosing = false; self.status = error.localizedDescription; CaptureModel.pickerOwner = nil } }
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        let ownerAtCallback = CaptureModel.pickerOwner
        DispatchQueue.main.async {
            guard !self.invalidated else { return }
            if let stream { guard self.stream === stream else { return } }
            else { guard ownerAtCallback === self, CaptureModel.pickerOwner === self else { return } }
            self.choosing = false
            if CaptureModel.pickerOwner === self { CaptureModel.pickerOwner = nil }
            self.start(filter)
        }
    }
    private func start(_ filter: SCContentFilter) {
        generation += 1
        let token = generation
        let old = stream
        stream = nil; active = false; image = nil; status = "Connexion à la fenêtre…"
        Task { @MainActor in
            try? await old?.stopCapture()
            guard token == generation else { return }
            let config = SCStreamConfiguration()
            let rect = filter.contentRect
            let ratio = rect.width / max(1, rect.height)
            config.width = ratio >= 1 ? 960 : max(1, Int(600 * ratio))
            config.height = ratio >= 1 ? max(1, Int(960 / ratio)) : 600
            config.minimumFrameInterval = CMTime(value: 1, timescale: 15)
            config.queueDepth = 3
            config.showsCursor = false
            config.capturesAudio = false
            let next = SCStream(filter: filter, configuration: config, delegate: self)
            do {
                try next.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                self.stream = next
                try await next.startCapture()
                guard token == generation else { try? await next.stopCapture(); return }
                active = true; status = "Aperçu actif"
            } catch { if token == generation { self.stream = nil; active = false; status = "Impossible de partager : \(error.localizedDescription)" } }
        }
    }
    func stop() {
        if CaptureModel.pickerOwner === self { SCContentSharingPicker.shared.isActive = false; CaptureModel.pickerOwner = nil; choosing = false }
        generation += 1
        let old = stream; stream = nil; active = false; image = nil; status = "Partage arrêté."
        Task { try? await old?.stopCapture() }
    }
    func invalidate() { invalidated = true; stop(); SCContentSharingPicker.shared.remove(self) }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.stream === stream else { return }
            self.stream = nil; self.active = false; self.image = nil; self.status = "Partage interrompu : \(error.localizedDescription)"
        }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, let buffer = sampleBuffer.imageBuffer else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]], let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let ciImage = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return }
        let image = NSImage(cgImage: cgImage, size: .zero)
        DispatchQueue.main.async { [weak self] in guard let self, self.stream === stream else { return }; self.image = image }
    }
}

final class WebModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var loading = false
    @Published var error = ""
    let view: WKWebView
    init(address: String) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self; view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.underPageBackgroundColor = .clear
        load(address)
    }
    func load(_ address: String) { guard let url = WebAddress.parse(address) else { error = "Entre une adresse web http ou https valide."; return }; error = ""; view.load(URLRequest(url: url)) }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true; error = "" }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) { loading = false; if (error as NSError).code != NSURLErrorCancelled { self.error = error.localizedDescription } }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, ["https", "http", "about"].contains(url.scheme?.lowercased() ?? "") else { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, WebAddress.parse(url.absoluteString) != nil { NSWorkspace.shared.open(url) }; return nil
    }
}
struct WebSurface: NSViewRepresentable {
    let model: WebModel
    func makeNSView(context: Context) -> WKWebView { model.view }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
