import CoreLocation
import LemirCore

/// Reports positions while a screen is watching.
struct CoreLocationProvider: LocationProviding {
    func updates() -> AsyncStream<LocationUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: LocationUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let task = Task { @MainActor in
            let watcher = LocationWatcher(continuation)
            watcher.start()
            // Holds the watcher until the consumer stops listening.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600))
            }
            watcher.stop()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}

@MainActor
private final class LocationWatcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let continuation: AsyncStream<LocationUpdate>.Continuation
    /// Cached fixes older than this say nothing about where the user is now.
    private nonisolated static let maximumAge: TimeInterval = 20

    init(_ continuation: AsyncStream<LocationUpdate>.Continuation) {
        self.continuation = continuation
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        handle(manager.authorizationStatus)
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.delegate = nil
    }

    private func handle(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.startUpdatingLocation()
        case .denied, .restricted:
            continuation.yield(.denied)
        @unknown default:
            continuation.yield(.unavailable)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.handle(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last,
              location.horizontalAccuracy >= 0,
              -location.timestamp.timeIntervalSinceNow < Self.maximumAge
        else { return }
        let coordinate = Coordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            isPrecise: manager.accuracyAuthorization == .fullAccuracy
        )
        Task { @MainActor in self.continuation.yield(.fix(coordinate)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // "Location unknown" is transient: Core Location keeps trying.
        if (error as? CLError)?.code == .locationUnknown { return }
        Task { @MainActor in self.continuation.yield(.unavailable) }
    }
}
