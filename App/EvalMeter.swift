import Foundation
import QuartzCore
import UIKit

@MainActor
final class EvalMeter: NSObject {
    static let shared = EvalMeter()

    private let launched = ContinuousClock.now
    private var sceneShown: ContinuousClock.Instant?
    private var firstFrame: ContinuousClock.Instant?
    private var last: CFTimeInterval = 0
    private var frames = 0
    private var stalls: [[String: Int]] = []

    func begin() {
        NotificationCenter.default.addObserver(self, selector: #selector(sceneWillConnect), name: UIScene.willConnectNotification, object: nil)
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
    }

    @objc private func sceneWillConnect() {
        sceneShown = sceneShown ?? .now
    }

    @objc private func tick(_ link: CADisplayLink) {
        defer { last = link.timestamp }
        guard last > 0 else {
            firstFrame = .now
            return
        }
        let gap = link.timestamp - last
        frames += 1
        if gap > 0.034 {
            stalls.append(["at_ms": milliseconds(.now - launched), "ms": Int(gap * 1000)])
        }
    }

    func report(_ controller: DictationController) {
        let frame = firstFrame ?? launched
        let result: [String: Any] = [
            "launch_to_frame_ms": milliseconds(frame - launched),
            "first_frame_ms": milliseconds(frame - (sceneShown ?? launched)),
            "copy_ms": milliseconds(controller.copyLatency ?? .zero),
            "cpu_s": Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9,
            "wall_s": Double(milliseconds(.now - launched)) / 1000,
            "frames": frames,
            "stalls_over_34ms": stalls.count,
            "worst_stall_ms": stalls.map { $0["ms"] ?? 0 }.max() ?? 0,
            "stalls": stalls,
            "text": controller.liveText,
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) else { return }
        Diagnostics.log("EVAL \(String(decoding: json, as: UTF8.self))")
    }

    private func milliseconds(_ duration: Duration) -> Int {
        Int(duration / .milliseconds(1))
    }
}
