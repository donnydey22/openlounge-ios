import Foundation
import JavaScriptCore
@testable import OLShellCore
import XCTest

final class OLAppURLTests: XCTestCase {
    func testAppURLs() {
        XCTAssertTrue(OLAppURL.isAppURL("https://openlounge.app/rooms"))
        XCTAssertTrue(OLAppURL.isAppURL("https://WWW.openlounge.app"))
        XCTAssertTrue(OLAppURL.isAppURL("https://openlounge-production.up.railway.app/x"))
        XCTAssertFalse(OLAppURL.isAppURL("http://openlounge.app/"))
        XCTAssertFalse(OLAppURL.isAppURL("https://openlounge.app.evil.com/"))
        XCTAssertFalse(OLAppURL.isAppURL("https://evil.com@openlounge.app/"))
        XCTAssertFalse(OLAppURL.isAppURL("https://openlounge.app:8443/"))
        XCTAssertFalse(OLAppURL.isAppURL("javascript:alert(1)"))
    }

    func testOrigin() {
        XCTAssertEqual(OLAppURL.originOf("https://www.openlounge.app/a"), "https://www.openlounge.app")
        XCTAssertEqual(OLAppURL.originOf("https://evil.com/a"), "https://openlounge.app")
        XCTAssertEqual(OLAppURL.originOf(nil), "https://openlounge.app")
    }

    func testDeepLinks() {
        let t = OLAppURL.resolveIncomingLink("openlounge://room/abc?x=1", currentURL: "https://openlounge.app/")
        XCTAssertEqual(t, .init(url: "https://openlounge.app/room/abc?x=1", kind: .page, code: nil))
        XCTAssertEqual(OLAppURL.resolveIncomingLink("openlounge://call/550e8400-e29b-41d4-a716-446655440000", currentURL: nil),
                       .init(url: "https://openlounge.app/call/550e8400-e29b-41d4-a716-446655440000", kind: .page, code: nil))
        XCTAssertEqual(OLAppURL.resolveIncomingLink("openlounge://../etc", currentURL: nil)?.url, "https://openlounge.app/")
        let a = OLAppURL.resolveIncomingLink("openlounge://auth?code=abc.DEF-1", currentURL: "https://www.openlounge.app/x")
        XCTAssertEqual(a, .init(url: "https://www.openlounge.app/auth/complete?code=abc.DEF-1", kind: .auth, code: "abc.DEF-1"))
        XCTAssertEqual(OLAppURL.resolveIncomingLink("openlounge://auth?error=access_denied", currentURL: nil)?.url,
                       "https://openlounge.app/auth/complete?error=access_denied")
        XCTAssertNil(OLAppURL.resolveIncomingLink("openlounge://auth?code=%3Cscript%3E", currentURL: nil))
        XCTAssertNil(OLAppURL.resolveIncomingLink("https://evil.com/", currentURL: nil))
        XCTAssertEqual(OLAppURL.resolveIncomingLink("https://openlounge.app/u/1", currentURL: nil)?.url, "https://openlounge.app/u/1")
    }

    func testNativeAuthStart() {
        XCTAssertTrue(OLAppURL.isNativeAuthStart("https://openlounge.app/auth/google/start?app=1"))
        XCTAssertTrue(OLAppURL.isNativeAuthStart("https://openlounge.app/auth/apple/start?app=1&x=2"))
        XCTAssertFalse(OLAppURL.isNativeAuthStart("https://openlounge.app/auth/google/start"))
        XCTAssertFalse(OLAppURL.isNativeAuthStart("https://evil.com/auth/google/start?app=1"))
    }

    func testCallAccept() {
        XCTAssertTrue(OLAppURL.isCallAcceptPath("/call/abc"))
        XCTAssertTrue(OLAppURL.isCallAcceptPath("/call/abc?accept=1"))
        XCTAssertTrue(OLAppURL.isCallAcceptPath("https://openlounge.app/call/abc?accept=1"))
        XCTAssertFalse(OLAppURL.isCallAcceptPath("/call/"))
        XCTAssertFalse(OLAppURL.isCallAcceptPath("/calls/abc"))
        XCTAssertEqual(OLAppURL.callAcceptURL(origin: "https://openlounge.app", callId: "c_1"), "https://openlounge.app/call/c_1?accept=1")
    }

