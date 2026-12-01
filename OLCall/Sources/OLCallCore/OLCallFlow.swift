// BaoTime binding (Donny, Nov 19 2026): every iOS call surface (CallScreen, MiniBar, CallKit) is driven ONLY by the
// call server's seven-state lifecycle (olcall/server/states.go, {t:"call:state"}), the iOS twin of Android's
// NativeCallFlow.kt. Page call:* messages carry metadata only (name, photo, video). The server is the single writer;
// this maps its snapshot to a surface and never advances state itself.
//
//   idle        -> no surface
//   ringing     -> ringing     "Ringing…"
//   answering   -> answering   "Waiting for <first name>…" (in-room UI; no standalone Connecting screen, Donny 12:54 MST Nov 29)
//   joining_url -> joining     "Joining…"   (link door, no Ringing)
//   connecting  -> connecting  "Waiting for <first name>…" (in-room UI)
//   in_room     -> active      timer        (InRoom internally, the active layout on screen)
//   terminal    -> failed (reason failed: failure banner + Call again) or ended (reason text)
import Foundation

public enum OLCallFlow {
    /// DM video entry uses the page's existing call:link -> call:join/ring socket sequence. NativeMedia only supplies
    /// device connectivity and this common bounded retry policy; it never creates a second signaling client.
    public static let entryRetryDelaysMs = [300, 1000, 2000]
    public static let entryOfflineMessage = "You're offline"

    public enum Screen: String, CaseIterable { case ringing, answering, joining, connecting, active, ended, failed }

    /// Meet-style room (Donny 12:54 MST Nov 29 2026): every live call surface — the DM header video caller from the first
    /// tap (ringing), the accepted callee (answering / connecting) and both link doors (joining) — IS the in-room UI:
    /// self-view, the full control row, waiting/ringing words in the room. There is no separate pre-room
    /// "Connecting…" card. Display only: the server lifecycle and every transition stay exactly as they were.
    public static func inRoomUI(_ s: Screen?) -> Bool {
        switch s {
        case .ringing, .answering, .joining, .connecting, .active: return true
        case .ended, .failed, .none: return false
        }
    }

    /// Caller banner (Donny t6315u/t6316u/t6317u, Nov 29 2026, after the IPA 149 phone test): the DM header VIDEO caller
    /// gets the same FaceTime-style drop-down banner the callee gets, over whatever screen they are on, while this leg
    /// waits silently in the pre-seeded room. No call screen and no "Connecting…" until the server says in_room (both legs
    /// up); then straight into the Meet-style room. Display only: the server FSM is unchanged. The page marks the header
    /// tap (call:answering ring:true) and reports the ring (call:ringOut). ➕ / shared-link joins never carry ring:true.
    /// Same policy as Android NativeCallFlow.RingOut.
    public enum RingOut: Equatable { case pending, ringing, accepted }

    /// call:ringOut state -> phase; nil = no banner (none / cancelled: the plain room). Outcomes: ringOutEndText.
    public static func ringOutPhase(_ wire: String, current: RingOut?) -> RingOut? {
        switch wire {
        case "ringing": return .ringing
        case "accepted": return .accepted
        case "none", "cancelled": return nil
        default: return current
        }
    }

    /// The banner replaces the call screen until in_room. A failure still gets the full failure screen (Call again).
    /// Donny t6318u/t6319u ("her video is the room pre-seeded link"): after in_room the banner stays until the callee's
    /// first video frame (or `ringOutFrameHold`), so Accept opens the room on her live video with no placeholder or
    /// connecting step in between. `frameReady` = that first frame (or the cap) arrived. Same as Android.
    public static func ringOutBanner(_ r: RingOut?, _ s: Screen?, failed: Bool, frameReady: Bool = true) -> Bool {
        r != nil && !failed && !(s == .active && frameReady)
    }

    /// Longest the caller banner waits in in_room for the callee's first frame before opening the room anyway.
    public static let ringOutFrameHold: TimeInterval = 2.5

    public static func ringOutEndText(_ wire: String, peer: String) -> String? {
        switch wire {
        case "missed": return "No answer"
        case "declined":
            let first = peer.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
            return "\(first.isEmpty ? "They" : first) declined"
        default: return nil
        }
    }

