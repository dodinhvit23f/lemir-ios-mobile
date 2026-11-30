import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore

public enum SSEChunk: Sendable, Equatable {
    case opened
    case data(Data)
}

public protocol SSETransport: Sendable {
    /// Finishes when the server closes the stream; throws `AppError` otherwise.
    func open(_ request: URLRequest) -> AsyncThrowingStream<SSEChunk, any Error>
}

/// Delivers the response body chunk by chunk. (`URLSession.AsyncBytes.lines` is
/// unusable here: it swallows the blank lines that separate events.)
public struct URLSessionSSETransport: SSETransport {
    private let idleTimeout: TimeInterval

    /// The server sends no heartbeat, so a silent connection is recycled after `idleTimeout`.
    public init(idleTimeout: TimeInterval = 300) {
        self.idleTimeout = idleTimeout
    }

    public func open(_ request: URLRequest) -> AsyncThrowingStream<SSEChunk, any Error> {
        AsyncThrowingStream { continuation in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = idleTimeout
            configuration.timeoutIntervalForResource = 24 * 3600
            let session = URLSession(
                configuration: configuration,
                delegate: StreamDelegate(continuation),
                delegateQueue: nil
            )
            let task = session.dataTask(with: request)
            continuation.onTermination = { _ in
                // Also releases the delegate.
                session.invalidateAndCancel()
            }
            task.resume()
        }
    }
}

private final class StreamDelegate: NSObject, URLSessionDataDelegate, Sendable {
    private let continuation: AsyncThrowingStream<SSEChunk, any Error>.Continuation

    init(_ continuation: AsyncThrowingStream<SSEChunk, any Error>.Continuation) {
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            continuation.finish(throwing: ErrorMapping.error(status: status, body: Data()))
            completionHandler(.cancel)
            return
        }
        continuation.yield(.opened)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        continuation.yield(.data(data))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if error == nil {
            continuation.finish()
        } else {
            continuation.finish(throwing: AppError.offline)
        }
    }
}
