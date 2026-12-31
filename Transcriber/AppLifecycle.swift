import Foundation

/// Thread-safe "the app went to the background" flag, readable from any actor.
nonisolated final class LeftAppFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ v: Bool) { lock.lock(); value = v; lock.unlock() }
}

/// Tracks whether the app is on screen. Processing needs the app open:
/// if the user leaves, the current job stops and can be reprocessed later.
@MainActor
enum AppLifecycle {
    /// false only when the app is really in the background (not for alerts / Control Center).
    static var isActive = true {
        didSet { leftApp.set(!isActive) }
    }
    nonisolated static let leftApp = LeftAppFlag()
}
