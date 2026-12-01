import CoreMedia
import Foundation

/// Parsed video media track metadata extracted from an RTSP `DESCRIBE` SDP payload.
struct RTSPSessionDescription: Equatable, Sendable {
    let payloadType: Int
    let controlURL: URL
    let sps: Data?
    let pps: Data?
    let sessionName: String?
}

/// Parses SDP (`application/sdp`) responses from LIVE555 / AIT RTSP servers.
enum RTSPSessionDescriptionParser {
    static func parse(sdp: String, contentBase: URL?, fallbackURL: URL) -> RTSPSessionDescription? {
        let lines = sdp
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var state = SDPParseAccumulator()
        for line in lines {
            if line.hasPrefix("s=") {
                state.sessionName = String(line.dropFirst(2))
            } else if line.hasPrefix("m=") {
                let mediaDesc = String(line.dropFirst(2))
                state.inVideoSection = mediaDesc.lowercased().hasPrefix("video ")
                if state.inVideoSection {
                    state.videoPayloadTypes = mediaDesc.split(separator: " ").dropFirst(3).compactMap { Int($0) }
                }
            } else if !state.inVideoSection {
                if line.hasPrefix("a=control:") {
                    state.sessionControl = String(line.dropFirst("a=control:".count))
                }
            } else {
                parseVideoAttribute(line: line, into: &state)
            }
        }

        guard let payloadType = state.h264PayloadType ?? state.videoPayloadTypes.first else { return nil }
        let controlURL = resolveControlURL(
            trackControl: state.videoControl ?? state.sessionControl,
            baseURL: contentBase ?? fallbackURL
        )
        return RTSPSessionDescription(
            payloadType: payloadType,
            controlURL: controlURL,
            sps: state.sps,
            pps: state.pps,
            sessionName: state.sessionName
        )
    }

    private struct SDPParseAccumulator {
        var sessionName: String?
        var sessionControl: String?
        var inVideoSection = false
        var videoPayloadTypes: [Int] = []
        var h264PayloadType: Int?
        var videoControl: String?
        var sps: Data?
        var pps: Data?
    }

    private static func parseVideoAttribute(line: String, into state: inout SDPParseAccumulator) {
        if line.hasPrefix("a=rtpmap:") {
            let value = String(line.dropFirst("a=rtpmap:".count))
            let parts = value.split(separator: " ", maxSplits: 1)
            if parts.count == 2, let pt = Int(parts[0]), parts[1].uppercased().contains("H264") {
                state.h264PayloadType = pt
            }
        } else if line.hasPrefix("a=fmtp:") {
            let parsed = parseSpropParameterSets(from: String(line.dropFirst("a=fmtp:".count)))
            if let parsedSPS = parsed.sps { state.sps = parsedSPS }
            if let parsedPPS = parsed.pps { state.pps = parsedPPS }
        } else if line.hasPrefix("a=control:") {
            state.videoControl = String(line.dropFirst("a=control:".count))
        }
    }

    static func resolveControlURL(trackControl: String?, baseURL: URL) -> URL {
        guard let track = trackControl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !track.isEmpty,
              track != "*" else {
            return baseURL
        }
        if track.lowercased().hasPrefix("rtsp://"), let absolute = URL(string: track) {
            return absolute
        }
        let baseString = baseURL.absoluteString
        let normalizedBase = baseString.hasSuffix("/") ? baseString : "\(baseString)/"
        let trimmedTrack = track.hasPrefix("/") ? String(track.dropFirst()) : track
        return URL(string: "\(normalizedBase)\(trimmedTrack)") ?? baseURL
    }

    private static func parseSpropParameterSets(from fmtp: String) -> (sps: Data?, pps: Data?) {
        guard let range = fmtp.range(of: "sprop-parameter-sets=", options: .caseInsensitive) else {
            return (nil, nil)
        }
        let afterKey = String(fmtp[range.upperBound...])
        let valueToken = afterKey.split(separator: ";", maxSplits: 1).first.map(String.init) ?? afterKey
        let parts = valueToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ",", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        let sps = parts.first.flatMap { Data(base64Encoded: $0) }
        let pps = parts.count >= 2 ? Data(base64Encoded: parts[1]) : nil
        return (sps, pps)
    }
}

/// Decodes RFC 6184 H.264 RTP packets (Single NAL, STAP-A, FU-A) into AVCC `CMSampleBuffer` frames.
final class H264RTPDepacketizer {
    private let expectedPayloadType: Int?
    private(set) var sps: Data?
    private(set) var pps: Data?
    private(set) var formatDescription: CMVideoFormatDescription?

