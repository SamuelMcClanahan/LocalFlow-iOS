import Foundation
import UIKit
import WebKit

/// What the page timed while starting (wall clock): the device list, the first
/// getUserMedia, the stream kept (after a second one for the chosen microphone) and the
/// audio context running.
struct CaptureSteps {
    var listedAt: TimeInterval?
    var openedAt: TimeInterval?
    var microphoneAt: TimeInterval?
    var audioAt: TimeInterval?
}

/// One in-keyboard start, from the Hex key's touch-down (or the start call without one) to
/// the first audio, as one probe log line. Times are wall clock, so a web view or page made
/// before the touch reads negative.
@MainActor
struct CaptureTimeline {
    let pressedAt: TimeInterval
    let requestedAt: TimeInterval
    private var stages: [(String, TimeInterval?)] = []
    private var bufferSeconds: TimeInterval = 4096.0 / 48_000

    init(pressedAt: TimeInterval, requestedAt: TimeInterval) {
        self.pressedAt = pressedAt
        self.requestedAt = requestedAt
    }

    mutating func noteStarted(capture: KeyboardWebCapture, steps: CaptureSteps, sampleRate: Double, bufferFrames: Double = 1024) {
        bufferSeconds = bufferFrames / max(8_000, sampleRate)
        stages = [
            ("start", requestedAt),
            ("web view", capture.createdAt),
            ("page", capture.loadedAt),
            ("script", capture.scriptAt),
            ("devices", steps.listedAt),
            ("getUserMedia", steps.openedAt),
            ("microphone", steps.microphoneAt),
            ("audio", steps.audioAt),
            ("started", Date().timeIntervalSince1970),
        ]
    }

    /// The line for the first buffer, which holds the 4,096 samples before it.
    func firstBuffer(at time: TimeInterval) -> String {
        func ms(_ t: TimeInterval?) -> String {
            guard let t else { return "-" }
            let value = Int(((t - pressedAt) * 1000).rounded())
            return value >= 0 ? "+\(value)" : "\(value)"
        }
        let steps = (stages + [("first buffer", time)]).map { "\($0.0) \(ms($0.1))" }.joined(separator: ", ")
        return "first audio \(ms(time - bufferSeconds)) ms after touch-down (\(steps))"
    }
}

/// A Hex-key start through a warm Hex session (Keep mic warm): from touch-down to Hex's
/// recorder running, logged once the keyboard sees it.
struct WarmStartTimeline {
    let jobID: String
    let pressedAt: TimeInterval
    let sentAt: TimeInterval

    /// Logs and returns true once the snapshot shows this job recording, or gives up after 10 s.
    func observe(_ snapshot: KeyboardSnapshot, now: TimeInterval) -> Bool {
        if snapshot.state == .recording, snapshot.jobID == jobID {
            func ms(_ t: TimeInterval?) -> String { t.map { "+\(Int((($0 - pressedAt) * 1000).rounded()))" } ?? "-" }
            KeyboardProbeLog.shared.write(
                "warm start: recorder running \(ms(snapshot.recordingStartedAt)) ms after touch-down (sent \(ms(sentAt)), seen \(ms(now)))"
            )
            return true
        }
        return now - sentAt > 10
    }
}

