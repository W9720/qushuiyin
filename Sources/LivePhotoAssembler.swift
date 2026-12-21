import Foundation
@preconcurrency import AVFoundation
import ImageIO
import CoreMedia
import UniformTypeIdentifiers

/// 把「任意静图 + 任意视频」组装成 iOS 认可的实况图资源对。
///
/// PhotoKit 写实况图不是「有图有视频就行」，会校验元数据，缺一项就静默退化成静图：
///   1. 静图要有 Apple MakerNote 的 17 号键，值等于 ContentIdentifier
///   2. 视频要有 `mdta/com.apple.quicktime.still-image-time` 定时元数据轨
///   3. 视频要带 `com.apple.quicktime.content.identifier`，且与静图一致
///
/// 实测抖音下发的实况动态片（`images[i].video`，v11-weba.douyinvod.com，3 秒 / 约 350KB）
/// 拆开只有 soun + vide 两条轨，udta 里只有 comment 与 encoder —— 上面三项一项都没有，
/// 所以必须本地补齐。
enum LivePhotoAssembler {

    enum AssembleError: LocalizedError {
        case imageUnreadable          // 静图读不出来（webp/heic 解码失败）
        case imageWriteFailed         // 静图重写失败或 MakerNote 没写进去
        case videoNotVideo            // 所谓的动态片其实不是视频
        case videoNoTrack             // 视频里没有视频轨
        case writerRejected           // 写入器不接受这条轨
        case readerFailed             // 读取器打不开
        case metadataRailFailed       // still-image-time 轨写入失败
        case muxFailed                // 重封装失败
        case exportFailed             // 归一化转码失败

        var errorDescription: String? {
            switch self {
            case .imageUnreadable:    return "图片解码失败"
            case .imageWriteFailed:   return "图片元数据写入失败"
            case .videoNotVideo:      return "动态片地址返回的不是视频"
            case .videoNoTrack:       return "视频里没有视频轨"
            case .writerRejected:     return "视频轨被写入器拒绝"
            case .readerFailed:       return "视频读取失败"
            case .metadataRailFailed: return "视频实况元数据轨写入失败"
            case .muxFailed:          return "视频重封装失败"
            case .exportFailed:       return "视频归一化失败"
            }
        }
    }

    /// PhotoKit 对实况视频时长敏感，超过约 3 秒会拒收
    private static let maxClipSeconds: Double = 3.0
    /// 重封装看门狗：写入器卡死时主动取消，避免界面永久停在「保存中」
    private static let muxTimeout: TimeInterval = 60

