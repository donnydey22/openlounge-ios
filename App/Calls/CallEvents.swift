// Round 7 (Donny t6357u, item 5): app-level call events that happen outside a live media engine — minimize / restore,
// End, own-leg rejoin, audio interruptions and their cause — go to the same call-log as the engine (/api/call-log).
// The upload is authorized by the call's last leg token (the same `_tok` the engine's events carry); without one the
// event is only kept in the local queue. No message bodies, names or keys are logged.
import Foundation
import UIKit
import OLCall
import OLCallCore

enum CallEvents {
    private static var tokens: [String: (token: String, video: Bool)] = [:]

    /// NativeMedia records each leg's token when it connects, so later app events can be uploaded for that call.
    static func remember(callId: String, token: String, video: Bool) {
        guard !callId.isEmpty, !token.isEmpty else { return }
        tokens[callId] = (token, video)
        if tokens.count > 8, let k = tokens.keys.first(where: { $0 != callId }) { tokens[k] = nil }
    }

    static func log(_ name: String, _ extra: [String: Any] = [:], reason: String? = nil) {
        let id = extra["callId"] as? String ?? ""
        var x = extra
        x["appState"] = UIApplication.shared.applicationState == .active ? "active" : "background"
        NSLog("[call-event] %@ %@", name, id)
        guard let t = tokens[id] else { return }
        let log = OLCallLog.forLeg(token: t.token, appCallId: id, video: t.video, device: OLDevice.model,
                                   os: "iOS \(UIDevice.current.systemVersion)", engine: "app")
        log.event(name, reason: reason, extra: x)
        OLCallLog.sharedUploader.kick()
    }
}
