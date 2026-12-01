import Foundation
import SwiftUI
import UIKit
import XCTest

@testable import NotMiVueDCRider

final class MediaPlaybackTests: XCTestCase {
    func testPlaybackPreflightSucceedsForValidSyntheticMP4() async throws {
        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaybackTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempBase, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempBase) }

        let item = MediaItem(
            id: "clip_valid",
            filename: "VALID.mp4",
            channel: .front,
            kind: .loop,
            createdAt: Date(),
            durationSeconds: 2,
            sizeBytes: 1024,
            resolutionLabel: "640x360",
            remoteURL: nil,
            thumbnailURL: nil,
            localFileURL: nil
        )
        let mp4URL = tempBase.appendingPathComponent("clip_valid.mp4")
        try await MockMediaGenerator.generateSyntheticMP4(at: mp4URL, for: item)

        let result = await PlaybackPreflight.inspectVideo(at: mp4URL)
        XCTAssertEqual(result, .playable(mp4URL))
    }

    func testPlaybackPreflightFailsCleanlyForMissingEmptyAndCorruptFiles() async throws {
        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaybackFailureTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempBase, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempBase) }

        let missingURL = tempBase.appendingPathComponent("missing.mp4")
        let missingResult = await PlaybackPreflight.inspectVideo(at: missingURL)
        guard case .failed = missingResult else {
            return XCTFail("Expected .failed for missing file")
        }

        let emptyURL = tempBase.appendingPathComponent("empty.mp4")
        try Data().write(to: emptyURL)
        let emptyResult = await PlaybackPreflight.inspectVideo(at: emptyURL)
        guard case .failed = emptyResult else {
            return XCTFail("Expected .failed for 0-byte file")
        }

        let corruptURL = tempBase.appendingPathComponent("corrupt.mp4")
        try Data("not-a-valid-mp4-container".utf8).write(to: corruptURL)
        let corruptResult = await PlaybackPreflight.inspectVideo(at: corruptURL)
        guard case .failed = corruptResult else {
            return XCTFail("Expected .failed for corrupt MP4 bytes")
        }
    }

    @MainActor
    func testMediaPlaybackSheetMountsCleanlyInHostingController() async throws {
        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaybackHostTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempBase, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempBase) }

        let storage = FilesStorageService(
            baseDocumentsURL: tempBase.appendingPathComponent("Documents", isDirectory: true),
            stagingDirectoryURL: tempBase.appendingPathComponent("Staging", isDirectory: true)
        )
        let store = AppStore(storageService: storage)

        let item = MediaItem(
            id: "clip_host",
            filename: "HOST.mp4",
            channel: .front,
            kind: .loop,
            createdAt: Date(),
            durationSeconds: 2,
            sizeBytes: 2048,
            resolutionLabel: "640x360",
            remoteURL: nil,
            thumbnailURL: nil,
            localFileURL: tempBase.appendingPathComponent("nonexistent_for_host.mp4")
        )

        let controller = UIHostingController(
            rootView: MediaPlaybackSheet(item: item)
                .environment(store)
        )
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.view)
    }
}