@MainActor
final class KeyboardWebCapture: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    enum Event {
        case started(sampleRate: Double, bufferFrames: Double, device: String, steps: CaptureSteps)
        case samples(Data, peak: Float)
        /// The page's audio context or microphone track changed (`KeyboardCapturePageState`).
        case state(KeyboardCapturePageState)
        /// What the page found WebKit able to do, as it loads: Lockdown Mode leaves the keyboard
        /// with no microphone at all (`KeyboardCaptureAvailability`).
        case capability(KeyboardWebCaptureCapability)
        case stopped
        case loaded
        case failed(String)
        case processTerminated
    }

    var onEvent: ((Event) -> Void)?
    private let webView: WKWebView
    private var isLoaded = false
    private var startWhenLoaded = false
    private var capturing = false
    private var stopWaiters: [() -> Void] = []
    private(set) var isTornDown = false

    /// The stopped message follows track.stop and AudioContext.close. If WebKit hangs,
    /// destroy its page before releasing the session rather than racing a live microphone.
    func afterStopped(_ completion: @escaping () -> Void) {
        guard capturing else { completion(); return }
        stopWaiters.append(completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            guard !stopWaiters.isEmpty else { return }
            tearDown()
        }
    }

    private func didStop() {
        capturing = false
        let waiters = stopWaiters
        stopWaiters.removeAll()
        waiters.forEach { $0() }
    }
    /// When the web view was made, its page loaded and the page last asked to start (wall clock).
    let createdAt = Date().timeIntervalSince1970
    private(set) var loadedAt: TimeInterval?
    private(set) var scriptAt: TimeInterval?

    init(host: UIView) {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: configuration)
        super.init()
        configuration.userContentController.add(WeakMessageHandler(self), name: "hex")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isUserInteractionEnabled = false
        webView.alpha = 0.02
        host.addSubview(webView)
        webView.loadHTMLString(KeyboardCapturePage.html, baseURL: URL(string: "https://keyboard.hex.local/"))
    }

    private var microphone: String?
    private var builtInFallback = true
    private var voiceIsolation = false

    /// Records from the input labelled `microphone` (`KeyboardLocalDictation.microphone(for:)`),
    /// else, with `builtInFallback`, the iPhone's own microphone, else WebKit's default.
    /// With `voiceIsolation` (Labs › Voice isolation) the page asks WebKit for echo
    /// cancellation and noise suppression, as iOS's voice processing does; off it asks for
    /// neither, exactly as before.
    /// The page opens the microphone by the ID it had last time (`KeyboardMicrophoneIDs`).
    func start(microphone: String?, builtInFallback: Bool, voiceIsolation: Bool) {
        capturing = true
        self.microphone = microphone
        self.builtInFallback = builtInFallback
        self.voiceIsolation = voiceIsolation
        guard isLoaded else {
            startWhenLoaded = true
            return
        }
        scriptAt = Date().timeIntervalSince1970
        let known = KeyboardMicrophoneIDs()[microphone]
        webView.evaluateJavaScript(
            "hexStart(\(Self.literal(microphone)), \(builtInFallback), \(voiceIsolation), \(Self.literal(known)))"
        )
    }

    private static func literal(_ text: String?) -> String {
        text
            .flatMap { try? JSONEncoder().encode($0) }
            .flatMap { String(data: $0, encoding: .utf8) } ?? "null"
    }

    func attach(to host: UIView) {
        if webView.superview !== host {
            host.addSubview(webView)
        }
    }

    func detach() {
        startWhenLoaded = false
        webView.removeFromSuperview()
    }

    func stop(discardPendingBuffer: Bool = false) {
        startWhenLoaded = false
        webView.evaluateJavaScript("hexStop(\(discardPendingBuffer))")
    }

    #if targetEnvironment(simulator)
    func evaluate(_ script: String) {
        webView.evaluateJavaScript(script)
    }
    #endif

    /// Takes the web view out of the keyboard, after its content process ended, so it doesn't
    /// stay behind next to the new one the next dictation makes.
    func tearDown() {
        guard !isTornDown else { return }
        isTornDown = true
        webView.evaluateJavaScript("hexStop(true)")
        webView.loadHTMLString("", baseURL: nil)
        didStop()
        onEvent = nil
        startWhenLoaded = false
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "hex")
        webView.removeFromSuperview()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        loadedAt = Date().timeIntervalSince1970
        onEvent?(.loaded)
        if startWhenLoaded {
            startWhenLoaded = false
            start(
                microphone: microphone,
                builtInFallback: builtInFallback,
                voiceIsolation: voiceIsolation
            )
        }
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoaded = false
        didStop()
        onEvent?(.processTerminated)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "started":
            if let id = body["chosen"] as? String { KeyboardMicrophoneIDs()[microphone] = id }
            onEvent?(.started(
                sampleRate: (body["rate"] as? Double) ?? 16_000,
                bufferFrames: (body["frames"] as? Double) ?? 1024,
                device: (body["device"] as? String) ?? "unknown",
                steps: CaptureSteps(
                    listedAt: (body["listed"] as? Double).map { $0 / 1000 },
                    openedAt: (body["opened"] as? Double).map { $0 / 1000 },
                    microphoneAt: (body["mic"] as? Double).map { $0 / 1000 },
                    audioAt: (body["audio"] as? Double).map { $0 / 1000 }
                )
            ))
        case "pcm":
            guard let encoded = body["data"] as? String, let data = Data(base64Encoded: encoded) else { return }
            onEvent?(.samples(data, peak: Float((body["peak"] as? Double) ?? 0)))
        case "state":
            onEvent?(.state(KeyboardCapturePageState(
                cause: (body["cause"] as? String) ?? "unknown",
                context: (body["context"] as? String) ?? "unknown",
                muted: (body["muted"] as? Bool) ?? false,
                ended: (body["ended"] as? Bool) ?? false,
                at: ((body["at"] as? Double) ?? 0) / 1000
            )))
        case "capability":
            onEvent?(.capability(KeyboardWebCaptureCapability(
                hasGetUserMedia: (body["mic"] as? Bool) ?? false,
                hasAudioContext: (body["audio"] as? Bool) ?? false
            )))
        case "stopped":
            didStop()
            onEvent?(.stopped)
        case "error":
            onEvent?(.failed((body["message"] as? String) ?? "unknown"))
        default:
            break
        }
    }
}

private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
