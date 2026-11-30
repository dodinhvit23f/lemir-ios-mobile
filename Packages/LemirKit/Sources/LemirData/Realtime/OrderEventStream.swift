import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore

private struct EventDTO: Decodable {
    var eventType: String?
    var order: OrderDTO?
    var actor: String?
    var traceId: String?
}

/// The live order feed. The server closes it periodically and never replays, so
/// every ending is followed by a reconnect and every reconnect asks for a resync.
public struct OrderEventStream: OrderEventSource {
    static let path = "/notification/v1/order/subscribe"
    private static let backoffSeconds: [Double] = [1, 2, 4, 8, 16, 30]

    private let configuration: ServerConfiguration
    private let session: AuthSession
    private let transport: any SSETransport
    private let sleep: @Sendable (Duration) async throws -> Void
    private let bufferSize: Int

    public init(
        configuration: ServerConfiguration,
        session: AuthSession,
        transport: any SSETransport,
        bufferSize: Int = 1000,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.configuration = configuration
        self.session = session
        self.transport = transport
        self.bufferSize = bufferSize
        self.sleep = sleep
    }

    public func signals() -> AsyncStream<OrderStreamSignal> {
        AsyncStream(bufferingPolicy: .bufferingNewest(bufferSize)) { continuation in
            let task = Task {
                await run(continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ continuation: AsyncStream<OrderStreamSignal>.Continuation) async {
        var connections = 0
        var failures = 0
        var refreshedToken = false

        while !Task.isCancelled {
            var token = ""
            do {
                // Read the token on every attempt: it may have been rotated.
                token = try await session.accessToken()
                var request = try APIRequest(.get, .api, Self.path)
                    .urlRequest(configuration: configuration, token: token)
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")

                connections += 1
                var parser = SSEParser()
                for try await chunk in transport.open(request) {
                    switch chunk {
                    case .opened:
                        failures = 0
                        refreshedToken = false
                        if connections > 1 { emit(.resync, to: continuation) }
                    case let .data(data):
                        for message in parser.consume(data) {
                            if let event = Self.event(from: message) {
                                emit(.event(event), to: continuation)
                            }
                        }
                    }
                }
            } catch AppError.unauthorized {
                // No session at all: there is nothing to reconnect with.
                guard !token.isEmpty else { return }
                if !refreshedToken {
                    refreshedToken = true
                    do {
                        _ = try await session.refresh(rejecting: token)
                        continue
                    } catch AppError.unauthorized {
                        return
                    } catch {
                        // Could not reach the auth server; back off below.
                        refreshedToken = false
                    }
                }
            } catch AppError.forbidden {
                return
            } catch {
                // Any other failure is retried.
            }

            if Task.isCancelled { return }
            let delay = Self.backoffSeconds[min(failures, Self.backoffSeconds.count - 1)]
            failures += 1
            let jitter = Double.random(in: 0...(delay * 0.2))
            do {
                try await sleep(.milliseconds(Int((delay + jitter) * 1000)))
            } catch {
                return
            }
        }
    }

    private func emit(_ signal: OrderStreamSignal, to continuation: AsyncStream<OrderStreamSignal>.Continuation) {
        if case .dropped = continuation.yield(signal) {
            // The consumer fell behind and lost events.
            continuation.yield(.resync)
        }
    }

    static func event(from message: SSEMessage) -> OrderEvent? {
        guard let dto = try? JSONDecoder().decode(EventDTO.self, from: Data(message.data.utf8)),
              let type = OrderEventType(rawValue: dto.eventType ?? message.event),
              let order = dto.order?.model()
        else { return nil }
        return OrderEvent(type: type, order: order, actor: dto.actor ?? "", traceID: dto.traceId ?? "")
    }
}