    /// Banner subtitle: "Ringing…" until Accept, "Joining…" until in_room, then the ring's end words if it ended.
    public static func ringOutStatus(_ r: RingOut?, _ s: Screen?, reason: OLCallLifecycle.Reason?, endText: String?) -> String {
        if let endText { return endText }
        if s == .ended { return endedText(reason) }
        return r == .accepted || s == .active ? "Joining…" : "Ringing…"
    }

    /// BaoTime tints, same values as web calls.module.css tint_* and Android NativeCallFlow.Tone (0xRRGGBB).
    public enum Tone: Equatable {
        case initiating, connected, failed, ended
        public var from: UInt32 {
            switch self { case .initiating: return 0x4338CA; case .connected: return 0x0284C7; case .failed: return 0x7F1D1D; case .ended: return 0x1E293B }
        }
        public var to: UInt32 {
            switch self { case .initiating: return 0x7C3AED; case .connected: return 0x059669; case .failed: return 0xB91C1C; case .ended: return 0x334155 }
        }
    }

    public static func screen(for l: OLCallLifecycle) -> Screen? {
        switch l.state {
        case .idle: return nil
        case .ringing: return .ringing
        case .answering: return .answering
        case .joiningUrl: return .joining
        case .connecting: return .connecting
        case .inRoom: return .active
        case .terminal: return l.reason == .failed ? .failed : .ended
        }
    }

    /// A call link whose own leg is up while the server still says connecting (the other person has not joined):
    /// "Waiting for <first name>…", the same words as the web page and Android (t6093u).
    public static func statusText(_ s: Screen?, reason: OLCallLifecycle.Reason? = nil, waitingLink: Bool, peer: String,
                                  peerPresent: Bool = false, peerLeft: Bool = false, remoteFrame: Bool = false,
                                  peerDropped: Bool = false, selfRejoining: Bool = false, secs: Int = 0) -> String {
        // Round 7 (t6357u, Daily style): THIS phone's own leg is rejoining a room it was already in. Never the
        // first-join "Waiting for <name>…" (the 153 screenshot B) and never a blank: "Reconnecting…" with the running timer.
        if selfRejoining { return reconnectingText(secs) }
        // Donny t6350u: they ended (left) or their app / network went away (server offline notice, dropped): a clear
        // waiting state, the timer stops, the room stays live so they can rejoin (their return flips back).
        if waitingLink && !peerPresent {
            if peerLeft { return "\(firstName(peer)) left · waiting" }
            if peerDropped { return "\(firstName(peer)) disconnected · waiting" }
            return waitingFor(peer)
        }
        // Only in the server's in_room (both legs up) is the other person really there before their first frame.
        // Pre-room this phone's own leg coming up is not the peer (IPA 149: "Connecting video…" while still ringing).
        // Donny t6318u "no more connecting video ever": present before their first frame = their photo tile, no words.
        if awaitingFirstFrame(s, waitingLink: waitingLink, peerPresent: peerPresent, remoteFrame: remoteFrame) { return "" }
        // in-room waiting words for an accepted ring or a link door whose own leg is not up yet (never "Connecting…")
        if s == .answering || s == .joining || s == .connecting { return waitingFor(peer) }
        return statusText(s, reason: reason)
    }

    /// The other person is in the room but their first video frame has not been drawn: avatar tile, no status text.
    public static func awaitingFirstFrame(_ s: Screen?, waitingLink: Bool, peerPresent: Bool, remoteFrame: Bool) -> Bool {
        waitingLink && peerPresent && !remoteFrame && s == .active
    }

    private static func firstName(_ peer: String) -> String {
        let first = peer.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? "they" : first
    }

    public static func waitingFor(_ peer: String) -> String {
        let first = peer.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        return "Waiting for \(first.isEmpty ? "them" : first)…"
    }

    public static func statusText(_ s: Screen?, reason: OLCallLifecycle.Reason? = nil) -> String {
        switch s {
        case .ringing: return "Ringing…"
        case .answering, .connecting, .joining: return "Joining…"
        case .failed: return "Call failed"
        case .ended: return endedText(reason)
        case .active, .none: return ""
        }
    }

