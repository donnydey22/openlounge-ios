// CallController — the one state machine behind the iOS three-banner stack: the full CallScreen, the green
// MiniBar (in the app) and CallKit (outside the app). BaoTime binding (Donny, Nov 19 2026): the call server's
// seven-state lifecycle frames (OLTgcallsEngine .lifecycle, and the page's call:lifecycle relay) are the ONLY input
// that moves these surfaces, mapped by OLCallFlow exactly like Android NativeCallFlow. Page call:* messages carry
// metadata only (name, photo, video, mute, route). Buttons act through the page: mute -> "call:mute",
// end -> "call:hangup", Call again -> "call:retry"; the screen then waits for the server's next frame.
import Combine
import Foundation
import OLShellCore
import UIKit
import OLCallCore

final class CallController: ObservableObject {
    static let shared = CallController()

    weak var host: ShellHost?

    // call screen
    @Published private(set) var visible = false
    @Published private(set) var callId = ""
    @Published private(set) var peerName = ""
    @Published private(set) var peerPhoto: URL?
    /// "online" / "away", or nil when offline or unknown (101e00a Avatar hides the dot).
    @Published private(set) var peerPresence: String?
    @Published private(set) var video = false
    @Published private(set) var phase: OLCallPhase = .calling
    @Published private(set) var statusText = ""
    @Published var muted = false
    @Published private(set) var speakerOn = false
    @Published var cameraOn = false
    @Published var remoteVideoOn = false
    /// The other person's mic is off (their tgcalls audio state): web mute badge (t6106u).
    @Published var remoteMuted = false
    @Published var remoteVideoView: UIView?
    @Published var localVideoView: UIView?
    @Published private(set) var facingFront = true
    /// First-design network-failure chrome (ended overlay + the connect-on-this-network copy). Stays until Close.
    @Published private(set) var failed = false
    @Published private(set) var failedText = ""
    /// This phone's media leg reached the Pion server (tgcalls Established): enables Speaker / Mute. Not a state.
    @Published private(set) var engineUp = false
    /// Server-owned call lifecycle (olcall states.go). Read-only mirror: set only by observeLifecycle from the
    /// server's snapshot (seq-ordered), never computed or advanced here.
    @Published private(set) var lifecycle: OLCallLifecycle?
    /// The surface for that snapshot (OLCallFlow); nil until the first server frame (status stays blank).
    @Published private(set) var screen: OLCallFlow.Screen?
    /// Full call UI (row, timer, video, minimize) only while the server says in_room.
    var live: Bool { screen == .active }
    /// Meet-style: every non-terminal surface draws the in-room UI (OLCallFlow.inRoomUI). Media still starts on `live`.
    var inRoomUI: Bool { OLCallFlow.inRoomUI(screen) }
    /// DM header video caller (OLCallFlow.RingOut, Donny t6315u-t6317u): the drop-down banner over the chat instead of the
    /// call screen until the server says in_room. Set only from the page's ring flag / call:ringOut; display only.
    @Published private(set) var ringOut: OLCallFlow.RingOut?
    @Published private(set) var ringOutEnd: String?
    @Published private(set) var ringOutEnded = false
    /// What the call layer draws: the banner (true) or the call screen. Published for the host's touch-through frame.
    @Published private(set) var ringOutBanner = false
    private var ringOutIds: Set<String> = []
    private var ringOutLinger: DispatchWorkItem?
    private func refreshBanner() {
        // in_room holds the banner for her first frame (t6319u); releaseRingOut() ends the hold.
        let b = visible && OLCallFlow.ringOutBanner(ringOut, screen, failed: failed, frameReady: false)
        if ringOutBanner != b { ringOutBanner = b }
    }
    private var ringOutHold: DispatchWorkItem?
    /// Banner -> the Meet-style room: on the callee's first frame, or after OLCallFlow.ringOutFrameHold in in_room.
    private func releaseRingOut() {
        ringOutHold?.cancel(); ringOutHold = nil
        ringOut = nil; ringOutEnd = nil; ringOutIds.remove(callId)
        refreshBanner()
    }
    /// Latest frame per call, so a frame that lands before call:outgoing / answering is applied on begin.
    private var latest: [String: OLCallLifecycle] = [:]
    private var metadataPrune: [String: DispatchWorkItem] = [:]

