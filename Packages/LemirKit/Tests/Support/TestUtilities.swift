import Foundation

/// A hand-advanced clock.
public final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date

    public init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        value = start
    }

    public var now: Date { lock.withLock { value } }
    public func set(_ date: Date) { lock.withLock { value = date } }
    public func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
}

/// Yields until `condition` holds, failing silently after about two seconds so
/// the following expectation reports the problem.
@MainActor
public func eventually(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<400 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
}
