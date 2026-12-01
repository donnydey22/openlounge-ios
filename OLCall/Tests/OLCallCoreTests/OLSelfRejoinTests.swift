// Round 7 (Donny t6357u): this phone's own leg rejoining reads "Reconnecting…" with the running timer (Daily style),
// never the first-join "Waiting for <name>…" (153 screenshot B, 2:29 PM) and never blank.
import XCTest
@testable import OLCallCore

final class OLSelfRejoinTests: XCTestCase {
    func testOwnRejoinIsReconnectingNotWaiting() {
        for s: OLCallFlow.Screen in [.answering, .joining, .connecting, .active] {
            let t = OLCallFlow.statusText(s, waitingLink: false, peer: "Keiko Tanaka", selfRejoining: true, secs: 192)
            XCTAssertEqual(t, "Reconnecting… · 3:12", "\(s)")
            XCTAssertFalse(t.contains("Waiting for"))
        }
        // before any second was counted the words stand alone
        XCTAssertEqual(OLCallFlow.statusText(.connecting, waitingLink: false, peer: "Keiko", selfRejoining: true), "Reconnecting…")
        // own rejoin outranks the peer-dropped words too (both legs look gone from here while this phone is offline)
        XCTAssertEqual(OLCallFlow.statusText(.connecting, waitingLink: true, peer: "Keiko", peerDropped: true, selfRejoining: true, secs: 5),
                       "Reconnecting… · 0:05")
    }

    func testFirstJoinStillWaits() {
        XCTAssertEqual(OLCallFlow.statusText(.joining, waitingLink: false, peer: "Keiko Tanaka"), "Waiting for Keiko…")
        XCTAssertEqual(OLCallFlow.statusText(.connecting, waitingLink: true, peer: "Keiko", peerDropped: true), "Keiko disconnected · waiting")
    }

    func testSelfRejoiningRule() {
        XCTAssertTrue(OLCallFlow.selfRejoining(link: true, hadMedia: true, engineUp: false, failed: false, visible: true))
        XCTAssertFalse(OLCallFlow.selfRejoining(link: true, hadMedia: false, engineUp: false, failed: false, visible: true), "first join")
        XCTAssertFalse(OLCallFlow.selfRejoining(link: true, hadMedia: true, engineUp: true, failed: false, visible: true), "back up")
        XCTAssertFalse(OLCallFlow.selfRejoining(link: false, hadMedia: true, engineUp: false, failed: false, visible: true), "1:1 ring")
        XCTAssertFalse(OLCallFlow.selfRejoining(link: true, hadMedia: true, engineUp: false, failed: true, visible: true))
        XCTAssertFalse(OLCallFlow.selfRejoining(link: true, hadMedia: true, engineUp: false, failed: false, visible: false))
        XCTAssertEqual(OLCallFlow.selfRejoinHold, 45)
    }

    func testNoBannedWords() {
        for secs in [0, 1, 61, 3600] {
            let t = OLCallFlow.reconnectingText(secs)
            XCTAssertFalse(t.contains("Connecting video"))
            XCTAssertFalse(t.contains("Tap to return"))
        }
    }
}
