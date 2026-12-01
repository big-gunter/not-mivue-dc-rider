import Foundation
import Network

/// Request target descriptor for streaming HTTP downloads.
struct HTTPRequestTarget: Sendable {
    let host: String
    let port: UInt16
    let pathAndQuery: String
    let timeout: TimeInterval

    init(host: String, port: UInt16 = 80, pathAndQuery: String, timeout: TimeInterval = 30.0) {
        self.host = host
        self.port = port
        self.pathAndQuery = pathAndQuery
        self.timeout = timeout
    }
}

/// Parsed HTTP/1.1 response header block tolerant of bare firmware lines (e.g. `writing settings to Flash`).
struct LenientHTTPResponseHead: Equatable, Sendable {
    let statusCode: Int
    let reasonPhrase: String
    let headers: [String: String]
    let rawHeaderLines: [String]

    var contentLength: Int64? {
        guard let raw = headerValue(for: "Content-Length") else { return nil }
        return Int64(raw.trimmingCharacters(in: .whitespaces))
    }

    var isChunked: Bool {
        headerValue(for: "Transfer-Encoding")?.lowercased().contains("chunked") == true
    }

    func headerValue(for name: String) -> String? {
        let lower = name.lowercased()
        return headers.first { $0.key.lowercased() == lower }?.value
    }
}

/// Complete HTTP/1.1 response returned by `LenientHTTPClient`.
struct LenientHTTPResponse: Equatable, Sendable {
    let head: LenientHTTPResponseHead
    let body: Data

    var statusCode: Int { head.statusCode }
    var headers: [String: String] { head.headers }
    var rawHeaderLines: [String] { head.rawHeaderLines }
}

/// Abstraction over `LenientHTTPClient` enabling deterministic unit testing of `LiveHTTPDashcamClient`.
protocol HTTPTransportClient: Sendable {
    func get(
        host: String,
        port: UInt16,
        pathAndQuery: String,
        timeout: TimeInterval
    ) async throws -> LenientHTTPResponse

    func downloadToFile(
        target: HTTPRequestTarget,
        destinationURL: URL,
        progress: @escaping @Sendable (Double, Double) -> Void
    ) async throws -> LenientHTTPResponseHead
}

/// Lightweight `Network.framework` HTTP/1.1 client tolerating malformed header lines injected by AIT firmware.
final class LenientHTTPClient: HTTPTransportClient, @unchecked Sendable {
    static let mimickedUserAgent = "Navman%20MiVue%20Pro/211 CFNetwork/3896.200.61 Darwin/27.2.0"

    func get(
        host: String,
        port: UInt16 = 80,
        pathAndQuery: String,
        timeout: TimeInterval = 5.0
    ) async throws -> LenientHTTPResponse {
        try await fetchInternal(
            target: HTTPRequestTarget(host: host, port: port, pathAndQuery: pathAndQuery, timeout: timeout),
            maxBodyBytes: nil
        )
    }

    /// Reads only headers and up to `maxBodyBytes` (cancelling immediately) — safe for live MJPEG stream probes.
    func probeHeadAndPrefix(
        host: String,
        port: UInt16 = 80,
        pathAndQuery: String,
        maxBodyBytes: Int = 512,
        timeout: TimeInterval = 3.0
    ) async throws -> LenientHTTPResponse {
        try await fetchInternal(
            target: HTTPRequestTarget(host: host, port: port, pathAndQuery: pathAndQuery, timeout: timeout),
            maxBodyBytes: maxBodyBytes
        )
    }

