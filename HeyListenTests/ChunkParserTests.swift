import Testing
import Foundation
@testable import HeyListen

struct ChunkParserTests {
    @Test func testParsesASCIIChunksAcrossMultipleLines() {
        let payload = "[[0,[\"c\",\"SID123\",\"\",8,0,12]],\n[1,[\"S\",\"GSESS456\"]]]\n"
        let framed = "\(payload.utf16.count)\n\(payload)"
        let parser = ChunkParser()
        let events = parser.push(Data(framed.utf8))

        #expect(events.count == 2)
        #expect(events[0].0 == 0)
        #expect(events[0].1 == .sessionID("SID123"))
        #expect(events[1].0 == 1)
        #expect(events[1].1 == .gSessionID("GSESS456"))
    }

    @Test func testParsesUTF16CharacterFramedMultiByteChunks() {
        // Contains Portuguese accented characters (UTF-8 byte length > UTF-16 code unit count)
        let devicesJSON = "[{\"type\":\"LOUNGE_SCREEN\",\"name\":\"Televisão da Sala (João)\"}]"
        let escapedDevices = devicesJSON.replacingOccurrences(of: "\"", with: "\\\"")
        let payload = "[[2,[\"loungeStatus\",{\"devices\":\"\(escapedDevices)\"}]]]\n"
        let framed = "\(payload.utf16.count)\n\(payload)"

        let parser = ChunkParser()
        let events = parser.push(Data(framed.utf8))

        #expect(events.count == 1)
        #expect(events[0].0 == 2)
        #expect(events[0].1 == .loungeStatus(screenOnline: true, screenName: "Televisão da Sala (João)"))
    }

    @Test func testParsesAutoplayUpNextAndPlaybackSpeedAndDisconnect() {
        let payload = "[[3,[\"autoplayUpNext\",{\"videoId\":\"nextVid99\"}]],[4,[\"onPlaybackSpeedChanged\",{\"playbackSpeed\":\"1.5\"}]],[5,[\"loungeScreenDisconnected\",{\"reason\":\"compromisedReceiver\"}]]]\n"
        let framed = "\(payload.utf16.count)\n\(payload)"

        let parser = ChunkParser()
        let events = parser.push(Data(framed.utf8))

        #expect(events.count == 3)
        #expect(events[0].1 == .autoplayUpNext(videoId: "nextVid99"))
        #expect(events[1].1 == .playbackSpeedChanged(1.5))
        #expect(events[2].1 == .screenDisconnected(reason: "compromisedReceiver"))
    }
}
