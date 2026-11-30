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

    /// Round 6 C (Donny t6339u, 5:43 AM MST Nov 30: Keiko's Pixel video never showed on the iPhone): the ONE rule
    /// for the call screen, replacing the inline 6df11d9 gate (`remoteVideoOn && (!link || remoteFrame)` in CallScreen).
    /// A link room keeps their avatar up until the first remote frame, but the iOS frame counter (OLVideoView's display
    /// link) only runs while the remote surface is in a window -- the old gate never mounted it, so no frame was ever
    /// counted (b149-b151 deadlock: iOS video_fps in=0 while olcall forwarded 33k video packets). So while their camera
    /// is on and no frame has been drawn yet, the remote surface is mounted UNDER the opaque avatar backdrop; the first
    /// frame flips the stage to their video. Every join path (ring accept, link join, posted room) uses this. Pure; unit-tested.
    public static func screen(live: Bool, card: Bool, remoteVideoOn: Bool, link: Bool, remoteFrame: Bool,
                              cameraOn: Bool, remoteMuted: Bool, hasRemoteView: Bool) -> OLStageScreen {
        let awaitingFirstFrame = link && !remoteFrame
        let layout = of(live: live, card: card, remoteVideoOn: remoteVideoOn && !awaitingFirstFrame,
                        cameraOn: cameraOn, remoteMuted: remoteMuted)
        return OLStageScreen(layout: layout,
                             remoteUnderAvatar: hasRemoteView && remoteVideoOn && layout.big == .theirAvatar)
    }
}

/// What CallScreen draws: the stage layout, plus whether their (not yet drawn) video surface sits under the avatar.
public struct OLStageScreen: Equatable {
    public let layout: OLStageLayout
    public let remoteUnderAvatar: Bool
}
