import Foundation
import LemirCore

/// `{traceId, errorCodes?, extraMessage?, data?}`. Both backends omit null and
/// empty values, so every member is optional.
struct Envelope<Payload: Decodable>: Decodable {
    var traceId: String?
    var errorCodes: [String]?
    var data: Payload?
}

struct ErrorEnvelope: Decodable {
    var errorCodes: [String]
    var extraMessage: [String: String]
    /// The auth server reports bean-validation failures as a field map in `data`.
    var fieldData: [String: String]

    private enum CodingKeys: String, CodingKey {
        case errorCodes, extraMessage, data
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        errorCodes = (try? container.decodeIfPresent([String].self, forKey: .errorCodes)) ?? []
        extraMessage = (try? container.decodeIfPresent([String: String].self, forKey: .extraMessage)) ?? [:]
        fieldData = (try? container.decodeIfPresent([String: String].self, forKey: .data)) ?? [:]
    }
}

enum ErrorMapping {
    static func error(status: Int, body: Data) -> AppError {
        let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: body)
        let extra = envelope?.extraMessage ?? [:]
        var codes = envelope?.errorCodes ?? []
        var fields: [String: String] = [:]

        if extra["conflict"] != nil || codes.contains("ERROR_OPT_001") {
            return .conflict
        }
        if codes.contains("validation_failed") {
            fields = extra.filter { $0.key != "error" }
        }
        if let key = extra["error"] {
            codes.append(key)
        }
        if codes.isEmpty, fields.isEmpty {
            fields = envelope?.fieldData ?? [:]
        }

        switch status {
        case 401:
            return .unauthorized
        case 403:
            return .forbidden
        case 404:
            return .notFound(code: codes.first)
        case 500...:
            return .server(status: status)
        default:
            return .rejected(codes: codes, fields: fields)
        }
    }
}
