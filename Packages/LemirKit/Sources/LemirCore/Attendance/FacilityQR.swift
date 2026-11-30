import Foundation

public enum FacilityQRError: Error, Equatable, Sendable {
    case invalid
    case expired
}

/// Reads the facility id from either kind of QR code in use:
/// the JSON the web app prints, or the signed token the auth server generates.
/// The app cannot verify the signature, so this only checks the user is looking
/// at the right poster; the server checks the location.
public enum FacilityQR {
    static let tokenAudience = "FACILITY_QR"

    public static func facilityID(from text: String, now: Date) throws(FacilityQRError) -> Int {
        let value = text.trimmed
        if value.hasPrefix("{") { return try fromJSON(value) }
        return try fromToken(value, now: now)
    }

    /// The poster text the web client prints, for showing a facility's code.
    public static func posterPayload(for facility: Facility) -> String {
        struct Poster: Encodable {
            var id: String
            var name: String
            var address: String
            var latitude: Double
            var longitude: Double
            var allowDistance: Int
            var active: Bool
        }
        let poster = Poster(
            id: String(facility.id),
            name: facility.name,
            address: facility.address,
            latitude: facility.latitude,
            longitude: facility.longitude,
            allowDistance: facility.allowDistance,
            active: facility.isActive
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(poster)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private static func fromJSON(_ text: String) throws(FacilityQRError) -> Int {
        guard let object = jsonObject(Data(text.utf8)),
              object["name"] is String,
              object["latitude"] != nil, object["longitude"] != nil,
              let id = integer(object["id"])
        else { throw .invalid }
        return id
    }

    private static func fromToken(_ text: String, now: Date) throws(FacilityQRError) -> Int {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw .invalid }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64), let claims = jsonObject(data) else { throw .invalid }
        let audiences = (claims["aud"] as? [String]) ?? (claims["aud"] as? String).map { [$0] } ?? []
        guard audiences.contains(tokenAudience), let id = integer(claims["sub"]) else { throw .invalid }
        if let expiry = integer(claims["exp"]), Double(expiry) <= now.timeIntervalSince1970 {
            throw .expired
        }
        return id
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func integer(_ value: Any?) -> Int? {
        if let text = value as? String { return Int(text) }
        return (value as? NSNumber)?.intValue
    }
}

extension Facility {
    public var posterPayload: String { FacilityQR.posterPayload(for: self) }
}