    func downloadToFile(
        target: HTTPRequestTarget,
        destinationURL: URL,
        progress: @escaping @Sendable (Double, Double) -> Void
    ) async throws -> LenientHTTPResponseHead {
        guard let nwPort = NWEndpoint.Port(rawValue: target.port) else {
            throw DashcamServiceError.invalidResponse
        }

        let connection = NWConnection(host: NWEndpoint.Host(target.host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "org.notmivue.lenienthttp.download.\(UUID().uuidString)")
        let requestData = Self.buildGETRequest(host: target.host, pathAndQuery: target.pathAndQuery)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let driver = DownloadTransferDriver(
                    connection: connection,
                    queue: queue,
                    requestData: requestData,
                    destinationURL: destinationURL,
                    timeout: target.timeout,
                    progress: progress,
                    continuation: continuation
                )
                driver.start()
            }
        } onCancel: {
            connection.cancel()
        }
    }

    private func fetchInternal(target: HTTPRequestTarget, maxBodyBytes: Int?) async throws -> LenientHTTPResponse {
        guard let nwPort = NWEndpoint.Port(rawValue: target.port) else {
            throw DashcamServiceError.invalidResponse
        }

        let connection = NWConnection(host: NWEndpoint.Host(target.host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "org.notmivue.lenienthttp.get.\(UUID().uuidString)")
        let requestData = Self.buildGETRequest(host: target.host, pathAndQuery: target.pathAndQuery)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let driver = BufferedHTTPDriver(
                    connection: connection,
                    queue: queue,
                    requestData: requestData,
                    timeout: target.timeout,
                    maxBodyBytes: maxBodyBytes,
                    continuation: continuation
                )
                driver.start()
            }
        } onCancel: {
            connection.cancel()
        }
    }

    // MARK: - Pure HTTP Parsing Helpers

    static func buildGETRequest(host: String, pathAndQuery: String) -> Data {
        let normalizedPath = pathAndQuery.hasPrefix("/") ? pathAndQuery : "/\(pathAndQuery)"
        let raw = [
            "GET \(normalizedPath) HTTP/1.1",
            "Host: \(host)",
            "User-Agent: \(mimickedUserAgent)",
            "Accept: */*",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")
        return Data(raw.utf8)
    }

    /// Parses a complete raw HTTP response (tolerable of bare header lines without `:`).
    static func parseResponse(from rawData: Data) throws -> LenientHTTPResponse {
        guard let split = findHeaderBodySplit(in: rawData) else {
            throw DashcamServiceError.invalidResponse
        }
        let headerData = rawData.subdata(in: rawData.startIndex..<split.headerEndIndex)
        let rawBody = rawData.subdata(in: split.bodyStartIndex..<rawData.endIndex)
        let head = try parseHeaderBlock(headerData)

        let body: Data
        if head.isChunked {
            body = decodeChunkedBody(rawBody)
        } else if let length = head.contentLength, length >= 0, rawBody.count >= Int(length) {
            body = rawBody.prefix(Int(length))
        } else {
            body = rawBody
        }
        return LenientHTTPResponse(head: head, body: body)
    }

    /// Parses HTTP status line and header lines, safely tolerating malformed bare lines like `writing settings to Flash`.
    static func parseHeaderBlock(_ headerData: Data) throws -> LenientHTTPResponseHead {
        guard let headerText = String(data: headerData, encoding: .utf8)
            ?? String(data: headerData, encoding: .isoLatin1) else {
            throw DashcamServiceError.invalidResponse
        }

        let lines = headerText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .filter { !$0.isEmpty }

        guard let statusLine = lines.first else {
            throw DashcamServiceError.invalidResponse
        }

        let statusParts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard statusParts.count >= 2,
              statusParts[0].uppercased().hasPrefix("HTTP/"),
              let statusCode = Int(statusParts[1]) else {
            throw DashcamServiceError.invalidResponse
        }

        let reasonPhrase = statusParts.count >= 3 ? String(statusParts[2]) : ""
        var headers: [String: String] = [:]
        var rawLines: [String] = []

        for line in lines.dropFirst() {
            rawLines.append(line)
            if let colonIndex = line.firstIndex(of: ":") {
                let key = String(line[..<colonIndex]).trimmingCharacters(in: .whitespaces)
                let valIndex = line.index(after: colonIndex)
                let value = String(line[valIndex...]).trimmingCharacters(in: .whitespaces)
                if !key.isEmpty {
                    headers[key] = value
                }
            }
        }

        return LenientHTTPResponseHead(
            statusCode: statusCode,
            reasonPhrase: reasonPhrase,
            headers: headers,
            rawHeaderLines: rawLines
        )
    }

    static func findHeaderBodySplit(in data: Data) -> (headerEndIndex: Int, bodyStartIndex: Int)? {
        let crlf = Data([0x0D, 0x0A, 0x0D, 0x0A])
        if let range = data.range(of: crlf) {
            return (range.lowerBound, range.upperBound)
        }
        let lf = Data([0x0A, 0x0A])
        if let range = data.range(of: lf) {
            return (range.lowerBound, range.upperBound)
        }
        return nil
    }

    static func decodeChunkedBody(_ raw: Data) -> Data {
        var result = Data()
        var cursor = raw.startIndex
        let crlf = Data([0x0D, 0x0A])

        while cursor < raw.endIndex {
            guard let lineRange = raw.range(of: crlf, in: cursor..<raw.endIndex) else {
                break
            }
            let sizeLineData = raw.subdata(in: cursor..<lineRange.lowerBound)
            guard let sizeLine = String(data: sizeLineData, encoding: .ascii) else { break }
            let hexPart = sizeLine.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkSize = Int(hexPart, radix: 16), chunkSize >= 0 else { break }

            cursor = lineRange.upperBound
            if chunkSize == 0 {
                break
            }
            let chunkEnd = min(raw.endIndex, cursor + chunkSize)
            result.append(raw.subdata(in: cursor..<chunkEnd))
            cursor = min(raw.endIndex, chunkEnd + 2)
        }

        return result
    }

    static func mapNWError(_ error: NWError) -> Error {
        switch error {
        case .posix(let code) where code == .ETIMEDOUT:
            return DashcamServiceError.timeout
        case .posix(let code) where code == .ECONNREFUSED || code == .ENETUNREACH || code == .EHOSTUNREACH:
            return DashcamServiceError.networkUnreachable
        default:
            return DashcamServiceError.networkUnreachable
        }
    }
}