    public static func endedText(_ r: OLCallLifecycle.Reason?) -> String {
        switch r {
        case .declined: return "Declined"
        case .missed: return "No answer"
        case .expired: return "Link expired"
        case .cancelledByConfig: return "Call cancelled"
        case .failed: return "Call failed"
        case .disconnected, .completed, .none: return "Call ended"
        }
    }

    public static func tone(_ s: Screen?) -> Tone {
        switch s {
        case .active: return .connected
        case .failed: return .failed
        case .ended: return .ended
        default: return .initiating
        }
    }

    /// Avatar rings: slow pulse while ringing, fast while answering / joining / connecting, none otherwise (ms).
    public static func pulseMs(_ s: Screen?) -> Int {
        switch s {
        case .ringing: return 2400
        // in-room states do not pulse like a pre-room card (only the outgoing ring does)
        case .answering, .joining, .connecting: return 0
        default: return 0
        }
    }

    public static func timer(_ sec: Int) -> String { String(format: "%d:%02d", sec / 60, sec % 60) }

    /// Own-leg rejoin status (round 7): the timer keeps running under the words so the call never looks restarted.
    public static func reconnectingText(_ secs: Int) -> String { secs > 0 ? "Reconnecting… · \(timer(secs))" : "Reconnecting…" }

    /// Round 7: how long this phone holds "Reconnecting…" for its own leg before the failure screen (Call again).
    /// Matches the web CALL_RECONNECT_GRACE_MS (45 s), which is also the server's reconnect grace.
    public static let selfRejoinHold: TimeInterval = 45

    /// Own leg rejoining = a call link room whose media this phone already had, now without its media leg.
    public static func selfRejoining(link: Bool, hadMedia: Bool, engineUp: Bool, failed: Bool, visible: Bool) -> Bool {
        link && hadMedia && !engineUp && !failed && visible
    }

    /// CallKit (the system banner outside the app), from the same frames.
    public enum CallKitAction: Equatable {
        case none
        case startedConnecting
        case connected
        case ended(EndReason)
    }
    /// Mirrors CXCallEndedReason without importing CallKit into the pure core.
    public enum EndReason: Equatable { case failed, remoteEnded, unanswered }

    public static func callKit(for l: OLCallLifecycle) -> CallKitAction {
        switch l.state {
        case .idle, .ringing: return .none
        case .answering, .joiningUrl, .connecting: return .startedConnecting
        case .inRoom: return .connected
        case .terminal:
            switch l.reason {
            case .failed: return .ended(.failed)
            case .missed, .expired: return .ended(.unanswered)
            default: return .ended(.remoteEnded)
            }
        }
    }

    /// Native -> page (Donny t6054u, same as Android NativeCallFlow.pageStateJson): the seven server-frame states
    /// pushed back to the page as openlounge:native-call {type:"call:native-state", callId, state, reason?, seq}.
    /// Idle is never sent; terminal failed is Failed, every other terminal reason is Terminal (reason carried).
    public enum PageState: String, CaseIterable {
        case ringing = "Ringing", answering = "Answering", joiningUrl = "JoiningUrl", connecting = "Connecting"
        case active = "Active", failed = "Failed", terminal = "Terminal"
    }

    public static func pageState(for l: OLCallLifecycle) -> PageState? {
        switch l.state {
        case .idle: return nil
        case .ringing: return .ringing
        case .answering: return .answering
        case .joiningUrl: return .joiningUrl
        case .connecting: return .connecting
        case .inRoom: return .active
        case .terminal: return l.reason == .failed ? .failed : .terminal
        }
    }

    public static func pageDetail(callId: String, _ l: OLCallLifecycle) -> [String: Any]? {
        guard let ps = pageState(for: l), !callId.isEmpty else { return nil }
        var d: [String: Any] = ["type": "call:native-state", "callId": callId, "state": ps.rawValue, "seq": l.seq]
        if let r = l.reason { d["reason"] = r.rawValue }
        return d
    }
}
