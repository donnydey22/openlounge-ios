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

    /// Round 6 C: the link gate (avatar until the first frame) must never hide the surface that produces that frame.
    func testLinkAwaitingFirstFrame_remoteSurfaceStaysMountedUnderAvatar() {
        // link room, their camera on, no frame yet -> gated remoteVideoOn=false for the stage
        let waiting = of(false, true)
        XCTAssertEqual(waiting.big, .theirAvatar)
        XCTAssertTrue(OLStageLayout.mountRemoteUnderAvatar(stage: waiting, remoteVideoOn: true, hasRemoteView: true))
        // simulate: mounted surface renders -> first frame -> their video big; nothing hidden underneath any more
        let rendered = of(true, true)
        XCTAssertEqual(rendered.big, .theirVideo)
        XCTAssertFalse(OLStageLayout.mountRemoteUnderAvatar(stage: rendered, remoteVideoOn: true, hasRemoteView: true))
    }
    func testCameraOffOrNoView_nothingMountedUnderAvatar() {
        XCTAssertFalse(OLStageLayout.mountRemoteUnderAvatar(stage: of(false, true), remoteVideoOn: false, hasRemoteView: true))
        XCTAssertFalse(OLStageLayout.mountRemoteUnderAvatar(stage: of(false, true), remoteVideoOn: true, hasRemoteView: false))
    }
    /// Deadlock model of the b149-b151 bug: frames are only counted while mounted, and the stage only mounts after a frame.
    func testNoDeadlock_firstFrameReachableForEveryJoinPath() {
        for link in [true, false] {
            var remoteFrame = false
            for _ in 0..<3 {
                let s = OLStageLayout.of(live: true, card: false, remoteVideoOn: true && (!link || remoteFrame), cameraOn: true, remoteMuted: false)
                let mounted = s.big == .theirVideo || OLStageLayout.mountRemoteUnderAvatar(stage: s, remoteVideoOn: true, hasRemoteView: true)
                if mounted { remoteFrame = true }
            }
            XCTAssertTrue(remoteFrame, "link=\(link): the first remote frame must be reachable")
        }
    }
}
