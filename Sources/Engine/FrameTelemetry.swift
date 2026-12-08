import Foundation

/// A smoothed GPU frame time, written from Metal's completion handlers (another thread)
/// and read on the main thread.
final class FrameTelemetry: @unchecked Sendable {
    private let lock = NSLock()
    private var smoothed: Double = 0

    var value: Double { lock.lock(); defer { lock.unlock() }; return smoothed }

    func add(_ t: Double) {
        lock.lock()
        smoothed = smoothed == 0 ? t : smoothed + (t - smoothed) * 0.1
        lock.unlock()
    }

    func reset() { lock.lock(); smoothed = 0; lock.unlock() }
}