    // incoming card (over App Lock only; otherwise CallKit or the page ring)
    @Published private(set) var incomingVisible = false
    @Published private(set) var peerPresent = false
    @Published private(set) var peerLeft = false
    /// t6350u: the server's offline notice (app kill / network loss, not an End): "<name> disconnected · waiting".
    @Published private(set) var peerDropped = false
    /// t6350u: the other person left or dropped while this phone stays in the live room → dimmed avatar, no timer.
    var peerGone: Bool { link && engineUp && !peerPresent && (peerLeft || peerDropped) }
    @Published private(set) var remoteFrame = false
    @Published var lockCovering = false
    private var incomingExpiry: DispatchWorkItem?
    private var incomingInvitationId: String?
    private var invitationIds: [String: String] = [:]

    var canToggleVideo: Bool { NativeMedia.shared.callId == callId && (phase == .connecting || phase == .active) }

    private var activeAt: Date?
    private var timer: Timer?
    private var presenceTimer: Timer?
    private var names: [String: (String, URL?, Bool)] = [:]

    // MARK: inputs

    func onPage(_ m: OLPageCallMessage, invitationId: String? = nil) {
        switch m {
        case let .incoming(id, name, video, photo, expiresAt):
            if let invitationId { invitationIds[id] = invitationId }
            names[id] = (name, photo.flatMap(Self.photoURL), video)
            show(incoming: id, expiresAtMs: expiresAt ?? 0, invitationId: invitationId)
        case let .outgoing(id, name, video, photo):
            if let invitationId { invitationIds[id] = invitationId }
            begin(id, name: name, photo: photo.flatMap(Self.photoURL), video: video)
        case let .answering(id, name, video, photo):
            if let invitationId { invitationIds[id] = invitationId }
            let n = names[id]
            begin(id, name: name.isEmpty ? (n?.0 ?? peerName) : name,
                  photo: photo.flatMap(Self.photoURL) ?? n?.1,
                  video: video || (n?.2 ?? false))
        case let .ended(id):
            // Ring completion is invitation-scoped; the durable room remains available.
            _ = OLIncomingBannerPolicy.transition(callId: id, action: .callerCancel)
            dismissIncomingFromServer(callId: id, invitationId: invitationId)
        case .connected:
            break // only the server's lifecycle frames move the active call surface
        case let .muted(m):
            muted = m
        case let .audioRoute(speaker):
            speakerOn = speaker
        case .ringbackStop:
            CallTones.shared.stopRingback(report: false) // the page took the ringback over (its watchdog)
        case .ringtonePrepare:
            break // tone cues for the page's own ringer; the call screen has no state for them
        }
    }

    func ringing(callId id: String, name: String, photo: String?, video: Bool) {
        names[id] = (name, photo.flatMap(Self.photoURL), video)
    }

    func answering(callId id: String, name: String, video: Bool, photo: String? = nil) {
        let n = names[id]
        begin(id, name: name.isEmpty ? (n?.0 ?? peerName) : name,
              photo: photo.flatMap(Self.photoURL) ?? n?.1, video: video)
    }

    func engineStarted(callId id: String, video: Bool) {
        if !visible || callId != id { begin(id, name: names[id]?.0 ?? peerName, photo: names[id]?.1, video: video) }
        cameraOn = video
        speakerOn = video
    }

    /// This phone's media leg reached the server (tgcalls Established). Not an answer and not first inbound media.
    func mediaConnected(callId id: String) {
        guard id == callId else { return }
        engineUp = true
        if hadMedia && rejoinWatch != nil { CallEvents.log("call_rejoined", ["callId": id]) }
        hadMedia = true
        rejoinWatch?.cancel(); rejoinWatch = nil
        tick()
    }

    /// Round 7 (Donny t6357u): this phone's media leg was up in this call link room. A later drop of its own leg is a
    /// rejoin ("Reconnecting…" over the avatar with the running timer), not a first join and not the failure screen.
    private var hadMedia = false
    private var rejoinWatch: DispatchWorkItem?
    var selfRejoining: Bool {
        OLCallFlow.selfRejoining(link: link, hadMedia: hadMedia, engineUp: engineUp, failed: failed, visible: visible)
    }
    /// NativeMedia asks before showing "The media connection ended": a link room this phone was in rejoins instead
    /// (the page's bounded link retry, and the server replacing the dead leg of the same user, NET-RJ).
    func holdsRejoin(callId id: String) -> Bool { id == callId && visible && link && hadMedia && !failed }

