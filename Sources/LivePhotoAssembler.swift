import Foundation
@preconcurrency import AVFoundation
import ImageIO
import CoreMedia
import UIKit

/// 把「任意静图 + 任意视频」组装成 iOS 认可的实况图资源对。
///
/// PhotoKit 写实况图不是「有图有视频就行」，会校验元数据，缺一项就静默退化成静图：
///   1. 静图要有 Apple MakerNote 的 17 号键，值等于 ContentIdentifier
///   2. 视频要有 `mdta/com.apple.quicktime.still-image-time` 定时元数据轨
///   3. 视频要带 `com.apple.quicktime.content.identifier`，且与静图一致
/// 抖音下发的原图原视频这三项都没有，所以必须本地补齐。
enum LivePhotoAssembler {

    enum AssembleError: LocalizedError {
        case imageUnreadable          // 静图读不出来（webp/heic 解码失败）
        case imageWriteFailed         // 静图重写失败或 MakerNote 没写进去
        case videoNotVideo            // 所谓的动态片其实不是视频
        case videoNoTrack             // 视频里没有视频轨
        case writerRejected           // 写入器不接受这条轨
        case readerFailed             // 读取器打不开
        case muxFailed                // 重封装失败
        case exportFailed             // 归一化转码失败

        var errorDescription: String? {
            switch self {
            case .imageUnreadable:  return "图片解码失败"
            case .imageWriteFailed: return "图片元数据写入失败"
            case .videoNotVideo:    return "动态片地址返回的不是视频"
            case .videoNoTrack:     return "视频里没有视频轨"
            case .writerRejected:   return "视频轨被写入器拒绝"
            case .readerFailed:     return "视频读取失败"
            case .muxFailed:        return "视频重封装失败"
            case .exportFailed:     return "视频归一化失败"
            }
        }
    }

    /// 组装实况图资源对。失败抛具体原因，调用方负责降级并告知用户。
    static func assemble(photoURL: URL, videoURL: URL) async throws -> (photo: URL, video: URL) {
        let assetIdentifier = UUID().uuidString

        // 先做视频，它最容易失败；失败就不用白写图片
        try Self.assertIsVideo(videoURL)

        let newPhoto = try stampPhoto(photoURL, assetIdentifier: assetIdentifier)
        do {
            let newVideo = try await stampVideo(videoURL, assetIdentifier: assetIdentifier)
            return (photo: newPhoto, video: newVideo)
        } catch {
            try? FileManager.default.removeItem(at: newPhoto)
            throw error
        }
    }

    /// 校验下载下来的文件确实是视频，避免把图片当成动态片去解析
    private static func assertIsVideo(_ url: URL) throws {
        guard let fh = try? FileHandle(forReadingFrom: url) else {
            throw AssembleError.videoNotVideo
        }
        defer { try? fh.close() }
        let head = (try? fh.read(upToCount: 16)).map { [UInt8]($0) } ?? []
        guard head.count >= 8 else { throw AssembleError.videoNotVideo }

        // 图片特征：JPEG / PNG / GIF / WEBP / HEIC(ftyp 但品牌是 heic)
        if head[0] == 0xFF, head[1] == 0xD8 { throw AssembleError.videoNotVideo }
        if head[0] == 0x89, head[1] == 0x50, head[2] == 0x4E, head[3] == 0x47 { throw AssembleError.videoNotVideo }
        if head[0] == 0x47, head[1] == 0x49 { throw AssembleError.videoNotVideo }
        if head[8] == 0x57, head[9] == 0x45, head[10] == 0x42, head[11] == 0x50 { throw AssembleError.videoNotVideo }
        // HTML / 报错页
        if head[0] == 0x3C { throw AssembleError.videoNotVideo }
    }

    // MARK: - 静图：写入 MakerApple 17 号键