private final class BufferedHTTPDriver: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let requestData: Data
    private let timeout: TimeInterval
    private let maxBodyBytes: Int?

    private let lock = NSLock()
    private var retainedSelf: BufferedHTTPDriver?
    private var continuation: CheckedContinuation<LenientHTTPResponse, Error>?
    private var buffer = Data()
    private var parsedHead: LenientHTTPResponseHead?
    private var bodyStartIndex: Int = 0
    private var timeoutWorkItem: DispatchWorkItem?

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        requestData: Data,
        timeout: TimeInterval,
        maxBodyBytes: Int?,
        continuation: CheckedContinuation<LenientHTTPResponse, Error>
    ) {
        self.connection = connection
        self.queue = queue
        self.requestData = requestData
        self.timeout = timeout
        self.maxBodyBytes = maxBodyBytes
        self.continuation = continuation
    }

    func start() {
        let timeoutItem = DispatchWorkItem { [weak self] in
            self?.finish(with: .failure(DashcamServiceError.timeout))
        }
        lock.lock()
        retainedSelf = self
        timeoutWorkItem = timeoutItem
        lock.unlock()
        queue.asyncAfter(deadline: .now() + timeout, execute: timeoutItem)

        connection.stateUpdateHandler = { [weak self] state in
            self?.handleState(state)
        }
        connection.start(queue: queue)
    }

    private func handleState(_ state: NWConnection.State) {
        switch state {
        case .ready:
            connection.send(content: requestData, completion: .contentProcessed { [weak self] error in
                if let error {
                    self?.finish(with: .failure(LenientHTTPClient.mapNWError(error)))
                } else {
                    self?.receiveNextChunk()
                }
            })
        case .waiting(let error):
            if Self.shouldFailFast(on: error) {
                finish(with: .failure(LenientHTTPClient.mapNWError(error)))
            }
        case .failed(let error):
            finish(with: .failure(LenientHTTPClient.mapNWError(error)))
        case .cancelled:
            finish(with: .failure(DashcamServiceError.cancelled))
        default:
            break
        }
    }

    private static func shouldFailFast(on error: NWError) -> Bool {
        if case .posix(let code) = error {
            return code == .ECONNREFUSED || code == .ENETUNREACH || code == .EHOSTUNREACH
        }
        return false
    }

    private func receiveNextChunk() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
            }

            if let response = self.tryExtractCompletedResponse() {
                self.finish(with: .success(response))
                return
            }

            if isComplete || error != nil {
                self.handleCompletionOrError(error)
                return
            }

            self.receiveNextChunk()
        }
    }

    private func tryExtractCompletedResponse() -> LenientHTTPResponse? {
        if parsedHead == nil, let split = LenientHTTPClient.findHeaderBodySplit(in: buffer) {
            let headerData = buffer.subdata(in: buffer.startIndex..<split.headerEndIndex)
            guard let head = try? LenientHTTPClient.parseHeaderBlock(headerData) else {
                return nil
            }
            parsedHead = head
            bodyStartIndex = split.bodyStartIndex
        }

        guard let head = parsedHead else { return nil }
        let currentBodyCount = buffer.endIndex - bodyStartIndex
        if let maxBodyBytes {
            if head.statusCode >= 400 || currentBodyCount >= maxBodyBytes {
                let sliceCount = min(currentBodyCount, maxBodyBytes)
                let slice = buffer.subdata(in: bodyStartIndex..<(bodyStartIndex + sliceCount))
                return LenientHTTPResponse(head: head, body: slice)
            }
            if !head.isChunked, let expected = head.contentLength, Int64(currentBodyCount) >= expected {
                let sliceCount = min(currentBodyCount, maxBodyBytes)
                let slice = buffer.subdata(in: bodyStartIndex..<(bodyStartIndex + sliceCount))
                return LenientHTTPResponse(head: head, body: slice)
            }
            return nil
        }
        if !head.isChunked, let expected = head.contentLength, Int64(currentBodyCount) >= expected {
            let body = buffer.subdata(in: bodyStartIndex..<(bodyStartIndex + Int(expected)))
            return LenientHTTPResponse(head: head, body: body)
        }
        return nil
    }

    private func handleCompletionOrError(_ incomingError: Error?) {
        do {
            let response = try LenientHTTPClient.parseResponse(from: buffer)
            finish(with: .success(response))
        } catch {
            if let nwError = incomingError as? NWError {
                finish(with: .failure(LenientHTTPClient.mapNWError(nwError)))
            } else if let incomingError {
                finish(with: .failure(incomingError))
            } else {
                finish(with: .failure(error))
            }
        }
    }

    private func finish(with result: Result<LenientHTTPResponse, Error>) {
        lock.lock()
        guard let cont = continuation else {
            lock.unlock()
            return
        }
        continuation = nil
        let timeoutItem = timeoutWorkItem
        timeoutWorkItem = nil
        retainedSelf = nil
        lock.unlock()

        timeoutItem?.cancel()
        connection.stateUpdateHandler = nil
        connection.cancel()
        cont.resume(with: result)
    }
}