    func testResolveScriptMessageURLNilFrameFallsBack() {
        let page = "https://openlounge.app/call/c1"
        let origin = "https://openlounge.app"
        // The b130 bug: WKFrameInfo.request.url is nil, but the shell is still on the app.
        let fromWeb = OLAppURL.resolveScriptMessageURL(frameURL: nil, webViewURL: page, currentURL: origin + "/", origin: origin)
        XCTAssertEqual(fromWeb, page)
        XCTAssertTrue(OLAppURL.isAppURL(fromWeb))
        let fromEmpty = OLAppURL.resolveScriptMessageURL(frameURL: "", webViewURL: nil, currentURL: page, origin: origin)
        XCTAssertEqual(fromEmpty, page)
        XCTAssertTrue(OLAppURL.isAppURL(fromEmpty))
        let fromCurrent = OLAppURL.resolveScriptMessageURL(frameURL: nil, webViewURL: nil, currentURL: page, origin: origin)
        XCTAssertEqual(fromCurrent, page)
        let fromOrigin = OLAppURL.resolveScriptMessageURL(frameURL: nil, webViewURL: nil, currentURL: "", origin: origin)
        XCTAssertEqual(fromOrigin, origin)
        XCTAssertTrue(OLAppURL.isAppURL(fromOrigin))
        // A present non-app frame URL must win the coalescing so isAppURL can reject it.
        let evil = OLAppURL.resolveScriptMessageURL(frameURL: "https://evil.com/", webViewURL: page, currentURL: page, origin: origin)
        XCTAssertEqual(evil, "https://evil.com/")
        XCTAssertFalse(OLAppURL.isAppURL(evil))
    }