    private static func stampPhoto(_ url: URL, assetIdentifier: String) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw AssembleError.imageUnreadable
        }

        // 只保留干净属性。抖音图床给的是 webp，
        // 原属性里带 {WebP:...} 等 JPEG 目标不认识的键，
        // 整包搬过去会让 CGImageDestinationFinalize 直接返回 false。
        var props: [CFString: Any] = [:]
        if let o = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            for key in [kCGImagePropertyOrientation, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] {
                if let v = o[key] { props[key] = v }
            }
        }
        // 17 = kFigAppleMakerNote_AssetIdentifier
        props[kCGImagePropertyMakerAppleDictionary] = ["17": assetIdentifier]

        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".jpg")
        try? FileManager.default.removeItem(at: dst)
        guard let dest = CGImageDestinationCreateWithURL(dst as CFURL, "public.jpeg" as CFString, 1, nil) else {
            throw AssembleError.imageWriteFailed
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.imageWriteFailed
        }
        return dst
    }

    // MARK: - 视频：重封装 + 补 still-image-time 元数据轨

    private static func stampVideo(_ url: URL, assetIdentifier: String) async throws -> URL {
        // 先直接重封装；失败再解码重编码成干净 mov 后重封装。
        // 抖音的部分视频是分片 mp4 / 非常规封装，直通会失败。
        if let out = try? await mux(url, assetIdentifier: assetIdentifier) {
            return out
        }
        let normalized = try await normalize(url)
        defer { try? FileManager.default.removeItem(at: normalized) }
        do {
            return try await mux(normalized, assetIdentifier: assetIdentifier)
        } catch {
            throw AssembleError.muxFailed
        }
    }

    /// 归一化：用导出会话重编码成标准 mov，规避分片/非常规封装的读取问题
    private static func normalize(_ url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty else {
            throw AssembleError.videoNoTrack
        }
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".mov")
        try? FileManager.default.removeItem(at: dst)

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw AssembleError.exportFailed
        }
        session.outputURL = dst
        session.outputFileType = .mov
        session.shouldOptimizeForNetworkUse = false

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { cont.resume() }
        }
        guard session.status == .completed else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.exportFailed
        }
        return dst
    }

    /// 视频轨直通重封装，并加一条 mdta still-image-time 轨 + 文件级 ContentIdentifier
    private static func mux(_ url: URL, assetIdentifier: String) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .video)
        guard !tracks.isEmpty else { throw AssembleError.videoNoTrack }
        let srcTrack = tracks[0]

        let reader = try AVAssetReader(asset: asset)
        let trackOutput = AVAssetReaderTrackOutput(track: srcTrack, outputSettings: nil)
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else { throw AssembleError.readerFailed }
        reader.add(trackOutput)

        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".mov")
        try? FileManager.default.removeItem(at: dst)

        let writer = try AVAssetWriter(outputURL: dst, fileType: .mov)

        // outputSettings 传 nil = 直通，格式由首个样本推断。
        // 有意不传 sourceFormatHint：从 formatDescriptions 取 CF 类型
        // 在 Xcode 16.4 下会触发 conditional downcast 硬错误。
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil)
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw AssembleError.writerRejected }
        writer.add(videoInput)

        // 定时元数据轨，这一条是「实况」的灵魂
        let spec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
                "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
                "com.apple.metadata.datatype.int8"
        ]
        var metaFormat: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [spec] as CFArray,
            formatDescriptionOut: &metaFormat
        )
        guard let metaDesc = metaFormat else { throw AssembleError.writerRejected }

        let metaInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: metaDesc)
        metaInput.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
        guard writer.canAdd(metaInput) else { throw AssembleError.writerRejected }
        writer.add(metaInput)

        // 文件级 ContentIdentifier，必须与静图 MakerNote 17 号键一致
        let idItem = AVMutableMetadataItem()
        idItem.keySpace = AVMetadataKeySpace(rawValue: "mdta")
        idItem.key = "com.apple.quicktime.content.identifier" as NSString
        idItem.value = assetIdentifier as NSString
        writer.metadata = [idItem]

        guard writer.startWriting() else { throw AssembleError.writerRejected }
        writer.startSession(atSourceTime: .zero)
        guard reader.startReading() else { throw AssembleError.readerFailed }

        // 搬运视频样本
        let queue = DispatchQueue(label: "qsy.live.mux")
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            let finish: () -> Void = {
                if !done {
                    done = true
                    videoInput.markAsFinished()
                    cont.resume()
                }
            }
            videoInput.requestMediaDataWhenReady(on: queue) {
                while videoInput.isReadyForMoreMediaData {
                    guard let buffer = trackOutput.copyNextSampleBuffer() else {
                        finish()
                        return
                    }
                    if !videoInput.append(buffer) {
                        finish()
                        return
                    }
                }
            }
        }

        // 元数据分组覆盖整段时长，告诉系统「静帧在第 0 秒」
        let duration = asset.duration.isNumeric && asset.duration.seconds > 0
            ? asset.duration
            : CMTime(value: 3, timescale: 1)
        let metaItem = AVMutableMetadataItem()
        metaItem.keySpace = AVMetadataKeySpace(rawValue: "mdta")
        metaItem.key = "com.apple.quicktime.still-image-time" as NSString
        metaItem.value = 0 as NSNumber
        metaItem.dataType = "com.apple.metadata.datatype.int8"
        let group = AVTimedMetadataGroup(
            items: [metaItem],
            timeRange: CMTimeRange(start: .zero, duration: duration)
        )
        adaptor.append(group)
        metaInput.markAsFinished()

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }

        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.muxFailed
        }
        return dst
    }
}
