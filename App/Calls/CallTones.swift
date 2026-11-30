// Round 6 (Donny t6339u, Nov 30 2026) — tones the app plays itself, inside its own audio session.
//
//  * Caller ringback (B): the header ring's caller heard nothing on iPhone ("Keiko 🦋 Ringing…" silent, 5:43 AM MST).
//    The page started its ringback (client_diag ring-start 05:43:02.266) in WKWebView, then this app's VoiceChat
//    session went active (02.886) and tgcalls' voice-processing I/O started (03.442), 10 s before the answer: page
//    audio lives outside the call's audio session and is silenced by it. Now the app plays Open Lounge's marimba
//    ringer (ol_ring_facetime_style.caf, the same tone the phones ring with) from call:ringOut "ringing" until any
//    outcome / hang-up / 32 s cap, and reports {playing} to the page ('openlounge:native-ringback',
//    window.__olNativeRingback = 2), whose watchdog takes over with its own tone if this never confirms.
//  * Join chime (A): a posted unique link room (/r/abc-defg-hij) chimes when the other person joins
//    (ol_join_chime.caf, its own sound: not the marimba, not the message blips). window.__olNativeJoinChime = 1
//    tells the page not to play a second copy inside the call.
import AVFoundation
import Foundation

final class CallTones {
    static let shared = CallTones()
    /// The page's watchdog listens for this (tones.ts nativeRingbackMode "verified").
    weak var host: ShellHost?
    private var ringback: AVAudioPlayer?
    private var ringbackCall: String?
    private var cap: DispatchWorkItem?
    private var chime: AVAudioPlayer?
    static let ringbackCapSeconds: Double = 32

    /// Main thread.
    func startRingback(callId: String) {
        if ringbackCall == callId, ringback?.isPlaying == true { return }
        stopRingback(report: false)
        guard let url = Bundle.main.url(forResource: "ol_ring_facetime_style", withExtension: "caf") else { return report(false) }
        prepareSession()
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.numberOfLoops = -1
            p.volume = 1
            p.prepareToPlay()
            guard p.play() else { return report(false) }
            ringback = p
            ringbackCall = callId
            let w = DispatchWorkItem { [weak self] in
                guard let self, self.ringbackCall == callId else { return }
                self.stopRingback()
            }
            cap = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.ringbackCapSeconds, execute: w)
            report(true)
            NSLog("[OL] ringback: marimba playing for \(callId)")
        } catch {
            NSLog("[OL] ringback: player failed: \(error)")
            report(false)
        }
    }

    /// Main thread. Any outcome (accepted / declined / missed / cancelled / none), hang-up, end, or the page's ringbackStop.
    func stopRingback(report r: Bool = true) {
        cap?.cancel(); cap = nil
        let was = ringback != nil
        ringback?.stop()
        ringback = nil
        ringbackCall = nil
        if was && r { report(false) }
    }

    var ringbackPlaying: Bool { ringback?.isPlaying == true }

    /// Main thread: the other person joined this posted link room.
    func playJoinChime() {
        guard let url = Bundle.main.url(forResource: "ol_join_chime", withExtension: "caf") else { return }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.volume = 1
            p.prepareToPlay()
            p.play()
            chime = p
            NSLog("[OL] join chime")
        } catch {
            NSLog("[OL] join chime failed: \(error)")
        }
    }

    /// A posted Open Lounge room id (3-4-3 lowercase, Meet style).
    static func isPostRoom(_ id: String) -> Bool {
        id.range(of: "^[a-z]{3}-[a-z]{4}-[a-z]{3}$", options: .regularExpression) != nil
    }

    /// Before the call's own session is up (the page holds media until the ring settles), play on the speaker; when
    /// the call session is already active (older page), keep it untouched and play inside it.
    private func prepareSession() {
        let s = AVAudioSession.sharedInstance()
        if s.category == .playAndRecord { return }
        do {
            try s.setCategory(.playback, mode: .default)
            try s.setActive(true)
        } catch {
            NSLog("[OL] ringback session failed: \(error)")
        }
    }

    private func report(_ playing: Bool) {
        host?.dispatchEvent("openlounge:native-ringback", ["playing": playing])
    }
}
