import Foundation

enum MicRelease {
    enum Holder: String {
        case app
        case drawer

        var notification: CFString { "com.theovelikov.murmur.release-mic.\(rawValue)" as CFString }
    }

    @MainActor private static var handler: (() -> Void)?

    static func request(_ holder: Holder) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(holder.notification), nil, nil, true)
    }

    @MainActor static func observe(as holder: Holder, _ handler: @escaping () -> Void) {
        self.handler = handler
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in MicRelease.handler?() }
        }, holder.notification, nil, .deliverImmediately)
    }

    @MainActor static func start<T>(releasing other: Holder, while keepTrying: () -> Bool = { true }, _ attempt: () async throws -> T) async throws -> T {
        let deadline = ContinuousClock.now + .seconds(3)
        while true {
            guard keepTrying() else { throw CancellationError() }
            do {
                return try await attempt()
            } catch AudioSourceError.microphoneDenied {
                throw AudioSourceError.microphoneDenied
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard keepTrying() else { throw CancellationError() }
                guard ContinuousClock.now < deadline else {
                    Diagnostics.log("microphone start gave up: \(Diagnostics.describe(error))")
                    throw AudioSourceError.microphoneBusy
                }
                request(other)
                try await Task.sleep(for: .milliseconds(150))
            }
        }
    }
}
