import Foundation

enum MicRelease {
    private static let name = "com.theovelikov.murmur.release-mic"
    @MainActor private static var handler: (() -> Void)?

    static func request() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }

    @MainActor static func observe(_ handler: @escaping () -> Void) {
        self.handler = handler
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in MicRelease.handler?() }
        }, name as CFString, nil, .deliverImmediately)
    }
}