    /// 组装实况图资源对。失败抛具体原因，调用方负责降级并告知用户。
    static func assemble(photoURL: URL, videoURL: URL) async throws -> (photo: URL, video: URL) {
        let assetIdentifier = UUID().uuidString

        // 先做视频，它最容易失败；失败就不用白写图片
        try Self.assertIsVideo(videoURL)

        let newVideo = try await stampVideo(videoURL, assetIdentifier: assetIdentifier)
        do {
            let newPhoto = try stampPhoto(photoURL, assetIdentifier: assetIdentifier)
            return (photo: newPhoto, video: newVideo)
        } catch {
            try? FileManager.default.removeItem(at: newVideo)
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
        guard head.count >= 12 else { throw AssembleError.videoNotVideo }

        // 图片特征：JPEG / PNG / GIF / WEBP
        if head[0] == 0xFF, head[1] == 0xD8 { throw AssembleError.videoNotVideo }
        if head[0] == 0x89, head[1] == 0x50, head[2] == 0x4E, head[3] == 0x47 { throw AssembleError.videoNotVideo }
        if head[0] == 0x47, head[1] == 0x49 { throw AssembleError.videoNotVideo }
        if head[8] == 0x57, head[9] == 0x45, head[10] == 0x42, head[11] == 0x50 { throw AssembleError.videoNotVideo }
        // HTML / 报错页
        if head[0] == 0x3C { throw AssembleError.videoNotVideo }
        // HEIC / HEIF 同样是 ftyp 容器，不按品牌排除会被当成 mp4 送给 AVAssetReader
        if head[4] == 0x66, head[5] == 0x74, head[6] == 0x79, head[7] == 0x70,
           let brand = String(bytes: head[8..<12], encoding: .ascii),
           ["heic", "heix", "hevc", "heim", "heis", "hevm", "hevs", "mif1", "msf1"].contains(brand) {
            throw AssembleError.videoNotVideo
        }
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
        // key 必须是字符串：ImageIO 用 CFStringGetIntValue 解析 Maker 字典的 key
        props[kCGImagePropertyMakerAppleDictionary] = ["17": assetIdentifier]

        let dst = tempURL(ext: "jpg")
        guard let dest = CGImageDestinationCreateWithURL(dst as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw AssembleError.imageWriteFailed
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.imageWriteFailed
        }
        return dst
    }

    // MARK: - 视频

    private static func stampVideo(_ url: URL, assetIdentifier: String) async throws -> URL {
        // 先直接重封装；失败再解码重编码成干净 mov 后重封装。
        // 抖音的部分视频是分片 mp4 / 非常规封装，直通会失败。
        do {
            return try await mux(url, assetIdentifier: assetIdentifier)
        } catch let firstError {
            let normalized = try await normalize(url)
            defer { try? FileManager.default.removeItem(at: normalized) }
            do {
                return try await mux(normalized, assetIdentifier: assetIdentifier)
            } catch {
                // 归一化后仍然失败，抛第一次的具体原因，比笼统的 muxFailed 有诊断价值
                throw firstError
            }
        }
    }

    /// 归一化：用导出会话重编码成标准 mov，规避分片/非常规封装的读取问题
    private static func normalize(_ url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty else {
            throw AssembleError.videoNoTrack
        }
        let dst = tempURL(ext: "mov")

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
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let srcTrack = asset.tracks(withMediaType: .video).first else {
            throw AssembleError.videoNoTrack
        }
        let srcAudio = asset.tracks(withMediaType: .audio).first

        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) }
        catch { throw AssembleError.readerFailed }

        // 超长裁剪：实况视频超过 3 秒 PhotoKit 直接拒
        var clipSeconds = CMTimeGetSeconds(srcTrack.timeRange.duration)
        if !clipSeconds.isFinite || clipSeconds <= 0 { clipSeconds = maxClipSeconds }
        if clipSeconds > maxClipSeconds {
            clipSeconds = maxClipSeconds
            reader.timeRange = CMTimeRange(start: .zero,
                                           duration: CMTime(seconds: maxClipSeconds, preferredTimescale: 600))
        }

        let trackOutput = AVAssetReaderTrackOutput(track: srcTrack, outputSettings: nil)
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else { throw AssembleError.readerFailed }
        reader.add(trackOutput)

        var audioOutput: AVAssetReaderTrackOutput?
        if let srcAudio = srcAudio {
            let out = AVAssetReaderTrackOutput(track: srcAudio, outputSettings: nil)
            out.alwaysCopiesSampleData = false
            if reader.canAdd(out) {
                reader.add(out)
                audioOutput = out
            }
        }

