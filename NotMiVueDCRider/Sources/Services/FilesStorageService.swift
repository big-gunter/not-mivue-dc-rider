import Foundation

/// Protocol abstracting Files-app-exposed local storage (`Documents/Videos/`, `Events/`, `Photos/`).
protocol FilesStorageProviding: Sendable {
    var baseDocumentsURL: URL { get }
    func ensureDirectoryStructure() throws
    func folderURL(for kind: MediaKind) -> URL
    func destinationURL(for item: MediaItem) -> URL
    func existingLocalURL(for item: MediaItem) -> URL?
    func createStagingFileURL(for itemID: String) throws -> URL
    func commitStagedFile(at stagedURL: URL, for item: MediaItem) throws -> URL
    func writeDataAtomically(_ data: Data, filename: String, kind: MediaKind) throws -> URL
    func listSavedMedia() throws -> [MediaItem]
    func deleteFile(at url: URL) throws
    func deleteAllSavedMedia() throws
    func totalUsedBytes() -> Int64
}

/// Manages local dashcam media storage inside the app's `Documents/` directory exposed to Apple Files.
final class FilesStorageService: FilesStorageProviding, @unchecked Sendable {
    let baseDocumentsURL: URL
    private let stagingDirectoryURL: URL
    private let fileManager: FileManager

    init(
        baseDocumentsURL: URL? = nil,
        stagingDirectoryURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        self.baseDocumentsURL = baseDocumentsURL
            ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.stagingDirectoryURL = stagingDirectoryURL
            ?? fileManager.temporaryDirectory.appendingPathComponent("RiderCamStaging", isDirectory: true)
    }

    func ensureDirectoryStructure() throws {
        for kind in MediaKind.allCases {
            let folder = folderURL(for: kind)
            if !fileManager.fileExists(atPath: folder.path) {
                try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }
        if !fileManager.fileExists(atPath: stagingDirectoryURL.path) {
            try fileManager.createDirectory(at: stagingDirectoryURL, withIntermediateDirectories: true)
        }
    }

    func folderURL(for kind: MediaKind) -> URL {
        baseDocumentsURL.appendingPathComponent(kind.folderName, isDirectory: true)
    }

    func destinationURL(for item: MediaItem) -> URL {
        let filename = Self.canonicalFilename(for: item)
        return folderURL(for: item.kind).appendingPathComponent(filename, isDirectory: false)
    }

    func existingLocalURL(for item: MediaItem) -> URL? {
        let candidate = destinationURL(for: item)
        if fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }
        let rawFilenameURL = folderURL(for: item.kind).appendingPathComponent(item.filename, isDirectory: false)
        if fileManager.fileExists(atPath: rawFilenameURL.path) {
            return rawFilenameURL
        }
        return nil
    }

    func createStagingFileURL(for itemID: String) throws -> URL {
        try ensureDirectoryStructure()
        let safeID = itemID.replacingOccurrences(of: "/", with: "_")
        return stagingDirectoryURL.appendingPathComponent("\(safeID)_\(UUID().uuidString).part")
    }

    func commitStagedFile(at stagedURL: URL, for item: MediaItem) throws -> URL {
        try ensureDirectoryStructure()
        guard fileManager.fileExists(atPath: stagedURL.path) else {
            throw DashcamServiceError.storageFailure("Staging file missing.")
        }

        let attrs = try fileManager.attributesOfItem(atPath: stagedURL.path)
        let byteSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard byteSize > 0 else {
            try? fileManager.removeItem(at: stagedURL)
            throw DashcamServiceError.storageFailure("Downloaded file was empty.")
        }

        let targetURL = destinationURL(for: item)
        if fileManager.fileExists(atPath: targetURL.path) {
            try fileManager.removeItem(at: targetURL)
        }
        try fileManager.moveItem(at: stagedURL, to: targetURL)
        return targetURL
    }

    func writeDataAtomically(_ data: Data, filename: String, kind: MediaKind) throws -> URL {
        try ensureDirectoryStructure()
        guard !data.isEmpty else {
            throw DashcamServiceError.storageFailure("Cannot write empty media file.")
        }

        let tempURL = stagingDirectoryURL.appendingPathComponent("\(UUID().uuidString).part")
        try data.write(to: tempURL, options: .atomic)

        let targetURL = folderURL(for: kind).appendingPathComponent(filename, isDirectory: false)
        if fileManager.fileExists(atPath: targetURL.path) {
            try fileManager.removeItem(at: targetURL)
        }
        try fileManager.moveItem(at: tempURL, to: targetURL)
        return targetURL
    }

    func listSavedMedia() throws -> [MediaItem] {
        try ensureDirectoryStructure()
        var items: [MediaItem] = []

        for kind in MediaKind.allCases {
            let dir = folderURL(for: kind)
            let urls = try fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )

            for fileURL in urls where !fileURL.pathExtension.lowercased().hasSuffix("part") {
                let values = try? fileURL.resourceValues(
                    forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey]
                )
                let sizeBytes = Int64(values?.fileSize ?? 0)
                let filename = fileURL.lastPathComponent
                let parsedDate = Self.parseDateFromFilename(filename)
                    ?? values?.creationDate
                    ?? values?.contentModificationDate
                    ?? Date()
                let channel: CameraChannel = filename.localizedCaseInsensitiveContains("rear") ? .rear : .front

                items.append(
                    MediaItem(
                        id: "local_\(kind.rawValue)_\(filename)",
                        filename: filename,
                        channel: channel,
                        kind: kind,
                        createdAt: parsedDate,
                        durationSeconds: kind == .photo ? nil : 60,
                        sizeBytes: sizeBytes,
                        resolutionLabel: kind == .photo ? "1920×1080" : "1080p60",
                        remoteURL: nil,
                        thumbnailURL: nil,
                        localFileURL: fileURL
                    )
                )
            }
        }

        return items.sorted { $0.createdAt > $1.createdAt }
    }

    func deleteFile(at url: URL) throws {
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    func deleteAllSavedMedia() throws {
        for kind in MediaKind.allCases {
            let dir = folderURL(for: kind)
            guard fileManager.fileExists(atPath: dir.path) else { continue }
            let urls = try fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            for url in urls {
                try fileManager.removeItem(at: url)
            }
        }
    }

    func totalUsedBytes() -> Int64 {
        var total: Int64 = 0
        for kind in MediaKind.allCases {
            let dir = folderURL(for: kind)
            guard let urls = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for url in urls {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                total += Int64(size)
            }
        }
        return total
    }

    /// Generates clean human-readable filenames such as `2026-12-01_14-22-10_Front_Event.mp4`.
    static func canonicalFilename(for item: MediaItem) -> String {
        let dateString = filenameDateFormatter.string(from: item.createdAt)
        let ext = (item.filename as NSString).pathExtension.isEmpty
            ? item.kind.fileExtension
            : (item.filename as NSString).pathExtension.lowercased()
        return "\(dateString)_\(item.channel.displayName)_\(item.kind.displayLabel).\(ext)"
    }

    private static func parseDateFromFilename(_ filename: String) -> Date? {
        guard filename.count >= 19 else { return nil }
        let prefix = String(filename.prefix(19))
        return filenameDateFormatter.date(from: prefix)
    }

    private static let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}
