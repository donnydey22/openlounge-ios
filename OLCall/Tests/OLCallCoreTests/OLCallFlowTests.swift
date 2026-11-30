// BaoTime binding: same mapping, wording, tones and pulses as Android NativeCallFlowTest.
import XCTest
@testable import OLCallCore

final class OLCallFlowTests: XCTestCase {
    private func lc(_ s: String, _ r: String? = nil, seq: Int = 1) -> OLCallLifecycle {
        var o: [String: Any] = ["callId": "c1", "leg": "a", "state": s, "seq": seq, "event": "e"]
        if let r { o["reason"] = r }
        return OLCallLifecycle.parse(o)!
    }

    func testSevenStatesMapToScreens() {
        XCTAssertNil(OLCallFlow.screen(for: lc("idle")))
        XCTAssertEqual(OLCallFlow.screen(for: lc("ringing")), .ringing)
        XCTAssertEqual(OLCallFlow.screen(for: lc("answering")), .answering)
        XCTAssertEqual(OLCallFlow.screen(for: lc("joining_url")), .joining)
        XCTAssertEqual(OLCallFlow.screen(for: lc("connecting")), .connecting)
        XCTAssertEqual(OLCallFlow.screen(for: lc("in_room")), .active)
        XCTAssertEqual(OLCallFlow.screen(for: lc("terminal", "failed")), .failed)
        for r in ["declined", "missed", "disconnected", "expired", "cancelled_by_config", "completed"] {
            XCTAssertEqual(OLCallFlow.screen(for: lc("terminal", r)), .ended, r)
        }
    }

    func testWordingMatchesAndroid() {
        XCTAssertEqual(OLCallFlow.statusText(.ringing), "Ringing…")
        XCTAssertEqual(OLCallFlow.statusText(.answering), "Joining…")
        XCTAssertEqual(OLCallFlow.statusText(.connecting), "Joining…")
        XCTAssertEqual(OLCallFlow.statusText(.joining), "Joining…")
        XCTAssertEqual(OLCallFlow.statusText(.active), "")
        XCTAssertEqual(OLCallFlow.statusText(nil), "")
        XCTAssertEqual(OLCallFlow.endedText(.declined), "Declined")
        XCTAssertEqual(OLCallFlow.endedText(.missed), "No answer")
        XCTAssertEqual(OLCallFlow.endedText(.expired), "Link expired")
        XCTAssertEqual(OLCallFlow.endedText(.cancelledByConfig), "Call cancelled")
        XCTAssertEqual(OLCallFlow.endedText(.failed), "Call failed")
        XCTAssertEqual(OLCallFlow.endedText(.completed), "Call ended")
        XCTAssertEqual(OLCallFlow.endedText(.disconnected), "Call ended")
        XCTAssertEqual(OLCallFlow.timer(65), "1:05")
    }

    func testHeaderEntryRecoveryPolicy() {
        XCTAssertEqual(OLCallFlow.entryRetryDelaysMs, [300, 1000, 2000])
        XCTAssertEqual(OLCallFlow.entryOfflineMessage, "You're offline")
        // The entry policy never manufactures a ring or a second room. Ringing still comes from the server snapshot.
        XCTAssertEqual(OLCallFlow.screen(for: lc("ringing")), .ringing)
        XCTAssertEqual(OLCallFlow.screen(for: lc("joining_url")), .joining)
    }

    func testActiveLinkStatusFollowsPresenceAndFirstFrame() {
        XCTAssertEqual(OLCallFlow.statusText(.active, waitingLink: true, peer: "Sam D", peerPresent: false), "Waiting for Sam…")
        XCTAssertEqual(OLCallFlow.statusText(.active, waitingLink: true, peer: "Sam D", peerPresent: false, peerLeft: true), "Sam left")
        XCTAssertEqual(OLCallFlow.statusText(.active, waitingLink: true, peer: "Sam D", peerPresent: true), "Connecting video…")
        XCTAssertEqual(OLCallFlow.statusText(.active, waitingLink: true, peer: "Sam D", peerPresent: true, remoteFrame: true), "")
        XCTAssertEqual(OLCallFlow.statusText(.connecting, waitingLink: true, peer: "Sam D"), "Waiting for Sam…")
    }

