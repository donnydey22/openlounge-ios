import XCTest
@testable import OLCallCore

final class OLStageLayoutTests: XCTestCase {
    private func of(_ rv: Bool, _ cam: Bool, muted: Bool = false, live: Bool = true, card: Bool = false) -> OLStageLayout {
        OLStageLayout.of(live: live, card: card, remoteVideoOn: rv, cameraOn: cam, remoteMuted: muted)
    }
    func testTheirCamOnMineOn() { XCTAssertEqual(of(true, true), OLStageLayout(big: .theirVideo, pip: .myCamera, muteBadge: false)) }
    func testTheirCamOffMineOn_avatarTileWithMyPip() { XCTAssertEqual(of(false, true), OLStageLayout(big: .theirAvatar, pip: .myCamera, muteBadge: false)) }
    func testTheirCamOnMineOff_cameraOffTileNotBlack() { XCTAssertEqual(of(true, false), OLStageLayout(big: .theirVideo, pip: .myCameraOff, muteBadge: false)) }
    func testBothOff_avatarScreen() { XCTAssertEqual(of(false, false), OLStageLayout(big: .theirAvatar, pip: .none, muteBadge: false)) }
    func testMuteBadge() { XCTAssertTrue(of(true, true, muted: true).muteBadge); XCTAssertTrue(of(false, false, muted: true).muteBadge) }
    func testNotLive_absentOrWaiting_avatarOnly() { XCTAssertEqual(of(true, true, muted: true, live: false), OLStageLayout(big: .theirAvatar, pip: .none, muteBadge: false)) }
    func testEndCard() { XCTAssertEqual(of(true, true, card: true).pip, .none) }

    private func scr(link: Bool, frame: Bool, rv: Bool = true, view: Bool = true) -> OLStageScreen {
        OLStageLayout.screen(live: true, card: false, remoteVideoOn: rv, link: link, remoteFrame: frame,
                             cameraOn: true, remoteMuted: false, hasRemoteView: view)
    }
    /// Round 6 C: the link rule (avatar until the first frame) must never hide the surface that produces that frame.
    func testLinkAwaitingFirstFrame_remoteSurfaceStaysMountedUnderAvatar() {
        let waiting = scr(link: true, frame: false)
        XCTAssertEqual(waiting.layout.big, .theirAvatar)
        XCTAssertTrue(waiting.remoteUnderAvatar)
        let rendered = scr(link: true, frame: true)
        XCTAssertEqual(rendered.layout.big, .theirVideo)
        XCTAssertFalse(rendered.remoteUnderAvatar)
        XCTAssertEqual(scr(link: false, frame: false).layout.big, .theirVideo) // ring accept: their video at once
    }
    func testCameraOffOrNoView_nothingMountedUnderAvatar() {
        XCTAssertFalse(scr(link: true, frame: false, rv: false).remoteUnderAvatar)
        XCTAssertFalse(scr(link: true, frame: false, view: false).remoteUnderAvatar)
    }
    /// Deadlock model of the b149-b151 bug: frames are only counted while mounted, and the stage only flips after a frame.
    func testNoDeadlock_firstFrameReachableForEveryJoinPath() {
        for link in [true, false] {
            var remoteFrame = false
            for _ in 0..<3 {
                let s = scr(link: link, frame: remoteFrame)
                if s.layout.big == .theirVideo || s.remoteUnderAvatar { remoteFrame = true }
            }
            XCTAssertTrue(remoteFrame, "link=\(link): the first remote frame must be reachable")
            XCTAssertEqual(scr(link: link, frame: remoteFrame).layout.big, .theirVideo)
        }
    }
    /// t6346u static gate: the deleted inline 6df11d9 gate / helper must not come back in the call screen.
    func testDeletedRemoteFrameGateStaysDeleted() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("App/UI/CallScreen.swift"), encoding: .utf8)
        XCTAssertFalse(src.contains("call.remoteFrame)"), "inline first-frame gate is back in CallScreen")
        XCTAssertFalse(src.contains("!call.link ||"), "inline first-frame gate is back in CallScreen")
        XCTAssertFalse(src.contains("mountRemoteUnderAvatar"))
        XCTAssertTrue(src.contains("OLStageLayout.screen("))
        // t6349u mini window: same rule, no inline gate; End is instant (no end card)
        let mini = try String(contentsOf: root.appendingPathComponent("App/UI/MiniCallWindow.swift"), encoding: .utf8)
        XCTAssertTrue(mini.contains("OLStageLayout.screen("))
        XCTAssertFalse(mini.contains("call.remoteFrame)"))
        XCTAssertFalse(mini.contains("Tap to return"))
        let ctl = try String(contentsOf: root.appendingPathComponent("App/Calls/CallController.swift"), encoding: .utf8)
        XCTAssertFalse(ctl.contains("endedCard"), "the end card stays deleted (t6349u)")
        XCTAssertTrue(ctl.contains("func end() {\n        let id = callId\n        finish()"), "End clears the UI first")
        let center = try String(contentsOf: root.appendingPathComponent("App/Calls/CallCenter.swift"), encoding: .utf8)
        XCTAssertFalse(center.contains("ringback is the page's own"), "stale pre-round-6 ringback note")
        // t6350u: the server's call:peer (End = left, app kill / network loss = offline) flips the remaining side to a
        // waiting state with a dimmed avatar and no timer; rejoin flips back
        XCTAssertTrue(ctl.contains("peerDropped = !present && !left"))
        // round 7 (t6357u): the same call also passes this phone's own rejoin, which outranks the peer words
        XCTAssertTrue(ctl.contains("peerDropped: peerDropped, selfRejoining: selfRejoining, secs: secs)"))
        // round 7: the mini window is never an empty box (avatar + name + status) and has its own End
        XCTAssertTrue(mini.contains("Avatar(name: call.peerName"))
        XCTAssertTrue(mini.contains("call.end()"))
        XCTAssertTrue(mini.contains("Text(firstName)"))
        // round 7: native minimize tells the page (the 153 black screen)
        XCTAssertTrue(ctl.contains("\"type\": \"call:minimize\""))
        XCTAssertTrue(src.contains(".opacity(call.peerGone ? 0.45 : 1)"))
    }
}
