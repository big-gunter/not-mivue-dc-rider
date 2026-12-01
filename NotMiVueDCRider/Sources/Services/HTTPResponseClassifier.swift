import Foundation

/// Classifies raw HTTP responses from MiVue / Novatek dashcam endpoints and detects `"Document Not found"`.
enum HTTPResponseClassifier {
    /// Inspects HTTP status code, headers, and body data to produce a structured `HTTPClassification`.
    static func classify(
        statusCode: Int,
        data: Data,
        contentType: String? = nil,
        endpoint: String
    ) -> HTTPClassification {
        let lowerContentType = contentType?.lowercased() ?? ""

        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

            if isDocumentNotFoundPayload(trimmed) {
                return HTTPClassification(
                    statusCode: statusCode,
                    payloadKind: .documentNotFound,
                    isCapabilityUnsupported: true,
                    summaryLabel: "\(statusCode) — Document Not found (Unsupported)",
                    typedError: .documentNotFound(endpoint: endpoint)
                )
            }

            if trimmed.isEmpty {
                let isErrorStatus = statusCode >= 400
                return HTTPClassification(
                    statusCode: statusCode,
                    payloadKind: .empty,
                    isCapabilityUnsupported: statusCode == 404 || statusCode == 501,
                    summaryLabel: isErrorStatus ? "\(statusCode) Empty" : "\(statusCode) OK (Empty)",
                    typedError: isErrorStatus ? .httpError(statusCode: statusCode) : nil
                )
            }

            let kind = detectTextPayloadKind(trimmed, contentType: lowerContentType)
            if statusCode >= 400 {
                return HTTPClassification(
                    statusCode: statusCode,
                    payloadKind: kind,
                    isCapabilityUnsupported: statusCode == 404 || statusCode == 501,
                    summaryLabel: "\(statusCode) (\(kind.rawValue))",
                    typedError: .httpError(statusCode: statusCode)
                )
            }

            return HTTPClassification(
                statusCode: statusCode,
                payloadKind: kind,
                isCapabilityUnsupported: false,
                summaryLabel: "\(statusCode) OK (\(kind.rawValue))",
                typedError: nil
            )
        }

        if data.isEmpty {
            let isErrorStatus = statusCode >= 400
            return HTTPClassification(
                statusCode: statusCode,
                payloadKind: .empty,
                isCapabilityUnsupported: statusCode == 404 || statusCode == 501,
                summaryLabel: isErrorStatus ? "\(statusCode) Empty" : "\(statusCode) OK (Empty)",
                typedError: isErrorStatus ? .httpError(statusCode: statusCode) : nil
            )
        }

        let isErrorStatus = statusCode >= 400
        return HTTPClassification(
            statusCode: statusCode,
            payloadKind: .binary,
            isCapabilityUnsupported: statusCode == 404 || statusCode == 501,
            summaryLabel: isErrorStatus ? "\(statusCode) Binary" : "\(statusCode) OK (Binary \(data.count) B)",
            typedError: isErrorStatus ? .httpError(statusCode: statusCode) : nil
        )
    }

    /// Detects plain-text or HTML `"Document Not Found"` returned by dashcams on HTTP 200 or 404.
    static func isDocumentNotFoundPayload(_ trimmedText: String) -> Bool {
        let normalized = trimmedText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
            .lowercased()
        if normalized == "document not found" {
            return true
        }
        return normalized.contains("<h1>document not found</h1>")
            || (normalized.contains("document not found") && normalized.contains("<html"))
            || (normalized.contains("document not found") && normalized.contains("<body>"))
    }

    private static func detectTextPayloadKind(_ trimmed: String, contentType: String) -> HTTPPayloadKind {
        let lower = trimmed.lowercased()

        if contentType.contains("application/json") ||
            ((trimmed.hasPrefix("{") || trimmed.hasPrefix("[")) && isValidJSON(trimmed)) {
            return .json
        }

        if contentType.contains("text/html") ||
            lower.hasPrefix("<!doctype html") ||
            lower.hasPrefix("<html") ||
            lower.contains("<html") {
            return .html
        }

        if contentType.contains("xml") ||
            lower.hasPrefix("<?xml") ||
            (trimmed.hasPrefix("<") && trimmed.hasSuffix(">")) {
            return .xml
        }

        let lines = trimmed.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if !lines.isEmpty, lines.allSatisfy({ $0.contains("=") && !$0.hasPrefix("<") }) {
            return .keyValue
        }

        return .plainText
    }

    private static func isValidJSON(_ string: String) -> Bool {
        guard let data = string.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }
}
