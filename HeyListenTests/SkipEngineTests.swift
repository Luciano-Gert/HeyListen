import Testing
import Foundation
@testable import HeyListen

actor SeekRecorder {
    private var calls: [Double] = []

    func record(_ value: Double) {
        calls.append(value)
    }

    func getCalls() -> [Double] {
        return calls
    }

    func count() -> Int {
        return calls.count
    }

    /// Waits (up to `timeout`) until at least `n` seeks were recorded — robust against a busy machine,
    /// unlike a fixed short sleep.
    func waitForCount(_ n: Int, timeout: TimeInterval = 2.0) async {
        let deadline = Date().addingTimeInterval(timeout)
        while calls.count < n && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}

@MainActor
struct SkipEngineTests {
    @Test func testSkipTriggeringAtBoundary() async {
        let engine = SkipEngine()
        let recorder = SeekRecorder()

        engine.onPerformSeek = { target in
            await recorder.record(target)
        }

        let segment = SponsorSegment(start: 15.0, end: 30.0, category: "sponsor", actionType: "skip", uuid: "seg-1")
        engine.setSegments([segment], for: "vid-1")

        // Before segment -> no skip
        engine.evaluatePlayback(currentTime: 10.0, duration: 100.0, isPlaying: true, offset: 0.0)
        let countBefore = await recorder.count()
        #expect(countBefore == 0)

        // At segment start -> triggers seek to end (30.0)
        engine.evaluatePlayback(currentTime: 15.0, duration: 100.0, isPlaying: true, offset: 0.0)
        await recorder.waitForCount(1)
        let calls = await recorder.getCalls()
        #expect(calls.count == 1)
        #expect(calls.first == 30.0)
    }

    @Test func testOffsetApplication() async {
        let engine = SkipEngine()
        let recorder = SeekRecorder()
        engine.onPerformSeek = { target in
            await recorder.record(target)
        }

        let segment = SponsorSegment(start: 20.0, end: 40.0, category: "sponsor", actionType: "skip", uuid: "seg-offset")
        engine.setSegments([segment], for: "vid-offset")

        // Offset of +0.5s
        engine.evaluatePlayback(currentTime: 20.0, duration: 100.0, isPlaying: true, offset: 0.5)
        await recorder.waitForCount(1)
        let calls = await recorder.getCalls()
        #expect(calls.count == 1)
        #expect(calls.first == 40.5)
    }

    @Test func testNoReSkipLoops() async {
        let engine = SkipEngine()
        let recorder = SeekRecorder()
        engine.onPerformSeek = { target in
            await recorder.record(target)
        }

        let segment = SponsorSegment(start: 10.0, end: 20.0, category: "sponsor", actionType: "skip", uuid: "seg-loop")
        engine.setSegments([segment], for: "vid-loop")

        // First hit -> skips to 20.0
        engine.evaluatePlayback(currentTime: 10.0, duration: 100.0, isPlaying: true, offset: 0.0)
        await recorder.waitForCount(1)
        #expect(await recorder.count() == 1)

        // TV reports 10.5 or 12.0 due to seek latency before jump finishes
        engine.evaluatePlayback(currentTime: 10.5, duration: 100.0, isPlaying: true, offset: 0.0)
        engine.evaluatePlayback(currentTime: 12.0, duration: 100.0, isPlaying: true, offset: 0.0)
        try? await Task.sleep(nanoseconds: 150_000_000)  // give a (wrong) second seek time to happen

        // Must NOT trigger another seek
        #expect(await recorder.count() == 1)
    }

    @Test func testManualBackwardScrubReArmsSegment() async {
        let engine = SkipEngine()
        let recorder = SeekRecorder()
        engine.onPerformSeek = { target in
            await recorder.record(target)
        }

        let segment = SponsorSegment(start: 50.0, end: 70.0, category: "sponsor", actionType: "skip", uuid: "seg-scrub")
        engine.setSegments([segment], for: "vid-scrub")

        // First pass -> skips
        engine.evaluatePlayback(currentTime: 50.0, duration: 200.0, isPlaying: true, offset: 0.0)
        await recorder.waitForCount(1)
        #expect(await recorder.count() == 1)

        // User scrubs back to 20.0 (< 50 - 2.0)
        engine.evaluatePlayback(currentTime: 20.0, duration: 200.0, isPlaying: true, offset: 0.0)

        // Playing forward and hitting 50.0 again -> MUST trigger skip again!
        engine.evaluatePlayback(currentTime: 50.0, duration: 200.0, isPlaying: true, offset: 0.0)
        await recorder.waitForCount(2)
        #expect(await recorder.count() == 2)
    }
}
