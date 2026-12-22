import XCTest
@testable import HEX

/// Real speech through Parakeet, the formatting rules and Apple Intelligence's cleanup: the steps a
/// dictation takes once it is recorded. Skipped unless `LOCALFLOW_CLIPS` names a folder from
/// `scripts/make-speech-clips.sh` (`TEST_RUNNER_LOCALFLOW_CLIPS=… xcodebuild test`): each `.wav`
/// has a `.txt` with the text that should go in. It uses the speech model the app has downloaded,
/// and downloads it if there is none.
final class SpeechClipTests: XCTestCase {
    @MainActor
    func testTranscribesAndCleansEachClip() async throws {
        guard let folder = ProcessInfo.processInfo.environment["LOCALFLOW_CLIPS"] else {
            throw XCTSkip("Set LOCALFLOW_CLIPS to a folder of .wav clips")
        }
        let clips = try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".wav") }.sorted()
        XCTAssertFalse(clips.isEmpty)
        let transcriber = ParakeetTranscriber()
        try await transcriber.prepare { _ in }
        var report = ["Apple Intelligence: \(AppleIntelligenceCleanupAvailability.current)"]
        let clock = ContinuousClock()
        for clip in clips {
            let cleaner = AppleIntelligenceCleaner()
            var notes: [String] = []
            cleaner.onReport = { notes.append($0) }
            cleaner.prepare()
            let started = clock.now
            let heard = try await transcriber.transcribe(URL(fileURLWithPath: folder).appendingPathComponent(clip))
            let transcribed = clock.now
            let steps = await DictationPipeline(preferences: .init(style: .polished), language: "en-US")
                .run(heard, refine: { await cleaner.clean($0) ?? $0 })
            let expected = try String(
                contentsOf: URL(fileURLWithPath: folder).appendingPathComponent(clip).deletingPathExtension().appendingPathExtension("txt"),
                encoding: .utf8
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertEqual(steps.formatted, expected, "\(clip), heard as: \(heard)")
            report.append("""
                \(clip) [speech \(transcribed - started), cleanup \(clock.now - transcribed)]
                  heard:    \(heard)
                  inserted: \(steps.formatted)
                  \(notes.joined(separator: " | "))
                """)
        }
        print("LOCALFLOW-CLIPS\n\(report.joined(separator: "\n"))\nLOCALFLOW-CLIPS-END")
    }
}