    /// R6-CALLERBANNER (Donny t6315u-t6317u): DM header video caller = drop-down banner until in_room.
    func testCallerBannerUntilInRoom() {
        for s: OLCallFlow.Screen? in [nil, .ringing, .answering, .joining, .connecting, .ended] {
            XCTAssertTrue(OLCallFlow.ringOutBanner(.pending, s, failed: false), "\(String(describing: s))")
            XCTAssertTrue(OLCallFlow.ringOutBanner(.ringing, s, failed: false))
            XCTAssertTrue(OLCallFlow.ringOutBanner(.accepted, s, failed: false))
        }
        XCTAssertFalse(OLCallFlow.ringOutBanner(.accepted, .active, failed: false)) // accept + both in the room -> room UI
        XCTAssertFalse(OLCallFlow.ringOutBanner(.ringing, .connecting, failed: true)) // failure keeps its screen
        XCTAssertFalse(OLCallFlow.ringOutBanner(nil, .connecting, failed: false)) // ➕ / shared link: no banner
        XCTAssertNil(OLCallFlow.ringOutPhase("none", current: .pending))
        XCTAssertNil(OLCallFlow.ringOutPhase("cancelled", current: .ringing))
        XCTAssertEqual(OLCallFlow.ringOutPhase("accepted", current: .ringing), .accepted)
        XCTAssertEqual(OLCallFlow.ringOutEndText("missed", peer: "Keiko 🦋"), "No answer")
        XCTAssertEqual(OLCallFlow.ringOutEndText("declined", peer: "Keiko 🦋"), "Keiko declined")
        XCTAssertNil(OLCallFlow.ringOutEndText("cancelled", peer: "Keiko"))
        for s: OLCallFlow.Screen? in [nil, .joining, .connecting] {
            let t = OLCallFlow.ringOutStatus(.ringing, s, reason: nil, endText: nil)
            XCTAssertEqual(t, "Ringing…"); XCTAssertFalse(t.contains("Connecting"))
            XCTAssertFalse(OLCallFlow.ringOutStatus(.accepted, s, reason: nil, endText: nil).contains("Connecting"))
        }
        XCTAssertEqual(OLCallFlow.ringOutStatus(.ringing, .ended, reason: .disconnected, endText: "No answer"), "No answer")
    }

    /// IPA 149 root cause: this phone's own leg up was taken as the peer being present -> "Connecting video…" pre-room.
    func testNoConnectingVideoBeforeInRoom() {
        for s: OLCallFlow.Screen in [.ringing, .answering, .joining, .connecting] {
            let t = OLCallFlow.statusText(s, waitingLink: true, peer: "Keiko 🦋", peerPresent: true)
            XCTAssertFalse(t.contains("Connecting"), "\(s): \(t)")
        }
    }

    func testTonesAndPulses() {
        XCTAssertEqual(OLCallFlow.tone(.ringing).from, 0x4338CA)
        XCTAssertEqual(OLCallFlow.tone(.active).to, 0x059669)
        XCTAssertEqual(OLCallFlow.tone(.failed).to, 0xB91C1C)
        XCTAssertEqual(OLCallFlow.tone(.ended).from, 0x1E293B)
        XCTAssertEqual(OLCallFlow.pulseMs(.ringing), 2400)
        XCTAssertEqual(OLCallFlow.pulseMs(.joining), 0)
        XCTAssertEqual(OLCallFlow.pulseMs(.connecting), 0)
        XCTAssertEqual(OLCallFlow.pulseMs(.active), 0)
    }

    func testCallKitFollowsTheSameFrames() {
        XCTAssertEqual(OLCallFlow.callKit(for: lc("ringing")), .none)
        XCTAssertEqual(OLCallFlow.callKit(for: lc("connecting")), .startedConnecting)
        XCTAssertEqual(OLCallFlow.callKit(for: lc("in_room")), .connected)
        XCTAssertEqual(OLCallFlow.callKit(for: lc("terminal", "failed")), .ended(.failed))
        XCTAssertEqual(OLCallFlow.callKit(for: lc("terminal", "missed")), .ended(.unanswered))
        XCTAssertEqual(OLCallFlow.callKit(for: lc("terminal", "expired")), .ended(.unanswered))
        XCTAssertEqual(OLCallFlow.callKit(for: lc("terminal", "completed")), .ended(.remoteEnded))
    }