        let dst = tempURL(ext: "mov")
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: dst, fileType: .mov) }
        catch { throw AssembleError.writerRejected }

        // outputSettings 传 nil = 直通，格式由首个样本推断。
        // 有意不传 sourceFormatHint：从 formatDescriptions 取 CF 类型
        // 在 Xcode 16.4 下会触发 conditional downcast 硬错误。
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil)
        videoInput.expectsMediaDataInRealTime = false
        // 竖屏源必须带 transform，否则写出的是横置画面，
        // PhotoKit 校验静图与视频长宽比不一致后按普通图入库。
        videoInput.transform = srcTrack.preferredTransform
        guard writer.canAdd(videoInput) else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.writerRejected
        }
        writer.add(videoInput)

        var audioInput: AVAssetWriterInput?
        if srcAudio != nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            }
        }

        // 实况视频必须带音轨，源没有音轨时补一条静音 AAC
        var silentInput: AVAssetWriterInput?
        if audioInput == nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 1,
                AVSampleRateKey: 44_100.0,
                AVEncoderBitRateKey: 64_000
            ])
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                silentInput = input
            }
        }

        // 定时元数据轨，这一条是「实况」的灵魂
        let spec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
                "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
                "com.apple.metadata.datatype.int8"
        ]
        var metaFormat: CMFormatDescription?
        let formatStatus = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [spec] as CFArray,
            formatDescriptionOut: &metaFormat
        )
        guard formatStatus == noErr, let metaDesc = metaFormat else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.metadataRailFailed
        }
        let metaInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: metaDesc)
        metaInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(metaInput) else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.writerRejected
        }
        writer.add(metaInput)
        let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)

        // 文件级 ContentIdentifier，必须与静图 MakerNote 17 号键一致。
        // 源文件里已有的同键条目先剔掉，否则会出现两个同名 key。
        let idItem = AVMutableMetadataItem()
        idItem.keySpace = AVMetadataKeySpace(rawValue: "mdta")
        idItem.key = "com.apple.quicktime.content.identifier" as NSString
        idItem.value = assetIdentifier as NSString
        idItem.dataType = kCMMetadataBaseDataType_UTF8 as String
        let kept = asset.metadata.filter { ($0.key as? String) != "com.apple.quicktime.content.identifier" }
        writer.metadata = kept + [idItem]

        guard writer.startWriting() else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.writerRejected
        }
        writer.startSession(atSourceTime: .zero)
        guard reader.startReading() else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.readerFailed
        }

        // 元数据必须在搬样本之前写入，而且必须检查返回值：
        // append 失败时 writer.status 仍会是 .completed，
        // 于是「成功」产出一个没有 still-image-time 轨的 mov，系统随即按普通图入库。
        let metaItem = AVMutableMetadataItem()
        metaItem.keySpace = AVMetadataKeySpace(rawValue: "mdta")
        metaItem.key = "com.apple.quicktime.still-image-time" as NSString
        metaItem.value = 0 as NSNumber
        metaItem.dataType = "com.apple.metadata.datatype.int8"
        metaItem.duration = .zero
        // 只覆盖开头极小一段。填满全长会被写入器判越界丢弃。
        let group = AVTimedMetadataGroup(
            items: [metaItem],
            timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 100))
        )
        guard adaptor.append(group) else {
            writer.cancelWriting()
            reader.cancelReading()
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.metadataRailFailed
        }
        metaInput.markAsFinished()

        // 看门狗：写入器卡住时主动取消，让下面的轮询立刻退出
        let watchdog = DispatchWorkItem { writer.cancelWriting() }
        DispatchQueue.global().asyncAfter(deadline: .now() + muxTimeout, execute: watchdog)
        defer {
            watchdog.cancel()
            reader.cancelReading()
        }

        let queue = DispatchQueue(label: "qsy.live.mux")

        // 搬运视频样本
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                var finished = false
                let finish: (Error?) -> Void = { error in
                    if finished { return }
                    finished = true
                    videoInput.markAsFinished()
                    if let error = error {
                        cont.resume(throwing: error)
                    } else {
                        cont.resume()
                    }
                }
                videoInput.requestMediaDataWhenReady(on: queue) {
                    while videoInput.isReadyForMoreMediaData {
                        if writer.status != .writing {
                            finish(AssembleError.muxFailed)
                            return
                        }
                        guard let buffer = trackOutput.copyNextSampleBuffer() else {
                            finish(nil)
                            return
                        }
                        if !videoInput.append(buffer) {
                            finish(AssembleError.muxFailed)
                            return
                        }
                    }
                }
            }

            // 搬运音轨样本（源有音轨时）
            if let audioInput = audioInput, let audioOutput = audioOutput {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    var finished = false
                    let finish: (Error?) -> Void = { error in
                        if finished { return }
                        finished = true
                        audioInput.markAsFinished()
                        if let error = error {
                            cont.resume(throwing: error)
                        } else {
                            cont.resume()
                        }
                    }
                    audioInput.requestMediaDataWhenReady(on: queue) {
                        while audioInput.isReadyForMoreMediaData {
                            if writer.status != .writing {
                                finish(AssembleError.muxFailed)
                                return
                            }
                            guard let buffer = audioOutput.copyNextSampleBuffer() else {
                                finish(nil)
                                return
                            }
                            if !audioInput.append(buffer) {
                                finish(AssembleError.muxFailed)
                                return
                            }
                        }
                    }
                }
            }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: dst)
            throw error
        }

        // 源没有音轨：补静音
        if let silentInput = silentInput {
            appendSilence(to: silentInput, seconds: min(clipSeconds, maxClipSeconds))
            silentInput.markAsFinished()
        }

        if reader.status == .failed || writer.status == .failed {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.muxFailed
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            writer.finishWriting { cont.resume() }
        }

        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: dst)
            throw AssembleError.muxFailed
        }
        return dst
    }

    // MARK: - 工具

    private static func tempURL(ext: String) -> URL {
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "." + ext)
        try? FileManager.default.removeItem(at: dst)
        return dst
    }

    /// 往 AAC 输出输入里灌静音 PCM。
    /// AVAssetWriterInput 的 outputSettings 配的是 AAC，但 append 的是未压缩 PCM 样本，
    /// 由写入器负责编码成 AAC —— 这是 AVAssetWriter 的标准用法。
    private static func appendSilence(to input: AVAssetWriterInput, seconds: Double) {
        let sampleRate = 44_100.0
        // duration 可能是 inf/NaN（reader.timeRange 未设时的实测值），直接转 Int 会崩
        let safeSeconds = seconds.isFinite ? min(max(seconds, 0.5), maxClipSeconds) : 2.0

        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: 2,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 16,
            mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault,
                                                    asbd: &asbd,
                                                    layoutSize: 0,
                                                    layout: nil,
                                                    magicCookieSize: 0,
                                                    magicCookie: nil,
                                                    extensions: nil,
                                                    formatDescriptionOut: &formatDesc)
        guard status == noErr, let formatDesc else { return }

        let framesPerChunk = 1024
        let totalFrames = Int(sampleRate * safeSeconds)
        var frame = 0

        while frame < totalFrames {
            let n = min(framesPerChunk, totalFrames - frame)
            guard n > 0 else { break }
            let length = n * 2
            guard let mem = malloc(length) else { return }
            memset(mem, 0, length)
            var blockBuffer: CMBlockBuffer?
            let blockStatus = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault,
                                                                 memoryBlock: mem,
                                                                 blockLength: length,
                                                                 blockAllocator: kCFAllocatorDefault,
                                                                 customBlockSource: nil,
                                                                 offsetToData: 0,
                                                                 dataLength: length,
                                                                 flags: 0,
                                                                 blockBufferOut: &blockBuffer)
            guard blockStatus == kCMBlockBufferNoErr, let blockBuffer else {
                free(mem)
                return
            }
            var timing = CMSampleTimingInfo(
                duration: CMTime(value: 1, timescale: 44_100),
                presentationTimeStamp: CMTime(value: Int64(frame), timescale: 44_100),
                decodeTimeStamp: .invalid
            )
            var sampleBuffer: CMSampleBuffer?
            let sampleStatus = CMSampleBufferCreate(allocator: kCFAllocatorDefault,
                                                    dataBuffer: blockBuffer,
                                                    dataReady: true,
                                                    makeDataReadyCallback: nil,
                                                    refcon: nil,
                                                    formatDescription: formatDesc,
                                                    sampleCount: n,
                                                    sampleTimingEntryCount: 1,
                                                    sampleTimingArray: &timing,
                                                    sampleSizeEntryCount: 0,
                                                    sampleSizeArray: nil,
                                                    sampleBufferOut: &sampleBuffer)
            guard sampleStatus == noErr, let sampleBuffer else { return }
            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.002)
            }
            if !input.append(sampleBuffer) { return }
            frame += n
        }
    }
}