    private func startRejoinWatch() {
        guard selfRejoining, rejoinWatch == nil else { return }
        let id = callId
        CallEvents.log("call_self_rejoining", ["callId": id])
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.callId == id, self.selfRejoining else { return }
            self.rejoinWatch = nil
            CallEvents.log("call_rejoin_gave_up", ["callId": id, "afterSec": Int(OLCallFlow.selfRejoinHold)])
            self.showNetworkFailure("Connection lost. Try again.")
        }
        rejoinWatch = w
        DispatchQueue.main.asyncAfter(deadline: .now() + OLCallFlow.selfRejoinHold, execute: w)
    }

    /// Durable-room entry: the page marks a link join ("link": true on call:answering). Any ring is a
    /// separate invitation overlay; alone with this leg up, the status reads "Waiting for <first name>…".
    @Published private(set) var link = false
    private var linkIds: Set<String> = []
    func markLink(callId id: String, fromJSON raw: String) {
        guard let d = raw.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        if o["link"] as? Bool == true { linkIds.insert(id); if id == callId { link = true; tick() } }
        // Round 7 item 4: the link join is a CallKit call (keeps the app alive in the background, audio comes back
        // after an interruption). A header ring's CallKit call already exists from call:outgoing.
        if o["link"] as? Bool == true { CallCenter.shared.startLink(callId: id, name: names[id]?.0 ?? (id == callId ? peerName : "")) }
        if o["link"] as? Bool == true, o["ring"] as? Bool == true { ringOutIds.insert(id) } else { ringOutIds.remove(id) }
    }

    /// The single input of the three-banner stack: the server's lifecycle snapshot (engine leg socket, or the
    /// page's call:lifecycle relay of the backend call:state). Seq-ordered; stale and duplicate frames are dropped.
    func observeLifecycle(callId id: String, _ l: OLCallLifecycle, invitationId: String? = nil) {
        if l.state == .terminal,
           !OLIncomingBannerPolicy.dismisses(currentInvitation: invitationIds[id], terminalInvitation: invitationId) { return }
        guard !id.isEmpty, OLCallLifecycle.newer(latest[id], l) else { return }
        latest[id] = l
        CallCenter.shared.onLifecycle(callId: id, l, invitationId: invitationId) // CallKit banner, same frame
        if let d = OLCallFlow.pageDetail(callId: id, l) { host?.dispatchNativeCall(d) } // seven states back to the page
        if l.state == .terminal {
            if id == incomingCallId { dismissIncomingFromServer(callId: id, invitationId: invitationId) }
            metadataPrune[id]?.cancel()
            let prune = DispatchWorkItem { [weak self] in
                guard let self, self.callId != id || !self.visible else { return }
                self.latest[id] = nil
                self.names[id] = nil
                self.invitationIds[id] = nil
                self.linkIds.remove(id)
                self.metadataPrune[id] = nil
            }
            metadataPrune[id] = prune
            DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: prune)
        } else {
            metadataPrune[id]?.cancel()
            metadataPrune[id] = nil
        }
        guard visible, id == callId else { return } // applied on begin()
        apply(l)
    }

    private func apply(_ l: OLCallLifecycle) {
        lifecycle = l
        let s = OLCallFlow.screen(for: l)
        screen = s
        switch s {
        case .none: break
        case .ringing: setPhase(.calling)
        case .answering, .joining, .connecting: setPhase(.connecting)
        case .active:
            // Caller banner: Accept opens the pre-seeded room on her live video (t6319u): hold the banner for the first
            // remote frame (bounded), then straight into the room. No banner -> unchanged.
            if ringOut != nil {
                ringOutEnd = nil
                if remoteFrame { releaseRingOut() } else if ringOutHold == nil {
                    let id = callId
                    let w = DispatchWorkItem { [weak self] in
                        guard let self, self.callId == id, self.screen == .active, self.ringOut != nil else { return }
                        self.releaseRingOut()
                    }
                    ringOutHold = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + OLCallFlow.ringOutFrameHold, execute: w)
                }
            }
            setPhase(.active)
        case .failed: showNetworkFailure(CallPresence.failMsg)
        case .ended: showEndCard(l.reason)
        }
        refreshBanner()
    }

    /// Page call:ringOut {callId, state}: the header ring this tap started (ringing / accepted / declined / missed / none).
    func onRingOut(callId id: String, state: String) {
        guard visible, id == callId, ringOut != nil else { return }
        if let words = OLCallFlow.ringOutEndText(state, peer: peerName) { ringOutEnd = words }
        else { ringOut = OLCallFlow.ringOutPhase(state, current: ringOut) }
        // Round 6 B: the caller hears the marimba while it rings; every other state stops it.
        if state == "ringing" { CallTones.shared.startRingback(callId: id) } else { CallTones.shared.stopRingback() }
        if ringOut == nil { ringOutIds.remove(id) }
        refreshBanner()
    }

    /// Page call:ended for the banner's call: show the ring's end words briefly (FaceTime), or just go away on cancel.
    /// The server's terminal frame normally ends the surface; this bounded linger only removes the banner.
    func onPageEnded(callId id: String, reason: String?) {
        guard visible, id == callId, ringOutBanner else { return }
        ringOutLinger?.cancel()
        let words = OLCallFlow.ringOutEndText(reason ?? "", peer: peerName) ?? ringOutEnd
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.callId == id, self.ringOut != nil else { return }
            self.finish()
        }
        ringOutLinger = w
        guard let words else { DispatchQueue.main.async(execute: w); return }
        ringOutEnd = words
        ringOutEnded = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: w)
    }

    /// Mid-call media is reconnecting (this phone's engine, or the server `peer` frame for the other party).
    /// The status line shows "Reconnecting…" instead of the timer until it is back.
    private var reconnecting = false
    func setReconnecting(callId id: String, on: Bool) {
        guard id == callId, reconnecting != on else { return }
        reconnecting = on
        tick()
    }

    func engineEnded(callId id: String) {
        guard id == callId else { return }
        engineUp = false
        defer { startRejoinWatch(); tick() }
        remoteVideoView = nil
        localVideoView = nil
        remoteVideoOn = false
        remoteMuted = false
        peerPresent = false
        peerLeft = false
        peerDropped = false
        remoteFrame = false
        cameraOn = false
    }

    func dismissIncoming(callId id: String) {
        guard incomingCallId == id else { return }
        incomingExpiry?.cancel()
        incomingExpiry = nil
        incomingVisible = false
        incomingInvitationId = nil
    }

    private func dismissIncomingFromServer(callId id: String, invitationId: String?) {
        guard OLIncomingBannerPolicy.dismisses(currentInvitation: incomingInvitationId, terminalInvitation: invitationId) else { return }
        dismissIncoming(callId: id)
    }

    func setPeer(callId id: String, present: Bool, left: Bool = false) {
        guard id == callId else { return }
        let returned = present && !peerPresent
        // Round 6 A: a posted unique link room chimes when the other person joins (not the marimba / message sounds).
        if returned, visible, CallTones.isPostRoom(id) { CallTones.shared.playJoinChime() }
        if present != peerPresent || (!present && left != peerLeft) {
            // Round 7 item 5: the waiting state ("left · waiting" / "disconnected · waiting") and its end are logged
            CallEvents.log(present ? "call_peer_back" : (left ? "call_peer_left_waiting" : "call_peer_dropped_waiting"), ["callId": id])
        }
        peerPresent = present
        peerLeft = present ? false : left
        peerDropped = !present && !left
        if !present || returned { remoteFrame = false }
        if !present { remoteVideoView = nil; remoteVideoOn = false }
        tick()
    }

    func remoteFrameRendered(callId id: String) {
        guard id == callId else { return }
        peerPresent = true
        peerLeft = false
        peerDropped = false
        remoteFrame = true
        if ringOut != nil, screen == .active { releaseRingOut() }
        tick()
    }

    // MARK: buttons

    func toggleMute() {
        let m = !muted
        NativeMedia.shared.setMuted(m)
        host?.dispatchNativeCall(["type": "call:mute", "muted": m])
    }

    func toggleSpeaker() {
        speakerOn.toggle()
        NativeMedia.shared.setSpeaker(speakerOn)
    }

    func toggleVideo() {
        let on = !cameraOn
        NativeMedia.shared.handle(["op": .string("camera"), "on": .bool(on), "facing": .string(facingFront ? "user" : "environment")]) { _, _, _ in }
    }

    /// Flip the local camera. Uses the existing NativeMedia camera op; does not change the engine path.
    func flip() {
        guard cameraOn else { return }
        facingFront.toggle()
        NativeMedia.shared.handle(["op": .string("camera"), "on": .bool(true), "facing": .string(facingFront ? "user" : "environment")]) { _, _, _ in }
    }


    /// End call (Donny t6349u): instant — this screen / mini window goes first (no end card, no wait for the server's
    /// terminal frame), then the page's hang-up (leave), native media close and CallKit end.
    func end() {
        let id = callId
        finish()
        CallEvents.log("call_end_tap", ["callId": id])
        host?.dispatchNativeCall(["type": "call:hangup", "callId": id])
        NativeMedia.shared.close()
        CallCenter.shared.endFromApp(id)
    }

    /// Call again on the failure screen (same message as Android NativeCallScreen's retry row).
    func retry() {
        let id = callId
        finish()
        host?.dispatchNativeCall(["type": "call:retry", "callId": id])
    }

    /// Donny t6349u: a minimized live room shows as the floating MiniCallWindow (media untouched; tap restores).
    @Published private(set) var minimized = false
    /// Round 7 (t6357u): the page is told too, so it drops its full-screen transparent video stage and the real app
    /// renders behind the live floating window (153 drew the window over a hidden app = the black screen).
    func minimize(_ on: Bool) {
        if on && !(visible && inRoomUI && !failed) { return }
        guard minimized != on else { return }
        minimized = on
        CallEvents.log(on ? "call_minimized" : "call_restored", ["callId": callId])
        host?.dispatchNativeCall(["type": "call:minimize", "callId": callId, "on": on])
    }
    /// Donny t6349u: a normal end leaves no call UI behind (the "Call ended · m:ss" end card was deleted).
    private func showEndCard(_ reason: OLCallLifecycle.Reason?) {
        finish()
    }

    private(set) var incomingCallId = ""

    func accept() {
        let t = OLIncomingBannerPolicy.transition(callId: incomingCallId, action: .accept)
        dismissIncoming(callId: t.callId)
        host?.unlockForCall()
        // The existing route accepts this exact durable room; no invitation id or separate connect stage is substituted.
        CallCenter.shared.answerFromApp(t.callId)
    }

    func decline() { endIncoming(.decline) }

    private func endIncoming(_ action: OLIncomingBannerAction) {
        let t = OLIncomingBannerPolicy.transition(callId: incomingCallId, action: action)
        dismissIncoming(callId: t.callId)
        // CallKit performs the token-authenticated Decline; a foreground page uses its existing socket Decline.
        CallCenter.shared.declineFromApp(t.callId)
    }

    // MARK: state

    private func show(incoming id: String, expiresAtMs: Double, invitationId: String?) {
        incomingCallId = id
        incomingInvitationId = invitationId
        let n = names[id]
        if !visible { peerName = n?.0 ?? ""; peerPhoto = n?.1; video = n?.2 ?? false }
        incomingVisible = true
        startPresencePeek()
        incomingExpiry?.cancel()
        if !CallCenter.shared.hasCall(id) {
            // Foreground page ring: no CallKit owner, so this overlay owns the same bounded 30-second Decline.
            let left = OLIncomingBannerPolicy.ringSeconds(
                nowMs: Date().timeIntervalSince1970 * 1000, expiresAtMs: expiresAtMs)
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.incomingVisible, self.incomingCallId == id else { return }
                self.endIncoming(.timeout)
            }
            incomingExpiry = work
            DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: work)
        }
    }

    private func begin(_ id: String, name: String, photo: URL?, video v: Bool) {
        reconnecting = false
        if callId != id {
            activeAt = nil
            lifecycle = nil // new call: no server snapshot yet
            screen = nil
            engineUp = false
            muted = false
            remoteVideoOn = false
            remoteMuted = false
            peerPresent = false
            peerLeft = false
            peerDropped = false
            remoteFrame = false
            remoteVideoView = nil
            localVideoView = nil
            facingFront = true
            failed = false
            failedText = ""
            minimized = false
            hadMedia = false
            rejoinWatch?.cancel(); rejoinWatch = nil
            phase = .calling
        }
        if callId != id || !visible {
            ringOut = ringOutIds.contains(id) ? .pending : nil
            ringOutEnd = nil
            ringOutEnded = false
            ringOutLinger?.cancel(); ringOutLinger = nil
            ringOutHold?.cancel(); ringOutHold = nil
        }
        callId = id
        link = linkIds.contains(id)
        peerName = name.isEmpty ? "Open Lounge" : name
        peerPhoto = photo
        video = v
        visible = true
        incomingExpiry?.cancel()
        incomingExpiry = nil
        incomingVisible = false
        incomingInvitationId = nil
        startPresencePeek()
        if let l = latest[id] { apply(l) } else { tick() } // blank status until the server's first frame
        refreshBanner()
    }

    private func setPhase(_ p: OLCallPhase) {
        phase = p
        if p == .active, activeAt == nil {
            activeAt = Date()
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        }
        tick()
    }

    private func tick() {
        let secs = activeAt.map { Int(Date().timeIntervalSince($0)) } ?? 0
        if failed { return }
        if reconnecting && live { statusText = OLCallFlow.reconnectingText(secs); return }
        let presenceText = OLCallFlow.statusText(screen, reason: nil, waitingLink: link && engineUp, peer: peerName,
                                                peerPresent: peerPresent, peerLeft: peerLeft, remoteFrame: remoteFrame,
                                                peerDropped: peerDropped, selfRejoining: selfRejoining, secs: secs)
        if selfRejoining { statusText = presenceText; return }
        // t6318u: their photo tile with no words until their first frame (never "Connecting video…"), then video + timer
        if remoteVideoOn, OLCallFlow.awaitingFirstFrame(screen, waitingLink: link && engineUp, peerPresent: peerPresent, remoteFrame: remoteFrame) {
            statusText = ""; return
        }
        statusText = live && presenceText.isEmpty ? OLCallFlow.timer(secs) : presenceText
    }

    private func finish() {
        CallTones.shared.stopRingback()
        reconnecting = false
        ringOutLinger?.cancel(); ringOutLinger = nil
        ringOutHold?.cancel(); ringOutHold = nil
        ringOutIds.remove(callId)
        ringOut = nil; ringOutEnd = nil; ringOutEnded = false
        if minimized { host?.dispatchNativeCall(["type": "call:minimize", "callId": callId, "on": false]) }
        minimized = false
        rejoinWatch?.cancel(); rejoinWatch = nil
        timer?.invalidate()
        timer = nil
        presenceTimer?.invalidate()
        presenceTimer = nil
        visible = false
        failed = false
        failedText = ""
        activeAt = nil
        peerPresence = nil
        phase = .ended
        engineEnded(callId: callId)
        CallCenter.shared.endLink(callId)
        refreshBanner()
    }

    /// Show the first-design failure screen instead of immediately dismissing the overlay.
    func showNetworkFailure(_ text: String) {
        incomingExpiry?.cancel()
        incomingExpiry = nil
        incomingVisible = false
        failed = true
        failedText = text
        phase = .ended
        statusText = text
        visible = true
        remoteVideoOn = false
        timer?.invalidate()
        timer = nil
        refreshBanner()
    }

    func dismissFailed() {
        finish()
    }

    func applyPresence(_ raw: String?) {
        if let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            peerPresence = CallPresence.of(raw)
        }
    }

    func setPresenceFromMessage(_ raw: String?) {
        peerPresence = CallPresence.of(raw)
    }

    func applyPeek(_ raw: String?) {
        let t = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return } // page had no data-presence node; keep last known
        peerPresence = CallPresence.of(t)
    }

    private func startPresencePeek() {
        presenceTimer?.invalidate()
        peekPresence()
        // The page renders the server's call info (current profile) a moment after it posts call:outgoing: look again
        // right away instead of showing the chat header's snapshot / initials until the next 2 s tick.
        for d in [0.3, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                guard let self, self.presenceTimer != nil else { return }
                self.peekPresence()
            }
        }
        presenceTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.peekPresence()
        }
    }

    /// Presence, display name and profile photo follow the page call screen, i.e. the person's current profile
    /// (OLCallScreenIdentity), from the "Calling…" card through the call. Read-only page peeks; never touches the call.
    private func peekPresence() {
        host?.peekCallPresence { [weak self] raw in
            DispatchQueue.main.async { self?.applyPeek(raw) }
        }
        host?.peekCallName { [weak self] raw in
            DispatchQueue.main.async {
                guard let self, self.visible || self.incomingVisible else { return }
                if let n = OLCallScreenIdentity.name(peeked: raw, current: self.peerName) { self.peerName = n }
            }
        }
        host?.peekCallPhoto { [weak self] raw in
            DispatchQueue.main.async {
                guard let self, self.visible || self.incomingVisible else { return }
                if let u = OLCallScreenIdentity.photo(peeked: raw, current: self.peerPhoto) { self.peerPhoto = u }
            }
        }
    }

    static func photoURL(_ s: String) -> URL? {
        guard s.hasPrefix("https://") || s.hasPrefix("http://") else { return nil }
        return URL(string: s)
    }
}
