// Donny t6349u (Nov 30 2026): a minimized Open Lounge room is a small floating, draggable window over the app — their
// video (or their avatar while their camera is off / before the first frame). Tapping it restores the full room.
// Display only: the room's media keeps flowing (the engine and its views are untouched; this tile just hosts the same
// remote video view). Never the deleted t6333u green in-call bar (see the G23 gate for its banned text).
import SwiftUI
import OLCallCore

struct MiniCallWindow: View {
    @ObservedObject var call: CallController
    @State private var offset: CGSize = .zero
    @State private var drag: CGSize = .zero
    private let size = CGSize(width: 112, height: 160)

    var body: some View {
        GeometryReader { geo in
            tile
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.15), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                .offset(x: clampX(offset.width + drag.width, geo), y: clampY(offset.height + drag.height, geo))
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { drag = $0.translation }
                        .onEnded { v in
                            offset = CGSize(width: clampX(offset.width + v.translation.width, geo), height: clampY(offset.height + v.translation.height, geo))
                            drag = .zero
                        }
                )
                .onTapGesture { call.minimize(false) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Return to the call with \(call.peerName)")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("call-mini-window")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 12)
                .padding(.bottom, 96)
        }
    }

    /// The same first-frame rule as the full call screen (OLStageLayout.screen), never an inline copy of it.
    private var screen: OLStageScreen {
        OLStageLayout.screen(live: true, card: false, remoteVideoOn: call.remoteVideoOn, link: call.link,
                             remoteFrame: call.remoteFrame, cameraOn: call.cameraOn, remoteMuted: false,
                             hasRemoteView: call.remoteVideoView != nil)
    }

    @ViewBuilder private var tile: some View {
        if screen.layout.big == .theirVideo, let remote = call.remoteVideoView {
            VideoSurface(view: remote).allowsHitTesting(false)
        } else {
            ZStack {
                if screen.remoteUnderAvatar, let remote = call.remoteVideoView {
                    // not drawn yet: mounted (in a window) under the avatar so its first frame is counted
                    VideoSurface(view: remote).allowsHitTesting(false)
                }
                CallBackdrop(name: call.peerName, photoURL: call.peerPhoto)
            }
        }
    }

    // keep the window on screen (offset is measured from its bottom-trailing home position)
    private func clampX(_ x: CGFloat, _ geo: GeometryProxy) -> CGFloat { min(0, max(-(geo.size.width - size.width - 24), x)) }
    private func clampY(_ y: CGFloat, _ geo: GeometryProxy) -> CGFloat { min(0, max(-(geo.size.height - size.height - 120), y)) }
}
