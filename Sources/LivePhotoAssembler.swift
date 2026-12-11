import Foundation
@preconcurrency import AVFoundation
import ImageIO
import CoreMedia
import UIKit

/// 把「任意静图 + 任意视频」组装成 iOS 认可的实况图资源对。
///
/// 为什么必须组装：PhotoKit 写实况图时不是「有图有视频就行」，
/// 它会校验两边的元数据，缺一个就静默退化成单张静图：
///   1. 静图要有 Apple MakerNote 的 17 号键，值等于 ContentIdentifier
///   2. 视频要有 `mdta/com.apple.quicktime.still-image-time` 定时元数据轨
///   3. 视频要带 `com.apple.quicktime.content.identifier`，且与静图一致
/// 抖音给的原图原视频这两项都没有，所以直接 addResource 只能存出静图。
enum LivePhotoAssembler {

    enum AssembleError: Error {
        case imageUnreadable
        case imageWriteFailed
        case videoNoTrack
        case writerRejected
        case readerFailed
        case exportFailed
    }

    /// 组装实况图资源对，失败返回 nil
    static func assemble(photoURL: URL, videoURL: URL) async -> (photo: URL, video: URL)? {
        let assetIdentifier = UUID().uuidString
        guard let newPhoto = try? stampPhoto(photoURL, assetIdentifier: assetIdentifier) else {
            return nil
        }
        do {
            let newVideo = try await stampVideo(videoURL, assetIdentifier: assetIdentifier)
            return (photo: newPhoto, video: newVideo)
        } catch {
            try? FileManager.default.removeItem(at: newPhoto)
            return nil
        }
    }

    /// 只做「能不能组装」的诊断，给 App 内排查用
    static func diagnose(photoURL: URL, videoURL: URL) async -> String {
        let id = UUID().uuidString
        do {
            let p = try stampPhoto(photoURL, assetIdentifier: id)
            try? FileManager.default.removeItem(at: p)
        } catch {
            return "静图处理失败：\(error)"
        }
        do {
            let v = try await stampVideo(videoURL, assetIdentifier: id)
            try? FileManager.default.removeItem(at: v)
        } catch {
            return "视频处理失败：\(error)"
        }
        return "可组装"
    }

    // MARK: - 静图：写入 MakerApple 17 号键

    private static func stampPhoto(_ url: URL, assetIdentifier: String) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw AssembleError.imageUnreadable
        }

        // 关键：不能把 WebP 源图的属性整包搬到 JPEG 目标上。
        // 抖音图床给的是 webp（...tplv-dy-lqen-new:1600:2132:q80.webp），
        // 原属性里带 {WebP: ...} 等目标格式不认识的键，
        // 直接 AddImage 会让 CGImageDestinationFinalize 返回 false，
        // 组装静默失败 -> 退化成普通存图，用户看到的就是「实况无效」。
        // 所以这里只保留必要的干净属性。
        var props: [CFString: Any] = [:]
        if let o = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            if let orientation = o[kCGImagePropertyOrientation] {
                props[kCGImagePropertyOrientation] = orientation
            }
            if let dpiW = o[kCGImagePropertyDPIWidth] {
                props[kCGImagePropertyDPIWidth] = dpiW
            }
            if let dpiH = o[kCGImagePropertyDPIHeight] {
                props[kCGImagePropertyDPIHeight] = dpiH
            }
        }

        // 17 = kFigAppleMakerNote_AssetIdentifier，必须是和视频一致的 UUID 字符串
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

        // 回读校验：确认 17 号键真写进去了，否则后面写入相册必然退化成静图，
        // 提前判掉，让上层知道该报错而不是假装成功。
        guard let check = CGImageSourceCreateWithURL(dst as CFURL, nil),
              let back = CGImageSourceCopyPropertiesAtIndex(check, 0, nil) as? [CFString: Any],
              let maker = back[kCGImagePropertyMakerAppleDictionary] as? [String: Any],
              let written = maker["17"] as? String,
              written == assetIdentifier else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.imageWriteFailed
        }

        return dst
    }

    // MARK: - 视频：直通重封装 + 补一条 still-image-time 元数据轨

    private static func stampVideo(_ url: URL, assetIdentifier: String) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty else {
            throw AssembleError.videoNoTrack
        }
        let srcTrack = asset.tracks(withMediaType: .video)[0]

        let reader = try AVAssetReader(asset: asset)
        let trackOutput = AVAssetReaderTrackOutput(track: srcTrack, outputSettings: nil)
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else { throw AssembleError.readerFailed }
        reader.add(trackOutput)

        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".mov")
        try? FileManager.default.removeItem(at: dst)

        let writer = try AVAssetWriter(outputURL: dst, fileType: .mov)

        // 视频轨原样直通（outputSettings 传 nil），格式由首个样本自动推断。
        // 不传 sourceFormatHint 是有意为之：从 formatDescriptions 取 CFFormatDescription
        // 在 Xcode 16.4 下会触发「conditional downcast to CoreFoundation type」硬错误。
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil)
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw AssembleError.writerRejected }
        writer.add(videoInput)

        // 定时元数据轨：这一条是「实况」的灵魂，没有它系统就当普通视频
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

        // 文件级 ContentIdentifier，必须和静图 MakerNote 里的一致
        let idItem = AVMutableMetadataItem()
        idItem.keySpace = AVMetadataKeySpace(rawValue: "mdta")
        idItem.key = "com.apple.quicktime.content.identifier" as NSString
        idItem.value = assetIdentifier as NSString
        writer.metadata = [idItem]

        guard writer.startWriting() else { throw AssembleError.writerRejected }
        writer.startSession(atSourceTime: .zero)
        guard reader.startReading() else { throw AssembleError.readerFailed }

        // 先塞 still-image-time 分组，告诉系统「这张实况的静帧在第 0 秒」
        let metaItem = AVMutableMetadataItem()
        metaItem.keySpace = AVMetadataKeySpace(rawValue: "mdta")
        metaItem.key = "com.apple.quicktime.still-image-time" as NSString
        metaItem.value = 0 as NSNumber
        metaItem.dataType = "com.apple.metadata.datatype.int8"
        let group = AVTimedMetadataGroup(
            items: [metaItem],
            timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 600))
        )
        adaptor.append(group)
        metaInput.markAsFinished()
        // 搬运视频样本
        let queue = DispatchQueue(label: "live.assemble.video")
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

        reader.cancelReading()

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }

        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.exportFailed
        }
        return dst
    }
}