    private var expectedNextSequence: UInt16?
    private var fragmentBuffer = Data()
    private var fragmentTimestamp: UInt32 = 0
    private var isAssemblingFragment = false
    private var firstRTPTimestamp: UInt32?

    var videoDimensions: CMVideoDimensions? {
        formatDescription.map { CMVideoFormatDescriptionGetDimensions($0) }
    }

    init(sps: Data? = nil, pps: Data? = nil, payloadType: Int? = nil) {
        self.sps = sps
        self.pps = pps
        self.expectedPayloadType = payloadType
        rebuildFormatDescriptionIfReady()
    }

    /// Processes a single RTP packet payload (without the 4-byte `$` RTSP framing header).
    func processRTPPacket(_ rtpData: Data) -> [CMSampleBuffer] {
        guard rtpData.count > 12 else { return [] }

        let b0 = rtpData[rtpData.startIndex]
        let b1 = rtpData[rtpData.startIndex + 1]
        let version = (b0 >> 6) & 0x03
        guard version == 2 else { return [] }

        let hasPadding = (b0 & 0x20) != 0
        let hasExtension = (b0 & 0x10) != 0
        let csrcCount = Int(b0 & 0x0F)
        let payloadType = Int(b1 & 0x7F)

        if let expectedPayloadType, payloadType != expectedPayloadType {
            return []
        }

        let seqHigh = UInt16(rtpData[rtpData.startIndex + 2]) << 8
        let seqLow = UInt16(rtpData[rtpData.startIndex + 3])
        let sequence = seqHigh | seqLow

        let rtpTimestamp = (UInt32(rtpData[rtpData.startIndex + 4]) << 24)
            | (UInt32(rtpData[rtpData.startIndex + 5]) << 16)
            | (UInt32(rtpData[rtpData.startIndex + 6]) << 8)
            | UInt32(rtpData[rtpData.startIndex + 7])

        var offset = 12 + csrcCount * 4
        guard rtpData.count > offset else { return [] }

        if hasExtension {
            guard rtpData.count >= offset + 4 else { return [] }
            let extLenWords = (Int(rtpData[rtpData.startIndex + offset + 2]) << 8)
                | Int(rtpData[rtpData.startIndex + offset + 3])
            offset += 4 + extLenWords * 4
        }

        var endOffset = rtpData.count
        if hasPadding {
            let padLength = Int(rtpData[rtpData.endIndex - 1])
            guard padLength > 0, endOffset - offset >= padLength else { return [] }
            endOffset -= padLength
        }

        guard endOffset > offset else { return [] }

        if let expectedNextSequence, sequence != expectedNextSequence {
            // Discard incomplete FU-A fragment on sequence gap
            resetFragmentState()
        }
        expectedNextSequence = sequence &+ 1

        let payload = rtpData.subdata(in: (rtpData.startIndex + offset)..<(rtpData.startIndex + endOffset))
        return processH264Payload(payload, rtpTimestamp: rtpTimestamp)
    }

    private func processH264Payload(_ payload: Data, rtpTimestamp: UInt32) -> [CMSampleBuffer] {
        guard let firstByte = payload.first else { return [] }
        let nalType = firstByte & 0x1F

        switch nalType {
        case 1...23:
            resetFragmentState()
            if let sample = processNALUnit(payload, rtpTimestamp: rtpTimestamp) {
                return [sample]
            }
            return []

        case 24:
            resetFragmentState()
            return processSTAPA(payload, rtpTimestamp: rtpTimestamp)

        case 28:
            if let sample = processFUA(payload, rtpTimestamp: rtpTimestamp) {
                return [sample]
            }
            return []

        default:
            resetFragmentState()
            return []
        }
    }

    private func processSTAPA(_ payload: Data, rtpTimestamp: UInt32) -> [CMSampleBuffer] {
        var samples: [CMSampleBuffer] = []
        var cursor = payload.startIndex + 1

        while cursor + 2 <= payload.endIndex {
            let nalSize = (Int(payload[cursor]) << 8) | Int(payload[cursor + 1])
            cursor += 2
            guard nalSize > 0, cursor + nalSize <= payload.endIndex else { break }
            let nalu = payload.subdata(in: cursor..<(cursor + nalSize))
            if let sample = processNALUnit(nalu, rtpTimestamp: rtpTimestamp) {
                samples.append(sample)
            }
            cursor += nalSize
        }
        return samples
    }

