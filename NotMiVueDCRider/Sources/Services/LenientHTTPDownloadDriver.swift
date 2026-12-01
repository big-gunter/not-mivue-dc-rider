import Foundation
import Network

/// Streams HTTP/1.1 response bodies directly to disk using `NWConnection` without buffering large videos in RAM.
final class DownloadTransferDriver: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let requestData: Data
    private let destinationURL: URL
    private let timeout: TimeInterval
    private let progress: @Sendable (Double, Double) -> Void

    private let lock = NSLock()
    private var retainedSelf: DownloadTransferDriver?
    private var continuation: CheckedContinuation<LenientHTTPResponseHead, Error>?
    private var headerBuffer = Data()
    private var parsedHead: LenientHTTPResponseHead?
    private var fileHandle: FileHandle?
    private var bytesWritten: Int64 = 0
    private var timeoutWorkItem: DispatchWorkItem?
    private var transferStart = ContinuousClock.now

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        requestData: Data,
        destinationURL: URL,
        timeout: TimeInterval,
        progress: @escaping @Sendable (Double, Double) -> Void,
        continuation: CheckedContinuation<LenientHTTPResponseHead, Error>
    ) {
        self.connection = connection
        self.queue = queue
        self.requestData = requestData
        self.destinationURL = destinationURL
        self.timeout = timeout
        self.progress = progress
        self.continuation = continuation
    }

    func start() {
        lock.lock()
        retainedSelf = self
        lock.unlock()
        resetInactivityTimeout()
        connection.stateUpdateHandler = { [weak self] state in
            self?.handleState(state)
        }
        connection.start(queue: queue)
    }

    private func resetInactivityTimeout() {
        lock.lock()
        timeoutWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.finish(with: .failure(DashcamServiceError.timeout))
        }
        timeoutWorkItem = item
        lock.unlock()
        queue.asyncAfter(deadline: .now() + timeout, execute: item)
    }

    private func handleState(_ state: NWConnection.State) {
        switch state {
        case .ready:
            transferStart = ContinuousClock.now
            connection.send(content: requestData, completion: .contentProcessed { [weak self] error in
                if let error {
                    self?.finish(with: .failure(LenientHTTPClient.mapNWError(error)))
                } else {
                    self?.receiveChunk()
                }
            })
        case .waiting(let error):
            if case .posix(let code) = error,
               code == .ECONNREFUSED || code == .ENETUNREACH || code == .EHOSTUNREACH {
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

    private func receiveChunk() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            self.resetInactivityTimeout()

            if let data, !data.isEmpty {
                do {
                    try self.processReceivedBytes(data)
                } catch {
                    self.finish(with: .failure(error))
                    return
                }
            }

            if let head = self.parsedHead, let expected = head.contentLength, expected > 0, self.bytesWritten >= expected {
                self.finish(with: .success(head))
                return
            }

            if isComplete {
                if let head = self.parsedHead {
                    self.finish(with: .success(head))
                } else {
                    self.finish(with: .failure(DashcamServiceError.invalidResponse))
                }
                return
            }

            if let error {
                self.finish(with: .failure(LenientHTTPClient.mapNWError(error)))
                return
            }

            self.receiveChunk()
        }
    }

    private func processReceivedBytes(_ data: Data) throws {
        if parsedHead == nil {
            headerBuffer.append(data)
            guard let split = LenientHTTPClient.findHeaderBodySplit(in: headerBuffer) else {
                return
            }
            let headData = headerBuffer.subdata(in: headerBuffer.startIndex..<split.headerEndIndex)
            let head = try LenientHTTPClient.parseHeaderBlock(headData)
            parsedHead = head

            guard (200..<300).contains(head.statusCode) else {
                if head.statusCode == 404 {
                    throw DashcamServiceError.documentNotFound(endpoint: destinationURL.lastPathComponent)
                }
                throw DashcamServiceError.httpError(statusCode: head.statusCode)
            }
            if head.isChunked {
                throw DashcamServiceError.storageFailure(
                    "Unsupported chunked transfer encoding on binary media download."
                )
            }

            FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
            fileHandle = try FileHandle(forWritingTo: destinationURL)

            let initialBody = headerBuffer.subdata(in: split.bodyStartIndex..<headerBuffer.endIndex)
            headerBuffer.removeAll(keepingCapacity: false)
            if !initialBody.isEmpty {
                try writeBodySlice(initialBody, head: head)
            }
        } else if let head = parsedHead {
            try writeBodySlice(data, head: head)
        }
    }

    private func writeBodySlice(_ slice: Data, head: LenientHTTPResponseHead) throws {
        guard let fileHandle else {
            throw DashcamServiceError.storageFailure("Destination file handle unavailable.")
        }
        let sliceToWrite: Data
        if let expected = head.contentLength {
            let remaining = Int(max(0, expected - bytesWritten))
            sliceToWrite = slice.prefix(remaining)
        } else {
            sliceToWrite = slice
        }
        guard !sliceToWrite.isEmpty else { return }

        try fileHandle.write(contentsOf: sliceToWrite)
        bytesWritten += Int64(sliceToWrite.count)

        let elapsed = ContinuousClock.now - transferStart
        let seconds = max(0.01, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
        let bps = Double(bytesWritten) / seconds
        let fraction = head.contentLength.map { $0 > 0 ? min(1.0, Double(bytesWritten) / Double($0)) : 0 } ?? 0.5
        progress(fraction, bps)
    }

    private func finish(with result: Result<LenientHTTPResponseHead, Error>) {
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
        try? fileHandle?.close()
        fileHandle = nil
        connection.stateUpdateHandler = nil
        connection.cancel()

        if case .failure = result {
            try? FileManager.default.removeItem(at: destinationURL)
        }
        cont.resume(with: result)
    }
}
