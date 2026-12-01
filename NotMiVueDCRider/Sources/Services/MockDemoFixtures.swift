import AVFoundation
import CoreGraphics
import Foundation
import UIKit

/// Synthetic Demo Mode fixtures and media file generators (contains zero real user data).
enum MockDemoFixtures {
    static func makeMediaItems(now: Date = Date()) -> [MediaItem] {
        [
            MediaItem(
                id: "demo_event_front_1",
                filename: "20261201_084215_EF.mp4",
                channel: .front,
                kind: .event,
                createdAt: now.addingTimeInterval(-320),
                durationSeconds: 60,
                sizeBytes: 148_200_000,
                resolutionLabel: "1080p60",
                remoteURL: URL(string: "http://192.72.1.1/DCIM/Event/20261201_084215_EF.mp4"),
                thumbnailURL: nil,
                localFileURL: nil
            ),
            MediaItem(
                id: "demo_event_rear_1",
                filename: "20261201_084215_ER.mp4",
                channel: .rear,
                kind: .event,
                createdAt: now.addingTimeInterval(-320),
                durationSeconds: 60,
                sizeBytes: 136_400_000,
                resolutionLabel: "1080p60",
                remoteURL: URL(string: "http://192.72.1.1/DCIM/Event/20261201_084215_ER.mp4"),
                thumbnailURL: nil,
                localFileURL: nil
            ),
            MediaItem(
                id: "demo_loop_front_1",
                filename: "20261201_083900_NF.mp4",
                channel: .front,
                kind: .loop,
                createdAt: now.addingTimeInterval(-515),
                durationSeconds: 60,
                sizeBytes: 142_800_000,
                resolutionLabel: "1080p60",
                remoteURL: URL(string: "http://192.72.1.1/DCIM/Normal/20261201_083900_NF.mp4"),
                thumbnailURL: nil,
                localFileURL: nil
            ),
            MediaItem(
                id: "demo_loop_rear_1",
                filename: "20261201_083900_NR.mp4",
                channel: .rear,
                kind: .loop,
                createdAt: now.addingTimeInterval(-515),
                durationSeconds: 60,
                sizeBytes: 129_600_000,
                resolutionLabel: "1080p60",
                remoteURL: URL(string: "http://192.72.1.1/DCIM/Normal/20261201_083900_NR.mp4"),
                thumbnailURL: nil,
                localFileURL: nil
            ),
            MediaItem(
                id: "demo_photo_front_1",
                filename: "20261201_083512_PF.jpg",
                channel: .front,
                kind: .photo,
                createdAt: now.addingTimeInterval(-740),
                durationSeconds: nil,
                sizeBytes: 2_480_000,
                resolutionLabel: "1920×1080",
                remoteURL: URL(string: "http://192.72.1.1/DCIM/Photo/20261201_083512_PF.jpg"),
                thumbnailURL: nil,
                localFileURL: nil
            ),
            MediaItem(
                id: "demo_loop_front_2",
                filename: "20261201_083200_NF.mp4",
                channel: .front,
                kind: .loop,
                createdAt: now.addingTimeInterval(-930),
                durationSeconds: 60,
                sizeBytes: 141_100_000,
                resolutionLabel: "1080p60",
                remoteURL: URL(string: "http://192.72.1.1/DCIM/Normal/20261201_083200_NF.mp4"),
                thumbnailURL: nil,
                localFileURL: nil
            )
        ]
    }

    static func makeSettings() -> [CameraSetting] {
        makeRecordingSettings() + makeQualityAndAudioSettings()
    }

    private static func makeRecordingSettings() -> [CameraSetting] {
        [
            CameraSetting(
                id: "loop_duration",
                group: .recording,
                title: "Loop Clip Duration",
                subtitle: "Length of each continuous recording segment",
                systemImage: "repeat",
                kind: .picker(options: ["1 min", "3 min", "5 min"], selected: "1 min"),
                availability: .supported,
                warningNote: nil
            ),
            CameraSetting(
                id: "gsensor_sensitivity",
                group: .recording,
                title: "G-Sensor Sensitivity",
                subtitle: "Impact threshold for automatic Event clip lock",
                systemImage: "waveform.path.ecg",
                kind: .picker(options: ["Off", "Low", "Medium", "High"], selected: "Medium"),
                availability: .supported,
                warningNote: nil
            ),
            CameraSetting(
                id: "parking_mode",
                group: .recording,
                title: "Parking Surveillance",
                subtitle: "Probe returned HTTP 200 \"Document Not found\"",
                systemImage: "parkingsign.circle",
                kind: .toggle(isOn: false),
                availability: .unsupported(reason: "Not available on this firmware"),
                warningNote: nil
            )
        ]
    }