    func testBridgeRequestId() {
        XCTAssertEqual(OLAppURL.bridgeRequestId(from: #"{"__ol":1,"method":"nativeMedia","id":"r-connect","value":{"op":"connect"}}"#), "r-connect")
        XCTAssertNil(OLAppURL.bridgeRequestId(from: #"{"__ol":1,"method":"ready"}"#))
        XCTAssertNil(OLAppURL.bridgeRequestId(from: "not json"))
        XCTAssertNil(OLAppURL.bridgeRequestId(from: nil))
    }
}

final class OLBridgeMessageTests: XCTestCase {
    private func req(_ method: String, _ value: Any? = nil, id: String? = "r1") -> OLBridgeRequest? {
        var o: [String: Any] = ["__ol": 1, "method": method]
        if let value { o["value"] = value }
        if let id { o["id"] = id }
        let d = try! JSONSerialization.data(withJSONObject: o)
        return OLBridgeMessage.parse(String(data: d, encoding: .utf8)!)
    }

    func testRequests() {
        XCTAssertEqual(req("copy", "https://openlounge.app/call/c1"), .copy("https://openlounge.app/call/c1"))
        XCTAssertEqual(req("share", ["text": "Join my Open Lounge call", "url": "https://openlounge.app/call/c1"]),
                       .share(text: "Join my Open Lounge call", url: "https://openlounge.app/call/c1"))
        XCTAssertNil(req("copy", 1))
        XCTAssertEqual(req("theme", "light"), .theme("light"))
        XCTAssertNil(req("theme", "blue"))
        XCTAssertEqual(req("haptic", "success"), .haptic(.success))
        XCTAssertNil(req("haptic", "boom"))
        XCTAssertEqual(req("setBadge", 3.7), .setBadge(3))
        XCTAssertNil(req("setBadge", -1))
        XCTAssertEqual(req("phoneAuthStart", ["id": "p", "phone": "+15551234567"]), .phoneAuthStart(id: "p", phone: "+15551234567"))
        XCTAssertNil(req("phoneAuthStart", ["id": "p", "phone": "5551234567"]))
        XCTAssertEqual(req("getSession"), .getSession(id: "r1"))
        XCTAssertNil(req("getSession", id: nil))
        XCTAssertEqual(req("setSession", "{}"), .setSession(id: "r1", value: "{}"))
        XCTAssertEqual(req("bioSetEnabled", true), .bioSetEnabled(id: "r1", on: true))
        XCTAssertNil(req("bioSetEnabled", 1))
        XCTAssertNil(req("nope"))
        XCTAssertNil(OLBridgeMessage.parse("not json"))
        XCTAssertNil(OLBridgeMessage.parse(#"{"method":"ready"}"#))
    }

    func testInvitationGenerationIsValidated() {
        XCTAssertEqual(OLBridgeMessage.invitationId(from: #"{"type":"call:ended","callId":"c1","invitationId":"inv_2"}"#), "inv_2")
        XCTAssertNil(OLBridgeMessage.invitationId(from: #"{"type":"call:ended","callId":"c1","invitationId":"../x"}"#))
        XCTAssertNil(OLBridgeMessage.invitationId(from: nil))
    }

    func testBoolsAreNotNumbers() {
        XCTAssertEqual(OLJSON(true), .bool(true))
        XCTAssertEqual(OLJSON(NSNumber(value: 1)), .number(1))
        let any = try! JSONSerialization.jsonObject(with: Data(#"{"a":true,"b":1,"c":0}"#.utf8))
        XCTAssertEqual(OLJSON(any).object?["a"], .bool(true))
        XCTAssertEqual(OLJSON(any).object?["b"], .number(1))
        XCTAssertEqual(OLJSON(any).object?["c"], .number(0))
    }

    func testNativeMedia() {
        guard case let .nativeMedia(id, cmd)? = req("nativeMedia", ["op": "connect", "callId": "c1", "video": true, "media": ["x": 1]]) else {
            return XCTFail("no nativeMedia")
        }
        XCTAssertEqual(id, "r1")
        XCTAssertEqual(OLMediaCommand.parse(cmd), .connect(callId: "c1", media: .object(["x": .number(1)]), video: true, caller: false))
        XCTAssertNil(req("nativeMedia", ["callId": "c1"]))
    }

    func testCallMessages() {
        XCTAssertEqual(OLBridgeMessage.parse(#"{"type":"call:outgoing","callId":"c1","name":"Ann","video":true}"#),
                       .call(.outgoing(callId: "c1", name: "Ann", video: true, photo: nil)))
        XCTAssertEqual(OLBridgeMessage.parse(#"{"type":"call:incoming","callId":"c1","name":"Ann","photo":"https://x/p.jpg","expiresAt":5}"#),
                       .call(.incoming(callId: "c1", name: "Ann", video: false, photo: "https://x/p.jpg", expiresAt: 5)))
        XCTAssertEqual(OLBridgeMessage.parse(#"{"type":"call:answering","callId":"c1","name":"Ann","photo":"https://x/p.jpg","video":true}"#),
                       .call(.answering(callId: "c1", name: "Ann", video: true, photo: "https://x/p.jpg")))
        XCTAssertNil(OLBridgeMessage.parse(#"{"type":"call:outgoing","callId":"bad id!"}"#))
        XCTAssertEqual(OLBridgeMessage.parse(#"{"type":"call:ended"}"#), .call(.ended(callId: "")))
        XCTAssertNil(OLBridgeMessage.parse(#"{"type":"call:ended","callId":"../x"}"#))
        XCTAssertEqual(OLBridgeMessage.parse(#"{"type":"call:muted","muted":true}"#), .call(.muted(true)))
        XCTAssertEqual(OLBridgeMessage.parse(#"{"type":"call:audioRoute","speaker":false}"#), .call(.audioRoute(speaker: false)))
        XCTAssertNil(OLBridgeMessage.parse(#"{"type":"call:whatever"}"#))
    }
}

final class OLMediaCommandTests: XCTestCase {
    func testOps() {
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("camera"), "on": .bool(true)]), .camera(on: true, front: true))
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("camera"), "on": .bool(true), "facing": .string("environment")]), .camera(on: true, front: false))
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("mute"), "muted": .bool(true)]), .mute(true))
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("end")]), .close)
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("close")]), .close)
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("callEntry")]), .callEntry)
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("zzz")]), .unknown("zzz"))
        XCTAssertNil(OLMediaCommand.parse(["op": .string("connect"), "callId": .string("a b")]))
        XCTAssertNil(OLMediaCommand.parse([:]))
    }

    func testDurableLinkMediaDefaults() {
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("connect"), "callId": .string("room1"), "link": .bool(true), "video": .bool(false)]),
                       .connect(callId: "room1", media: .null, video: true, caller: false))
        XCTAssertEqual(OLMediaCommand.parse(["op": .string("connect"), "callId": .string("room1"), "video": .bool(false)]),
                       .connect(callId: "room1", media: .null, video: false, caller: false))
    }
}

final class OLBridgeScriptTests: XCTestCase {
    func testCapabilities() {
        let c = OLBridgeScript.capabilities(phoneAuth: false)
        for k in ["nativeMedia", "rtcP2P", "ol-rc-v1", "nativeVideo", "calls", "session"] { XCTAssertTrue(c.contains(k), k) }
        XCTAssertFalse(c.contains("phoneAuth"))
        XCTAssertTrue(OLBridgeScript.capabilities(phoneAuth: true).contains("phoneAuth"))
    }

    func testEscaping() {
        let s = OLBridgeScript.event("x", ["a": "</script>\u{2028}'\""])
        XCTAssertFalse(s.contains("\u{2028}"))
        XCTAssertTrue(s.contains("\\u2028"))
        XCTAssertTrue(OLBridgeScript.resolve(id: "a'b", ok: true, result: nil, error: nil).contains("\"a'b\",true,null,null"))
        XCTAssertTrue(OLBridgeScript.acceptCall("c1").contains("__olAcceptCall(\"c1\")"))
    }

    func testInjected() {
        let s = OLBridgeScript.injected(version: "0.4.0", build: "130", phoneAuth: true)
        XCTAssertTrue(s.contains("OpenLoungeNative"))
        XCTAssertTrue(s.contains("__olNativeCalls"))
        XCTAssertTrue(s.contains("messageHandlers.ol"))
        XCTAssertTrue(s.contains("\"rtcP2P\""))
        XCTAssertTrue(s.contains("copy: function (text)"))
        XCTAssertTrue(s.contains("method: 'copy'"))
    }
}

final class OLShellPolicyTests: XCTestCase {
    func testLock() {
        XCTAssertFalse(OLLockPolicy.shouldLock(enabled: false, backgroundedAt: 0, now: 100))
        XCTAssertTrue(OLLockPolicy.shouldLock(enabled: true, backgroundedAt: 0, now: 100))
        XCTAssertFalse(OLLockPolicy.shouldLock(enabled: true, backgroundedAt: 100, now: 150))
        XCTAssertTrue(OLLockPolicy.shouldLock(enabled: true, backgroundedAt: 100, now: 161))
        XCTAssertTrue(OLLockPolicy.shouldReportVisible(appActive: true, lock: .unlocked))
        XCTAssertFalse(OLLockPolicy.shouldReportVisible(appActive: true, lock: .locked))
        XCTAssertFalse(OLLockPolicy.shouldReportVisible(appActive: false, lock: .unlocked))
    }

    func testSession() {
        XCTAssertEqual(OLSessionAccess.from(#"{"access":"tok","accessExp":123}"#)?.token, "tok")
        XCTAssertNil(OLSessionAccess.from(#"{"access":""}"#))
        XCTAssertNil(OLSessionAccess.from(nil))
    }

    func testForegroundPush() {
        let d = OLForegroundPush.data(["type": "dm", "n": 1, "tag": "t"])
        XCTAssertEqual(d, ["type": "dm", "tag": "t"])
        XCTAssertFalse(OLForegroundPush.shouldForward(["type": "call_incoming"]))
        XCTAssertTrue(OLForegroundPush.shouldForward(["type": "dm"]))
        XCTAssertEqual(OLForegroundPush.openPath(["url": "/messages/u_1"]), "/messages/u_1")
        XCTAssertNil(OLForegroundPush.openPath(["url": "//evil.com"]))
        var q = OLForegroundPushQueue()
        q.enqueue(["tag": "a", "v": "1"]); q.enqueue(["v": "x"]); q.enqueue(["tag": "a", "v": "2"])
        XCTAssertEqual(q.drain(), [["v": "x"], ["tag": "a", "v": "2"]])
        XCTAssertEqual(q.drain(), [])
    }

    func testCallJoinedUsesRegularPushAndNeverRings() {
        let payload = ["type": "call_joined", "callId": "c1", "by": "u1", "url": "/call/c1"]
        XCTAssertTrue(OLForegroundPush.shouldForward(payload))
        XCTAssertEqual(OLForegroundPush.openPath(payload), "/call/c1")
        XCTAssertNil(OLIncomingRing.parse(payload))
    }

    func testCallPhase() {
        XCTAssertEqual(OLCallPhase.from(.outgoing(callId: "c", name: "", video: false, photo: nil)), .calling)
        XCTAssertEqual(OLCallPhase.from(.answering(callId: "c", name: "", video: false, photo: nil)), .connecting)
        XCTAssertEqual(OLCallPhase.from(.connected(callId: "c")), .active)
        XCTAssertEqual(OLCallPhase.active.status(seconds: 75), "1:15")
        XCTAssertEqual(OLCallPhase.calling.status(seconds: 0), "Calling…")
    }
}

final class OLRingTests: XCTestCase {
    private let token = "v1.abcdefgh12." + String(repeating: "x", count: 30)

    func testParse() {
        let r = OLIncomingRing.parse(["type": "call_incoming", "callId": "c1", "callerId": "u1", "callerName": "Ann",
                                      "callerPhoto": "https://x/p.jpg", "video": "1", "expiresAt": "2000", "declineToken": token])
        XCTAssertEqual(r?.callId, "c1")
        XCTAssertNil(r?.invitationId)
        XCTAssertEqual(r?.video, true)
        XCTAssertEqual(r?.expiresAt, 2000)
        XCTAssertEqual(r?.declineToken, token)
        XCTAssertEqual(r?.expired(nowMs: 1999), false)
        XCTAssertEqual(r?.expired(nowMs: 2000), true)
        let bad = OLIncomingRing.parse(["type": "call_incoming", "callId": "c1", "callerPhoto": "javascript:x", "declineToken": "nope"])
        XCTAssertNil(bad?.callerPhoto)
        XCTAssertNil(bad?.declineToken)
        XCTAssertEqual(bad?.expired(nowMs: 1e15), false)
        XCTAssertNil(OLIncomingRing.parse(["type": "dm", "callId": "c1"]))
        XCTAssertNil(OLIncomingRing.parse(["type": "call_incoming", "callId": "a/b"]))
        let successor = OLIncomingRing.parse(["type": "call_incoming", "callId": "c1", "invitationId": "inv_2",
                                              "expiresAt": "2000"])
        XCTAssertEqual(successor?.callId, "c1")
        XCTAssertEqual(successor?.invitationId, "inv_2")
        XCTAssertNil(OLIncomingRing.parse(["type": "call_incoming", "callId": "c1", "invitationId": "../old"])?.invitationId)
    }

    func testUUID() {
        let a = OLCallIdentity.uuid(for: "c1")
        XCTAssertEqual(a, OLCallIdentity.uuid(for: "c1"))
        XCTAssertNotEqual(a, OLCallIdentity.uuid(for: "c2"))
        XCTAssertEqual(OLCallIdentity.uuid(forCallId: "c1", invitationId: nil), a)
        XCTAssertNotEqual(OLCallIdentity.uuid(forCallId: "c1", invitationId: "inv_1"),
                          OLCallIdentity.uuid(forCallId: "c1", invitationId: "inv_2"))
        let s = a.uuidString
        XCTAssertEqual(Array(s)[14], "5")
        XCTAssertTrue("89AB".contains(Array(s)[19]))
    }

    func testSHA1() {
        let h = OLSHA1.hash(Array("abc".utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(h, "a9993e364706816aba3e25717850c26c9cd0d89d")
        let e = OLSHA1.hash([]).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(e, "da39a3ee5e6b4b0d3255bfef95601890afd80709")
    }

    func testVoipToken() {
        XCTAssertEqual(OLCallIdentity.voipTokenHex(Data(repeating: 0xab, count: 32)), String(repeating: "ab", count: 32))
        XCTAssertNil(OLCallIdentity.voipTokenHex(Data([1, 2])))
    }

    func testHeaderVideoIconRingsFaceTimeBannerButPersistentLinkJoinDoesNot() {
        let raw = #"{"type":"call:incoming","callId":"pair_room_header","invitationId":"inv_header","name":"Ada","video":true,"expiresAt":31000}"#
        guard case let .call(.incoming(id, name, video, _, expiresAt))? = OLBridgeMessage.parse(raw) else {
            return XCTFail("header video-icon incoming event must enter the native banner route")
        }
        XCTAssertEqual(id, "pair_room_header")
        XCTAssertEqual(name, "Ada")
        XCTAssertTrue(video)
        XCTAssertEqual(expiresAt, 31000)
        XCTAssertEqual(OLBridgeMessage.invitationId(from: raw), "inv_header")
        XCTAssertEqual(OLIncomingBannerPolicy.buttonOrder, [.decline, .accept])
        XCTAssertEqual(OLIncomingBannerPolicy.ringSeconds(nowMs: 1_000, expiresAtMs: expiresAt ?? 0), 30)
        let ring = OLIncomingRing.parse(["type": "call_incoming", "callId": id, "callerName": name,
                                         "invitationId": "inv_header", "video": true, "expiresAt": expiresAt ?? 0])
        XCTAssertEqual(ring?.callId, id)
        XCTAssertEqual(ring?.invitationId, "inv_header")

        let link = #"{"type":"call:answering","callId":"pair_room_header","name":"Ada","video":true}"#
        guard case .call(.answering)? = OLBridgeMessage.parse(link) else {
            return XCTFail("persistent-link join must remain room entry, not an incoming ring")
        }
        XCTAssertNil(OLIncomingRing.parse(["type": "call:link", "callId": id]))
        XCTAssertNil(OLIncomingRing.parse(["type": "call:answering", "callId": id]))
    }

    func testIncomingBannerAcceptJoinsSameLinkId() {
        let t = OLIncomingBannerPolicy.transition(callId: "pair_room_42", action: .accept)
        XCTAssertEqual(t.callId, "pair_room_42")
        XCTAssertTrue(t.accepts)
        XCTAssertFalse(t.terminatesLink)
        XCTAssertTrue(t.stopsRing)
    }

    func testIncomingBannerRedXEndsInvitationAndKeepsLink() {
        let t = OLIncomingBannerPolicy.transition(callId: "pair_room_42", action: .decline)
        XCTAssertEqual(t.callId, "pair_room_42")
        XCTAssertFalse(t.terminatesLink)
        XCTAssertTrue(t.stopsRing)
    }

    func testIncomingBannerThirtySecondTimeoutEndsInvitationAndKeepsLink() {
        let t = OLIncomingBannerPolicy.transition(callId: "pair_room_42", action: .timeout)
        XCTAssertFalse(t.terminatesLink)
        XCTAssertTrue(t.stopsRing)
        XCTAssertEqual(OLIncomingBannerPolicy.ringSeconds(nowMs: 1_000, expiresAtMs: 31_000), 30)
        XCTAssertEqual(OLIncomingBannerPolicy.ringSeconds(nowMs: 1_000, expiresAtMs: 91_000), 30,
                       "a delayed duplicate never extends the ring beyond 30 seconds")
        XCTAssertEqual(OLIncomingBannerPolicy.ringSeconds(nowMs: 1_000, expiresAtMs: 0), 30)
        XCTAssertEqual(OLIncomingBannerPolicy.ringSeconds(nowMs: 31_000, expiresAtMs: 31_000), 0)
    }

    func testIncomingBannerCallerCancelEndsInvitationAndKeepsLink() {
        let t = OLIncomingBannerPolicy.transition(callId: "pair_room_42", action: .callerCancel)
        XCTAssertFalse(t.terminatesLink)
        XCTAssertTrue(t.stopsRing)
    }

    func testTerminalInvitationCannotDismissASuccessor() {
        XCTAssertFalse(OLIncomingBannerPolicy.dismisses(currentInvitation: "inv_2", terminalInvitation: "inv_1"))
        XCTAssertFalse(OLIncomingBannerPolicy.dismisses(currentInvitation: "inv_2", terminalInvitation: nil))
        XCTAssertTrue(OLIncomingBannerPolicy.dismisses(currentInvitation: "inv_2", terminalInvitation: "inv_2"))
        XCTAssertTrue(OLIncomingBannerPolicy.dismisses(currentInvitation: nil, terminalInvitation: "inv_1"))
    }

    func testIncomingBannerButtonOrderIsRedLeftGreenRight() {
        XCTAssertEqual(OLIncomingBannerPolicy.buttonOrder, [.decline, .accept])
    }
}

/// The native call screen follows the page call screen's identity (the server's current-profile peer).
final class OLCallScreenIdentityTests: XCTestCase {
    func testNameFollowsThePageCallScreen() {
        // stale chat-header snapshot on call:outgoing -> the page's current profile name replaces it
        XCTAssertEqual(OLCallScreenIdentity.name(peeked: "Keiko 🦋", current: "K D"), "Keiko 🦋")
        XCTAssertEqual(OLCallScreenIdentity.name(peeked: "  Keiko\n  Dey ", current: "Open Lounge"), "Keiko Dey")
        XCTAssertNil(OLCallScreenIdentity.name(peeked: "Keiko 🦋", current: "Keiko 🦋"), "unchanged: keep")
        XCTAssertNil(OLCallScreenIdentity.name(peeked: "", current: "Keiko"), "no page call screen: keep")
        XCTAssertNil(OLCallScreenIdentity.name(peeked: nil, current: "Keiko"))
        XCTAssertNil(OLCallScreenIdentity.name(peeked: " \n ", current: "Keiko"))
        XCTAssertEqual(OLCallScreenIdentity.name(peeked: String(repeating: "a", count: 200), current: "")?.count, OLCallScreenIdentity.maxName)
    }

    func testPhotoFollowsThePageCallScreen() {
        let a = URL(string: "https://openlounge.app/avatars/u1.jpg?v=1")!
        XCTAssertEqual(OLCallScreenIdentity.photo(peeked: "https://openlounge.app/avatars/u1.jpg?v=1", current: nil), a)
        XCTAssertEqual(OLCallScreenIdentity.photo(peeked: "\"https://openlounge.app/avatars/u1.jpg?v=2\"", current: a)?.absoluteString,
                       "https://openlounge.app/avatars/u1.jpg?v=2", "a changed profile photo replaces the old one")
        XCTAssertNil(OLCallScreenIdentity.photo(peeked: a.absoluteString, current: a))
        XCTAssertNil(OLCallScreenIdentity.photo(peeked: "", current: a), "page has no photo right now: keep")
        XCTAssertNil(OLCallScreenIdentity.photo(peeked: "data:image/png;base64,AAAA", current: nil))
        XCTAssertNil(OLCallScreenIdentity.photo(peeked: "javascript:alert(1)", current: nil))
    }

    func testPeekScriptsAreReadOnlyAndScopedToTheCallScreen() {
        for js in [OLCallScreenIdentity.peekNameJS, OLCallScreenIdentity.peekPhotoJS, OLCallScreenIdentity.peekPresenceJS] {
            XCTAssertTrue(js.contains("[data-testid=\"call-screen\"]"))
            // reads only: no events, messages, network, cookies, navigation or DOM writes (reading `var r=document.querySelector` is fine)
            for w in ["dispatchEvent", "postMessage", "innerHTML", "document.cookie", "fetch(", "document.write", "location", "setAttribute", ".textContent=", ".src=", "XMLHttpRequest"] { XCTAssertFalse(js.contains(w), w) }
        }
    }

    /// A tiny stand-in for the page's call screen: querySelector answers the exact selectors the page renders.
    private func run(_ script: String, page: String) -> (String?, Bool) {
        let ctx = JSContext()!
        var failed = false
        ctx.exceptionHandler = { _, _ in failed = true }
        ctx.evaluateScript(page)
        let r = ctx.evaluateScript(script)
        return (r?.isString == true ? r?.toString() : nil, failed)
    }

    private let page = """
    var name = { textContent: "  Keiko 🦋 " };
    var screen = { querySelector: function (s) { return s === '[data-testid="call-name"]' ? name : null; } };
    var img = { src: "https://openlounge.app/avatars/u_bf0b.jpg?v=7" };
    var dot = { getAttribute: function (a) { return a === "data-presence" ? "online" : null; } };
    var document = { querySelector: function (s) {
      return ({ '[data-testid="call-screen"]': screen, '[data-testid="call-screen"] img': img,
                '[data-testid="call-screen"] [data-presence]': dot })[s] || null; } };
    """

    /// b132 root cause: the peeks were not valid JavaScript, so iOS never got the photo or the presence dot.
    func testPeekScriptsCompileAndReadTheCallScreen() {
        let (name, e1) = run(OLCallScreenIdentity.peekNameJS, page: page)
        let (photo, e2) = run(OLCallScreenIdentity.peekPhotoJS, page: page)
        let (presence, e3) = run(OLCallScreenIdentity.peekPresenceJS, page: page)
        XCTAssertFalse(e1 || e2 || e3, "every peek compiles")
        XCTAssertEqual(OLCallScreenIdentity.name(peeked: name, current: "K D"), "Keiko 🦋")
        XCTAssertEqual(photo, "https://openlounge.app/avatars/u_bf0b.jpg?v=7")
        XCTAssertEqual(presence, "online")
        // nothing on screen -> "" (keep what is shown)
        let empty = "var document = { querySelector: function () { return null; } };"
        XCTAssertEqual(run(OLCallScreenIdentity.peekNameJS, page: empty).0, "")
        XCTAssertEqual(run(OLCallScreenIdentity.peekPhotoJS, page: empty).0, "")
        XCTAssertEqual(run(OLCallScreenIdentity.peekPresenceJS, page: empty).0, "")
        // the b132 photo peek as the page received it (Swift turned \' into ') does not even compile
        let b132 = "(function(){try{var img=document.querySelector('[data-testid='call-screen'] img');return img&&img.src||'';}catch(e){return '';}})()"
        let (old, oldFailed) = run(b132, page: page)
        XCTAssertTrue(oldFailed)
        XCTAssertNil(old)
    }
}

final class OLRingtoneSessionPolicyTests: XCTestCase {
    func testResetsOnlyLeftoverCallCategoryWithNoLiveCall() {
        XCTAssertTrue(OLRingtoneSessionPolicy.shouldResetForRingtone(callLive: false, category: "AVAudioSessionCategoryPlayAndRecord"))
        XCTAssertFalse(OLRingtoneSessionPolicy.shouldResetForRingtone(callLive: true, category: "AVAudioSessionCategoryPlayAndRecord"))
        XCTAssertFalse(OLRingtoneSessionPolicy.shouldResetForRingtone(callLive: false, category: "AVAudioSessionCategoryPlayback"))
        XCTAssertFalse(OLRingtoneSessionPolicy.shouldResetForRingtone(callLive: false, category: "AVAudioSessionCategorySoloAmbient"))
    }
}


final class OLSceneManifestTests: XCTestCase {
    func testApplicationSceneManifestNamesTheSceneDelegate() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let root = testFile.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("App/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any])
        let manifest = try XCTUnwrap(plist["UIApplicationSceneManifest"] as? [String: Any])
        XCTAssertEqual(manifest["UIApplicationSupportsMultipleScenes"] as? Bool, false)
        let configurations = try XCTUnwrap(manifest["UISceneConfigurations"] as? [String: Any])
        let roles = try XCTUnwrap(configurations["UIWindowSceneSessionRoleApplication"] as? [[String: Any]])
        XCTAssertEqual(roles.count, 1)
        XCTAssertEqual(roles[0]["UISceneConfigurationName"] as? String, "Default Configuration")
        XCTAssertEqual(roles[0]["UISceneDelegateClassName"] as? String, "$(PRODUCT_MODULE_NAME).SceneDelegate")
        XCTAssertNotNil(plist["CFBundleURLTypes"])
        XCTAssertEqual(plist["UIBackgroundModes"] as? [String], ["audio", "remote-notification", "voip"])
    }
}
