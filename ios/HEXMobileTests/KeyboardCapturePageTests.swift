import WebKit
import XCTest
@testable import HEX

/// The capture page with AirPods connected, in WebKit with stand-ins for its microphone and audio
/// APIs, so nothing records. They do what iOS does: no names or IDs before the page has had a
/// microphone, and "any" opens the AirPods' while calling it the iPhone's (Hex issue 4257).
@MainActor
final class KeyboardCapturePageTests: XCTestCase, WKNavigationDelegate, WKScriptMessageHandler {
    private var webView: WKWebView!
    private var loaded: XCTestExpectation?
    private var started: XCTestExpectation?
    private var chosen: String?

    private static let iPhoneWithAirPods = """
    window.log = [];
    window.holdOpen = null;
    const inputs = [{ id: "airpods-id", label: "AirPods Pro" }, { id: "iphone-id", label: "iPhone Microphone" }];
    let allowed = false;
    const open = (input, label) => {
      const track = { label, muted: false, readyState: "live", getSettings: () => ({ deviceId: input.id }),
        stop() { if (this.readyState === "live") { this.readyState = "ended"; log.push("close " + input.id); } } };
      return { input, getTracks: () => [track], getAudioTracks: () => [track] };
    };
    Object.defineProperty(navigator, "mediaDevices", { value: {
      enumerateDevices: async () => allowed
        ? inputs.map((i) => ({ kind: "audioinput", label: i.label, deviceId: i.id }))
        : [{ kind: "audioinput", label: "", deviceId: "" }],
      getUserMedia: async ({ audio }) => {
        const id = audio.deviceId && audio.deviceId.exact;
        const input = id ? inputs.find((i) => i.id === id) : inputs[0];
        if (!input) { log.push("refused " + id); throw Object.assign(new Error("Invalid constraint"), { name: "OverconstrainedError" }); }
        if (holdOpen) await holdOpen;
        allowed = true;
        log.push(id ? "open " + id : "open any: " + input.id);
        return open(input, id ? input.label : "iPhone Microphone");
      },
    } });
    window.AudioContext = class {
      constructor() { this.sampleRate = 16000; this.state = "running"; this.destination = {}; }
      async resume() {}
      async close() { this.state = "closed"; }
      createMediaStreamSource(s) { log.push("record " + s.input.id); return { connect() {}, disconnect() {} }; }
      createScriptProcessor() { return { connect() {}, disconnect() {} }; }
    };
    """

    override func setUp() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.iPhoneWithAirPods, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        configuration.userContentController.add(self, name: "hex")
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        let loaded = expectation(description: "page loaded")
        self.loaded = loaded
        webView.loadHTMLString(KeyboardCapturePage.html, baseURL: URL(string: "https://keyboard.hex.local/"))
        await fulfillment(of: [loaded], timeout: 20)
    }

    override func tearDown() async throws {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "hex")
        webView = nil
        chosen = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded?.fulfill() }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["type"] as? String == "started" else { return }
        chosen = body["chosen"] as? String
        started?.fulfill()
    }

    private func dictate(known: String?) async throws -> [String] {
        let started = expectation(description: "recording started")
        self.started = started
        let id = known.map { "\"\($0)\"" } ?? "null"
        _ = try await webView.evaluateJavaScript("hexStart(\"iPhone Microphone\", true, false, \(id)); 0")
        await fulfillment(of: [started], timeout: 10)
        return try await log()
    }

    private func log() async throws -> [String] {
        try await webView.evaluateJavaScript("log") as? [String] ?? []
    }

    /// No ID kept yet (a new install or the first run after an update): "any" is the only way in,
    /// but it is let go before anything records, and the ID comes back to be kept.
    func testTheFirstDictationLetsGoOfTheAirPodsBeforeItRecords() async throws {
        let log = try await dictate(known: nil)
        XCTAssertEqual(log, ["open any: airpods-id", "close airpods-id", "open iphone-id", "record iphone-id"])
        XCTAssertEqual(chosen, "iphone-id")
    }

    func testALaterPageNeverOpensTheAirPods() async throws {
        let log = try await dictate(known: "iphone-id")
        XCTAssertEqual(log, ["open iphone-id", "record iphone-id"])
        XCTAssertEqual(chosen, "iphone-id")
    }

    func testAnIDThatNoLongerOpensIsReplaced() async throws {
        let log = try await dictate(known: "old-id")
        XCTAssertEqual(log, [
            "refused old-id", "open any: airpods-id", "close airpods-id", "open iphone-id", "record iphone-id",
        ])
        XCTAssertEqual(chosen, "iphone-id")
    }

    /// Letting go of the key while the first microphone is still opening closes it, records
    /// nothing and leaves the page ready for the next dictation.
    func testStoppingDuringTheFirstOpenLeavesNoMicrophoneOpen() async throws {
        _ = try await webView.evaluateJavaScript("""
        let letGo; holdOpen = new Promise((r) => (letGo = r)); hexStart("iPhone Microphone", true, false, null); 0
        """)
        _ = try await webView.callAsyncJavaScript(
            "await hexStop(); letGo(); await new Promise((r) => setTimeout(r, 50)); holdOpen = null;",
            contentWorld: .page
        )
        var log = try await log()
        XCTAssertEqual(log, ["open any: airpods-id", "close airpods-id"])

        log = try await dictate(known: nil)
        XCTAssertEqual(log.suffix(2), ["open iphone-id", "record iphone-id"])
    }

    func testIDsAreKeptByName() throws {
        let suite = "KeyboardCapturePageTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(KeyboardMicrophoneIDs(defaults: defaults)["iPhone Microphone"])
        KeyboardMicrophoneIDs(defaults: defaults)["iPhone Microphone"] = "a"
        KeyboardMicrophoneIDs(defaults: defaults)[nil] = "b"
        KeyboardMicrophoneIDs(defaults: defaults)["iPhone Microphone"] = "c"
        XCTAssertEqual(KeyboardMicrophoneIDs(defaults: defaults)["iPhone Microphone"], "c")
        XCTAssertEqual(KeyboardMicrophoneIDs(defaults: defaults)[nil], "b")
        XCTAssertNil(KeyboardMicrophoneIDs(defaults: defaults)["AirPods Pro"])
    }
}
