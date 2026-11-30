/// Acknowledgement of a write. The trace id also arrives on the live-update
/// event the write causes, which lets the app ignore its own echo.
public struct CommandReceipt: Equatable, Sendable {
    public var traceID: String

    public init(traceID: String) {
        self.traceID = traceID
    }
}