    private static func makeQualityAndAudioSettings() -> [CameraSetting] {
        [
            CameraSetting(
                id: "video_resolution",
                group: .videoQuality,
                title: "Resolution & Frame Rate",
                subtitle: "Applies to both Front and Rear channels",
                systemImage: "video.badge.waveform",
                kind: .picker(options: ["1080p60 Dual", "1080p30 Dual", "1080p30 HDR"], selected: "1080p60 Dual"),
                availability: .supported,
                warningNote: "Changing resolution briefly restarts recording."
            ),
            CameraSetting(
                id: "wdr_hdr",
                group: .videoQuality,
                title: "WDR / High Dynamic Range",
                subtitle: "Improves headlight and tunnel contrast",
                systemImage: "sun.max.fill",
                kind: .toggle(isOn: true),
                availability: .supported,
                warningNote: nil
            ),
            CameraSetting(
                id: "mic_recording",
                group: .audioAlerts,
                title: "Microphone Audio",
                subtitle: "Record ambient audio inside video clips",
                systemImage: "mic.fill",
                kind: .toggle(isOn: true),
                availability: .supported,
                warningNote: nil
            ),
            CameraSetting(
                id: "beep_volume",
                group: .audioAlerts,
                title: "Camera Beep Alerts",
                subtitle: "Audible tone on power, lock, and error",
                systemImage: "speaker.wave.2.fill",
                kind: .picker(options: ["Off", "Low", "High"], selected: "Low"),
                availability: .supported,
                warningNote: nil
            ),
            CameraSetting(
                id: "wifi_credentials",
                group: .wifiSystem,
                title: "Wi-Fi Passphrase",
                subtitle: "Not exposed by demo firmware",
                systemImage: "key.fill",
                kind: .info(value: "Managed on camera"),
                availability: .unsupported(reason: "Not available on this firmware"),
                warningNote: "Changing Wi-Fi credentials requires reconnecting."
            )
        ]
    }
}

/// Generates valid local synthetic JPEG and H.264 MP4 files for Demo Mode downloads.
enum MockMediaGenerator {
    static func generateSyntheticJPEG(for item: MediaItem) throws -> Data {
        let size = CGSize(width: 640, height: 360)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            let rect = CGRect(origin: .zero, size: size)
            UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1).setFill()
            context.fill(rect)

            let accent = item.channel == .front
                ? UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1)
                : UIColor(red: 0.65, green: 0.55, blue: 0.98, alpha: 1)
            accent.setStroke()
            context.cgContext.setLineWidth(4)
            context.cgContext.stroke(rect.insetBy(dx: 12, dy: 12))

            let text = "\(item.channel.badgeTitle) SNAPSHOT\n\(item.formattedTimestamp)"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            (text as NSString).draw(at: CGPoint(x: 32, y: 140), withAttributes: attrs)
        }
        guard let data = image.jpegData(compressionQuality: 0.85) else {
            throw DashcamServiceError.storageFailure("Failed to encode demo snapshot.")
        }
        return data
    }

    static func generateSyntheticMP4(at stagedURL: URL, for item: MediaItem) async throws {
        let mp4URL = stagedURL.appendingPathExtension("mp4")
        if FileManager.default.fileExists(atPath: mp4URL.path) {
            try FileManager.default.removeItem(at: mp4URL)
        }

        let width = 640
        let height = 360
        let writer = try AVAssetWriter(outputURL: mp4URL, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let bufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: bufferAttributes
        )

        guard writer.canAdd(input) else {
            throw DashcamServiceError.storageFailure("Cannot configure demo MP4 writer.")
        }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let fps: Int32 = 15
        for frameIndex in 0..<30 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(10))
            }
            if let buffer = makeSyntheticPixelBuffer(
                pool: adaptor.pixelBufferPool,
                width: width,
                height: height,
                frameIndex: frameIndex,
                channel: item.channel
            ) {
                adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frameIndex), timescale: fps))
            }
        }

        input.markAsFinished()
        await writer.finishWriting()

        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try FileManager.default.removeItem(at: stagedURL)
        }
        try FileManager.default.moveItem(at: mp4URL, to: stagedURL)
    }

    private static func makeSyntheticPixelBuffer(
        pool: CVPixelBufferPool?,
        width: Int,
        height: Int,
        frameIndex: Int,
        channel: CameraChannel
    ) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
        } else {
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
        }
        guard let buffer = pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }

        context.setFillColor(red: 0.04, green: 0.06, blue: 0.10, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        context.setFillColor(red: 0.12, green: 0.15, blue: 0.21, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))

        let dashOffset = CGFloat((frameIndex * 16) % 80)
        if channel == .front {
            context.setFillColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.9)
        } else {
            context.setFillColor(red: 0.65, green: 0.55, blue: 0.98, alpha: 0.9)
        }
        for stripe in 0..<4 {
            let yPos = CGFloat(stripe * 45) + dashOffset * 0.4
            if yPos < CGFloat(height / 2) {
                context.fill(CGRect(x: width / 2 - 4, y: Int(yPos), width: 8, height: 22))
            }
        }

        return buffer
    }
}
