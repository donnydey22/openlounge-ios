// Client-side join keyframes. The relay also rate-limits these; this scheduler keeps a wider 1.05 s gap.
import Foundation

public protocol OLKeyframeTimer: AnyObject {
    func cancel()
}

public protocol OLKeyframeClock {
    var now: TimeInterval { get }
    func schedule(after delay: TimeInterval, _ block: @escaping () -> Void) -> OLKeyframeTimer
}

/// One scheduler per media leg. Calls arrive on the owner's serial queue.
public final class OLKeyframeOnJoin {
    public static let delays: [TimeInterval] = [0.250, 1.300, 2.400]
    public static let minimumGap: TimeInterval = 1.050

    private let send: () -> Void
    private let clock: OLKeyframeClock
    private var transportUp = false
    private var peerPresent = false
    private var rendered = false
    private var stopped = false
    private var targets: [TimeInterval] = []
    private var timer: OLKeyframeTimer?
    private var lastSent = -TimeInterval.greatestFiniteMagnitude

    public init(send: @escaping () -> Void, clock: OLKeyframeClock) {
        self.send = send
        self.clock = clock
    }

    public func update(transportUp: Bool, peerPresent: Bool) {
        self.transportUp = transportUp
        self.peerPresent = peerPresent
        if !transportUp || !peerPresent { cancelSchedule() }
        arm()
    }

    public func peerVideoOn() {
        guard !stopped, !rendered, transportUp, peerPresent else { return }
        targets.append(clock.now)
        schedule()
    }

    public func remoteFrame() {
        rendered = true
        cancelSchedule()
    }

    public func stop() {
        stopped = true
        cancelSchedule()
    }

    private func arm() {
        guard !stopped, !rendered, transportUp, peerPresent, targets.isEmpty else { return }
        let start = clock.now
        targets = Self.delays.map { start + $0 }
        schedule()
    }

    private func cancelSchedule() {
        timer?.cancel()
        timer = nil
        targets = []
    }

    private func schedule() {
        timer?.cancel()
        timer = nil
        guard !stopped, !rendered, transportUp, peerPresent, !targets.isEmpty else { return }
        targets.sort()
        guard let target = targets.first else { return }
        let now = clock.now
        let wait = max(0, target - now, lastSent + Self.minimumGap - now)
        timer = clock.schedule(after: wait) { [weak self] in
            guard let self else { return }
            self.timer = nil
            guard !self.stopped, !self.rendered, self.transportUp, self.peerPresent else { return }
            self.targets.removeFirst()
            self.lastSent = self.clock.now
            self.send()
            self.schedule()
        }
    }
}