    private func processFUA(_ payload: Data, rtpTimestamp: UInt32) -> CMSampleBuffer? {
        guard payload.count > 2 else {
            resetFragmentState()
            return nil
        }

        let fuIndicator = payload[payload.startIndex]
        let fuHeader = payload[payload.startIndex + 1]
        let isStart = (fuHeader & 0x80) != 0
        let isEnd = (fuHeader & 0x40) != 0
        let originalType = fuHeader & 0x1F
        let reconstructedHeader = (fuIndicator & 0xE0) | originalType
        let body = payload.subdata(in: (payload.startIndex + 2)..<payload.endIndex)

        if isStart {
            fragmentBuffer = Data([reconstructedHeader])
            fragmentBuffer.append(body)
            fragmentTimestamp = rtpTimestamp
            isAssemblingFragment = true
            if isEnd {
                let completed = fragmentBuffer
                resetFragmentState()
                return processNALUnit(completed, rtpTimestamp: rtpTimestamp)
            }
            return nil
        }

        guard isAssemblingFragment, rtpTimestamp == fragmentTimestamp else {
            resetFragmentState()
            return nil
        }

        fragmentBuffer.append(body)
        if isEnd {
            let completed = fragmentBuffer
            resetFragmentState()
            return processNALUnit(completed, rtpTimestamp: rtpTimestamp)
        }
        return nil
    }

    private func processNALUnit(_ nalu: Data, rtpTimestamp: UInt32) -> CMSampleBuffer? {
        guard let firstByte = nalu.first else { return nil }
        let nalType = firstByte & 0x1F

        if nalType == 7 {
            if sps != nalu {
                sps = nalu
                rebuildFormatDescriptionIfReady()
            }
            return nil
        }

        if nalType == 8 {
            if pps != nalu {
                pps = nalu
                rebuildFormatDescriptionIfReady()
            }
            return nil
        }

        // Only emit decodable VCL video slices (1..5); skip SEI (6), AUD (9), etc.
        guard (1...5).contains(nalType), let formatDescription else {
            return nil
        }

        return makeSampleBuffer(from: nalu, nalType: nalType, rtpTimestamp: rtpTimestamp, formatDescription: formatDescription)
    }

    private func makeSampleBuffer(
        from nalu: Data,
        nalType: UInt8,
        rtpTimestamp: UInt32,
        formatDescription: CMVideoFormatDescription
    ) -> CMSampleBuffer? {
        var length = UInt32(nalu.count).bigEndian
        var avccData = Data(bytes: &length, count: 4)
        avccData.append(nalu)

        var blockBuffer: CMBlockBuffer?
        let totalLength = avccData.count
        let blockStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: totalLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: totalLength,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard blockStatus == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        let replaceStatus = avccData.withUnsafeBytes { (rawPtr: UnsafeRawBufferPointer) -> OSStatus in
            guard let baseAddress = rawPtr.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: baseAddress,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: totalLength
            )
        }
        guard replaceStatus == kCMBlockBufferNoErr else { return nil }

        if firstRTPTimestamp == nil {
            firstRTPTimestamp = rtpTimestamp
        }
        let relativeTS = rtpTimestamp &- (firstRTPTimestamp ?? rtpTimestamp)
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 3000, timescale: 90_000),
            presentationTimeStamp: CMTime(value: CMTimeValue(relativeTS), timescale: 90_000),
            decodeTimeStamp: .invalid
        )

        var sampleSize = totalLength
        var sampleBuffer: CMSampleBuffer?
        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr, let sampleBuffer else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
            if nalType != 5 {
                CFDictionarySetValue(
                    dict,
                    Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                    Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
                )
            }
        }

        return sampleBuffer
    }

    private func rebuildFormatDescriptionIfReady() {
        guard let sps, let pps, !sps.isEmpty, !pps.isEmpty else { return }

        var newDesc: CMVideoFormatDescription?
        let status: OSStatus = sps.withUnsafeBytes { spsRaw in
            pps.withUnsafeBytes { ppsRaw in
                guard let spsPtr = spsRaw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let ppsPtr = ppsRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return -1
                }
                let pointers = [spsPtr, ppsPtr]
                let sizes = [sps.count, pps.count]
                return pointers.withUnsafeBufferPointer { ptrBuffer in
                    sizes.withUnsafeBufferPointer { sizeBuffer in
                        guard let basePointers = ptrBuffer.baseAddress,
                              let baseSizes = sizeBuffer.baseAddress else {
                            return -1
                        }
                        return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 2,
                            parameterSetPointers: basePointers,
                            parameterSetSizes: baseSizes,
                            nalUnitHeaderLength: 4,
                            formatDescriptionOut: &newDesc
                        )
                    }
                }
            }
        }
        if status == noErr, let newDesc {
            formatDescription = newDesc
        }
    }

    private func resetFragmentState() {
        fragmentBuffer.removeAll(keepingCapacity: false)
        isAssemblingFragment = false
    }
}
