// Donny t6349u / t6357u (round 7): a minimized Open Lounge room is a small floating window over the real app (Google
// Meet / Daily SDK minimized-tile style): their live video, or their avatar with their name and the running timer
// ("Reconnecting…" while this phone's own connection rejoins). Draggable (the shell moves this window's host view and
// snaps it to the nearer side), a tap anywhere on it brings the full room back, and the red button ends the call.
// Display only: the room's media keeps flowing (the engine and its views are untouched; this tile just hosts the same
// remote video view). The window is sized by its host (ShellViewController), so the app around it stays touchable.
// Never the deleted t6333u green in-call bar (see the G23 gate for its banned text).
import SwiftUI
import OLCallCore

struct MiniCallWindow: View {
    @ObservedObject var call: CallController
    static let size = CGSize(width: 120, height: 176)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: { call.minimize(false) }) {
                ZStack(alignment: .bottom) {
                    tile
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                    VStack(spacing: 1) {
                        Text(firstName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        if !status.isEmpty {
                            Text(status)
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundColor(.white.opacity(0.85))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .accessibilityIdentifier("call-mini-status")
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 8)
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Return to the call with \(call.peerName)")
            .accessibilityValue(status)
            .accessibilityIdentifier("call-mini-window")

            Button(action: { call.end() }) {
                CallGlyph(name: "ol_call_end", size: 14)
                    .foregroundColor(.white)
                    .frame(width: 30, height: 30)
                    .background(OLColor.end)
                    .clipShape(Circle())
                    .frame(width: 44, height: 44) // 44 pt touch target
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End call")
            .accessibilityIdentifier("call-mini-end")
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.15), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    private var firstName: String {
        call.peerName.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? call.peerName
    }

    /// Timer / "Reconnecting… · m:ss" / "<name> left · waiting" — the same words as the full call screen.
    private var status: String { call.statusText }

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
                // never an empty box (153 screenshots A/C): their photo or initials, dimmed while they are away
                Avatar(name: call.peerName, photoURL: call.peerPhoto, size: 56)
                    .opacity(call.peerGone || call.selfRejoining ? 0.55 : 1)
                    .saturation(call.peerGone ? 0 : 1)
                    .padding(.bottom, 28)
                    .allowsHitTesting(false)
            }
        }
    }
}
