// Incoming-call overlay only: a slim top pill over the unchanged Open Lounge canvas.
// Accept / Decline remain CallController's existing same-link CallKit / page routes.
import SwiftUI
import OLCallCore

struct IncomingCallScreen: View {
    @ObservedObject var call: CallController

    var body: some View {
        CallBannerPill(name: call.peerName.isEmpty ? "Incoming call" : call.peerName, photoURL: call.peerPhoto,
                       glyph: call.video ? "video.fill" : "phone.fill",
                       subtitle: call.video ? "Open Lounge video call" : "Open Lounge audio call") {
            // FaceTime order: red X left, green checkmark right.
            bannerButton(glyph: "xmark", label: "Decline", color: OLColor.decline) { call.decline() }
            bannerButton(glyph: "checkmark", label: "Accept", color: OLColor.accept) { call.accept() }
        }
        .accessibilityIdentifier("incoming-call")
    }
}

/// Caller side of the same banner (Donny t6315u-t6317u, Nov 29 2026): the DM header VIDEO caller sees this pill over the
/// chat — callee name and photo, "Ringing…", one red End — while this leg waits silently in the pre-seeded room. No call
/// screen and no "Connecting…" until the server's in_room; then CallLayer swaps to the Meet-style CallScreen.
struct OutgoingCallBanner: View {
    @ObservedObject var call: CallController

    var body: some View {
        CallBannerPill(name: call.peerName, photoURL: call.peerPhoto, glyph: "video.fill",
                       subtitle: OLCallFlow.ringOutStatus(call.ringOut, call.screen, reason: call.lifecycle?.reason, endText: call.ringOutEnd)) {
            if !call.ringOutEnded && call.screen != .ended {
                bannerButton(glyph: "phone.down.fill", label: "End call", color: OLColor.decline) { call.end() }
            }
        }
        .accessibilityIdentifier("outgoing-call")
    }
}

/// The one FaceTime-style drop-down pill (incoming and outgoing): 48pt avatar, name, glyph + subtitle, trailing buttons.
struct CallBannerPill<Buttons: View>: View {
    let name: String
    let photoURL: URL?
    let glyph: String
    let subtitle: String
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack {
            HStack(spacing: 10) {
                Avatar(name: name, photoURL: photoURL, size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Image(systemName: glyph)
                            .font(.system(size: 10))
                            .accessibilityHidden(true)
                        Text(subtitle)
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    .foregroundColor(.white.opacity(0.65))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                buttons()
            }
            .padding(12)
            .background(Color(hex: 0x1C1C1E).opacity(0.72))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            Spacer()
        }
    }
}

private func bannerButton(glyph: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: glyph)
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .background(color)
            .clipShape(Circle())
    }
    .accessibilityLabel(label)
}