    func testEveryGoldenFrameMapsWithoutLocalState() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "lifecycle", withExtension: "json", subdirectory: "Fixtures"))
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        for c in cases {
            for f in try XCTUnwrap(c["frames"] as? [[String: Any]]) {
                let l = try XCTUnwrap(OLCallLifecycle.parse(f))
                let s = OLCallFlow.screen(for: l)
                XCTAssertEqual(s == nil, l.state == .idle)
            }
        }
    }

    func testPushesSevenStatesToPage() {
        func l(_ s: OLCallLifecycle.State, _ r: OLCallLifecycle.Reason? = nil) -> OLCallLifecycle {
            OLCallLifecycle(callId: "c1", leg: "caller", state: s, reason: r, seq: 3, event: "e")
        }
        XCTAssertNil(OLCallFlow.pageDetail(callId: "c1", l(.idle)))
        XCTAssertEqual(OLCallFlow.pageState(for: l(.ringing)), .ringing)
        XCTAssertEqual(OLCallFlow.pageState(for: l(.answering)), .answering)
        XCTAssertEqual(OLCallFlow.pageState(for: l(.joiningUrl)), .joiningUrl)
        XCTAssertEqual(OLCallFlow.pageState(for: l(.connecting)), .connecting)
        XCTAssertEqual(OLCallFlow.pageState(for: l(.inRoom)), .active)
        XCTAssertEqual(OLCallFlow.pageState(for: l(.terminal, .failed)), .failed)
        for r in OLCallLifecycle.Reason.allCases where r != .failed {
            XCTAssertEqual(OLCallFlow.pageState(for: l(.terminal, r)), .terminal)
        }
        let d = OLCallFlow.pageDetail(callId: "c1", l(.terminal, .declined))!
        XCTAssertEqual(d["type"] as? String, "call:native-state")
        XCTAssertEqual(d["state"] as? String, "Terminal")
        XCTAssertEqual(d["reason"] as? String, "declined")
        XCTAssertEqual(d["seq"] as? Int64, 3)
        XCTAssertEqual(OLCallFlow.PageState.allCases.map(\.rawValue),
                       ["Ringing", "Answering", "JoiningUrl", "Connecting", "Active", "Failed", "Terminal"])
    }

    // Donny 12:54 MST Nov 29: no standalone "Connecting…" screen on any path; every live state is the in-room UI.
    func testNoConnectingScreenOnAnyPath() {
        for s in OLCallFlow.Screen.allCases {
            for link in [false, true] { for present in [false, true] {
                let t = OLCallFlow.statusText(s, waitingLink: link, peer: "Keiko Dey", peerPresent: present)
                XCTAssertNotEqual(t, "Connecting…", "\(s) link=\(link) present=\(present)")
            } }
            XCTAssertNotEqual(OLCallFlow.statusText(s), "Connecting…")
        }
        // header video: caller ringing, then the accepted callee's answering/connecting; links: joining/connecting
        XCTAssertEqual(OLCallFlow.statusText(.answering, waitingLink: false, peer: "Keiko Dey"), "Waiting for Keiko…")
        XCTAssertEqual(OLCallFlow.statusText(.connecting, waitingLink: false, peer: "Keiko Dey"), "Waiting for Keiko…")
        XCTAssertEqual(OLCallFlow.statusText(.joining, waitingLink: false, peer: "Keiko Dey"), "Waiting for Keiko…")
        XCTAssertEqual(OLCallFlow.statusText(.ringing, waitingLink: false, peer: "Keiko Dey"), "Ringing…")
    }

    func testEveryLiveStateLandsInRoomUI() {
        for s in [OLCallFlow.Screen.ringing, .answering, .joining, .connecting, .active] {
            XCTAssertTrue(OLCallFlow.inRoomUI(s), "\(s)")
            // the in-room stage: self-view PiP with the camera on, before any media
            let st = OLStageLayout.of(live: OLCallFlow.inRoomUI(s), card: false, remoteVideoOn: false, cameraOn: true, remoteMuted: false)
            XCTAssertEqual(st.pip, .myCamera, "\(s)")
        }
        for s in [OLCallFlow.Screen.ended, .failed] { XCTAssertFalse(OLCallFlow.inRoomUI(s)) }
        XCTAssertFalse(OLCallFlow.inRoomUI(nil))
        // the lifecycle mapping (FSM) is unchanged
        XCTAssertEqual(OLCallFlow.screen(for: lc("connecting")), .connecting)
    }
}
