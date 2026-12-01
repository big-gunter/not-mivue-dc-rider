import Foundation
import XCTest

@testable import NotMiVueDCRider

final class FilesStorageServiceTests: XCTestCase {
    private var tempRootURL: URL!
    private var storage: FilesStorageService!

    override func setUpWithError() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotMiVueTests_\(UUID().uuidString)", isDirectory: true)
        tempRootURL = base
        storage = FilesStorageService(
            baseDocumentsURL: base.appendingPathComponent("Documents", isDirectory: true),
            stagingDirectoryURL: base.appendingPathComponent("Staging", isDirectory: true)
        )
    }

    override func tearDownWithError() throws {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
    }

    func testDirectoryCreationAtomicWriteListingAndDeletion() throws {
        try storage.ensureDirectoryStructure()

        for kind in MediaKind.allCases {
            XCTAssertTrue(FileManager.default.fileExists(atPath: storage.folderURL(for: kind).path))
        }

        let item = MediaItem(
            id: "test_event_1",
            filename: "20261201_084215_EF.mp4",
            channel: .front,
            kind: .event,
            createdAt: Date(timeIntervalSince1970: 1_796_114_535),
            durationSeconds: 60,
            sizeBytes: 128,
            resolutionLabel: "1080p60",
            remoteURL: nil,
            thumbnailURL: nil,
            localFileURL: nil
        )

        let stagedURL = try storage.createStagingFileURL(for: item.id)
        try Data("synthetic-mp4-bytes".utf8).write(to: stagedURL, options: .atomic)

        let committedURL = try storage.commitStagedFile(at: stagedURL, for: item)
        XCTAssertTrue(FileManager.default.fileExists(atPath: committedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        XCTAssertEqual(committedURL.deletingLastPathComponent().lastPathComponent, "Events")

        let listed = try storage.listSavedMedia()
        XCTAssertEqual(listed.count, 1)
        XCTAssertEqual(listed.first?.localFileURL, committedURL)
        XCTAssertGreaterThan(storage.totalUsedBytes(), 0)

        try storage.deleteFile(at: committedURL)
        let afterDelete = try storage.listSavedMedia()
        XCTAssertTrue(afterDelete.isEmpty)
    }
}
