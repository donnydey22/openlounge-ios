// Call stage display (t6106u): one rule for every surface, matching web CallOverlay (Chromium/Firefox pass) and
// Android NativeCallScreen: their video big while their camera is on, otherwise their avatar tile on the opaque
// stage; your camera in the PiP, the camera-off tile while it is off over their video (never a black box);
// the mute badge while their mic is off. Pure; unit-tested.
import Foundation

public struct OLStageLayout: Equatable {
    public enum Big: Equatable { case theirVideo, theirAvatar }
    public enum Pip: Equatable { case none, myCamera, myCameraOff }
    public let big: Big
    public let pip: Pip
    public let muteBadge: Bool

    /// - live: in the room (server in_room) with media; card: failed / end card.
    public static func of(live: Bool, card: Bool, remoteVideoOn: Bool, cameraOn: Bool, remoteMuted: Bool) -> OLStageLayout {
        guard live && !card else { return OLStageLayout(big: .theirAvatar, pip: .none, muteBadge: false) }
        let big: Big = remoteVideoOn ? .theirVideo : .theirAvatar
        let pip: Pip = cameraOn ? .myCamera : (remoteVideoOn ? .myCameraOff : .none)
        return OLStageLayout(big: big, pip: pip, muteBadge: remoteMuted)
    }

    /// Round 6 C (Donny t6339u, 5:43 AM MST Nov 30: Keiko's Pixel video never showed on the iPhone): a link room keeps
    /// the avatar up until the first remote frame, but the iOS frame counter (OLVideoView's display link) only runs
    /// while the remote surface is in a window — so an unmounted surface never counts a frame and the avatar never
    /// leaves (b149-b151 deadlock: iOS video_fps in=0 while olcall forwarded 33k video packets). Rule: whenever their
    /// camera is on but the stage still shows their avatar, the remote surface stays mounted UNDER the opaque avatar
    /// backdrop, so the renderer draws and the first frame flips the stage to their video. Pure; unit-tested.
    public static func mountRemoteUnderAvatar(stage: OLStageLayout, remoteVideoOn: Bool, hasRemoteView: Bool) -> Bool {
        hasRemoteView && remoteVideoOn && stage.big == .theirAvatar
    }
}
