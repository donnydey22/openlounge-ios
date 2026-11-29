import XCTest
@testable import OLCallCore

final class OLKeyframeOnJoinTests: XCTestCase {
    private final class Timer: OLKeyframeTimer {
        let at: TimeInterval
        let block: () -> Void
        var cancelled = false
        init(at: TimeInterval, block: @escaping () -> Void) { self.at = at; self.block = block }
        func cancel() { cancelled = true }
    }

    private final class Clock: OLKeyframeClock {
        var now: TimeInterval = 0
        var timers: [Timer] = []
        func schedule(after delay: TimeInterval, _ block: @escaping () -> Void) -> OLKeyframeTimer {
            let timer = Timer(at: now + max(0, delay), block: block)
            timers.append(timer)
            return timer
        }
        func advance(to target: TimeInterval) {
            while let next = timers.filter({ !$0.cancelled && $0.at <= target }).sorted(by: { $0.at < $1.at }).first {
                timers.removeAll { $0 === next }
                now = next.at
                next.block()
            }
            now = target
        }
    }

    func testJoinScheduleStopsAtFirstRemoteFrame() {
        let clock = Clock()
        var sent: [TimeInterval] = []
        let plan = OLKeyframeOnJoin(send: { sent.append(clock.now) }, clock: clock)
        plan.update(transportUp: true, peerPresent: true)
        clock.advance(to: 0.250)
        clock.advance(to: 1.300)
        plan.remoteFrame()
        clock.advance(to: 5)
        XCTAssertEqual(sent, [0.250, 1.300])
    }

    func testNoPeerMeansNoJoinKeyframes() {
        let clock = Clock()
        var count = 0
        let plan = OLKeyframeOnJoin(send: { count += 1 }, clock: clock)
        plan.update(transportUp: true, peerPresent: false)
        clock.advance(to: 5)
        plan.peerVideoOn()
        clock.advance(to: 8)
        XCTAssertEqual(count, 0)
    }

    func testVideoOnRequestKeepsRelaySpacing() {
        let clock = Clock()
        var sent: [TimeInterval] = []
        let plan = OLKeyframeOnJoin(send: { sent.append(clock.now) }, clock: clock)
        plan.update(transportUp: true, peerPresent: true)
        clock.advance(to: 0.250)
        plan.peerVideoOn()
        clock.advance(to: 1.299)
        XCTAssertEqual(sent, [0.250])
        clock.advance(to: 1.300)
        XCTAssertEqual(sent, [0.250, 1.300])
        clock.advance(to: 2.399)
        XCTAssertEqual(sent, [0.250, 1.300], "the immediate video-on request must not discard the pending 2.4 s join request")
        clock.advance(to: 2.400)
        XCTAssertEqual(sent, [0.250, 1.300, 2.400])
    }

    func testVideoOnRequestCoalescesWithTheDueJoinRequestAndAddsNoTrailingSend() {
        let clock = Clock()
        var sent: [TimeInterval] = []
        let plan = OLKeyframeOnJoin(send: { sent.append(clock.now) }, clock: clock)
        plan.update(transportUp: true, peerPresent: true)
        clock.advance(to: 0.250)
        plan.peerVideoOn()
        clock.advance(to: 10)
        XCTAssertEqual(sent, [0.250, 1.300, 2.400], "one send covers every due request; no drift, no fourth request")
    }

    func testAllThreeJoinRequestsWithoutAFrame() {
        let clock = Clock()
        var sent: [TimeInterval] = []
        let plan = OLKeyframeOnJoin(send: { sent.append(clock.now) }, clock: clock)
        plan.update(transportUp: true, peerPresent: true)
        clock.advance(to: 5)
        clock.advance(to: 10)
        XCTAssertEqual(sent, [0.250, 1.300, 2.400])
    }
}
