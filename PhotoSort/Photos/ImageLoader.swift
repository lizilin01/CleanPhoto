//
//  ImageLoader.swift
//  整理照片
//
//  按卡片尺寸要图、预取、取消、iCloud 进度。
//

import Photos
import SwiftUI

enum ImageLoadEvent {
    case progress(Double)
    case image(UIImage, degraded: Bool)
    case failed
    case missing
}

/// 缩略图缓存跨页面复用，网格滚回来不再向 PhotoKit 重新要图。
private nonisolated final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 400
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage, for key: String) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }
}

/// PhotoKit 的回调可能在任意线程，也可能回调多次；用锁把取消和完成收在一处。
private nonisolated final class ImageRequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UIImage?, Never>?
    private var requestID: PHImageRequestID?
    private var cancelled = false
    private var finished = false

    func setContinuation(_ continuation: CheckedContinuation<UIImage?, Never>) {
        lock.lock()
        if finished {
            lock.unlock()
            continuation.resume(returning: nil)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func setRequestID(_ id: PHImageRequestID) {
        lock.lock()
        requestID = id
        let shouldCancel = cancelled
        lock.unlock()
        if shouldCancel { PHImageManager.default().cancelImageRequest(id) }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let id = requestID
        lock.unlock()
        if let id { PHImageManager.default().cancelImageRequest(id) }
        // 取消后 PhotoKit 不一定再回调。这里把等待解开，避免网格滚动时任务一直挂着。
        finish(nil)
    }

    func finish(_ image: UIImage?) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: image)
    }
}

@MainActor
final class ImageLoader {
    static let shared = ImageLoader()

    private let manager = PHCachingImageManager()
    private nonisolated static let decodeQueue = DispatchQueue(
        label: "com.photosort.image.decode",
        qos: .userInitiated,
        attributes: .concurrent
    )

    func cachedImage(localIdentifier: String, targetSize: CGSize) -> UIImage? {
        ThumbnailCache.shared.image(for: Self.cacheKey(localIdentifier, Self.pixelSize(targetSize)))
    }

    /// targetSize 用卡片点大小 × 屏幕倍率。
    @discardableResult
    func request(localIdentifier: String, targetSize: CGSize, onChange: @escaping (ImageLoadEvent) -> Void) -> PHImageRequestID? {
        guard let asset = PhotoAssetCache.shared.fetchOrLookup(localIdentifier: localIdentifier) else {
            onChange(.missing)
            return nil
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.progressHandler = { progress, _, _, _ in
            let value = min(max(progress, 0), 1)
            DispatchQueue.main.async { onChange(.progress(value)) }
        }
        return manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFit, options: options) { image, info in
            if (info?[PHImageCancelledKey] as? Bool) == true { return }
            let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            guard let image else {
                if Thread.isMainThread { onChange(.failed) }
                else { DispatchQueue.main.async { onChange(.failed) } }
                return
            }
            if !degraded && !Thread.isMainThread {
                let prepared = image.preparingForDisplay() ?? image
                DispatchQueue.main.async { onChange(.image(prepared, degraded: false)) }
            } else if Thread.isMainThread {
                onChange(.image(image, degraded: degraded))
            } else {
                DispatchQueue.main.async { onChange(.image(image, degraded: degraded)) }
            }
        }
    }

    func cancel(_ requestID: PHImageRequestID?) {
        guard let requestID else { return }
        manager.cancelImageRequest(requestID)
    }

    /// 全屏查看时请求高清图（上限 2400px，后台预解码，避免原图过大导致内存飙升和返回卡顿）。
    @discardableResult
    func requestFullResolution(
        localIdentifier: String,
        onChange: @escaping (ImageLoadEvent) -> Void
    ) -> PHImageRequestID? {
        guard let asset = PhotoAssetCache.shared.fetchOrLookup(localIdentifier: localIdentifier) else {
            onChange(.missing)
            return nil
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.progressHandler = { progress, _, _, _ in
            let value = min(max(progress, 0), 1)
            DispatchQueue.main.async { onChange(.progress(value)) }
        }
        let maxSize = CGSize(width: 2400, height: 2400)
        return manager.requestImage(
            for: asset,
            targetSize: maxSize,
            contentMode: .aspectFit,
            options: options
        ) { image, info in
            if (info?[PHImageCancelledKey] as? Bool) == true { return }
            let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if let image {
                if Thread.isMainThread {
                    Self.decodeQueue.async {
                        let prepared = image.preparingForDisplay() ?? image
                        DispatchQueue.main.async { onChange(.image(prepared, degraded: degraded)) }
                    }
                } else {
                    let prepared = image.preparingForDisplay() ?? image
                    DispatchQueue.main.async { onChange(.image(prepared, degraded: degraded)) }
                }
            } else {
                DispatchQueue.main.async { onChange(.failed) }
            }
        }
    }

    /// 整理界面自动播放实况照片时按卡片像素尺寸请求 PHLivePhoto。
    @discardableResult
    func requestLivePhoto(
        localIdentifier: String,
        targetSize: CGSize,
        onResult: @escaping (PHLivePhoto?) -> Void
    ) -> PHImageRequestID? {
        guard let asset = PhotoAssetCache.shared.fetchOrLookup(localIdentifier: localIdentifier),
              asset.mediaSubtypes.contains(.photoLive) else {
            onResult(nil)
            return nil
        }
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        let size = Self.pixelSize(targetSize)
        return manager.requestLivePhoto(
            for: asset,
            targetSize: size,
            contentMode: .aspectFit,
            options: options
        ) { livePhoto, info in
            if (info?[PHImageCancelledKey] as? Bool) == true { return }
            let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            if degraded { return }
            DispatchQueue.main.async { onResult(livePhoto) }
        }
    }

    /// 同一张、同一档尺寸走内存缓存。降质预览不入库，免得把糊图当成最终结果。
    func image(
        localIdentifier: String,
        targetSize: CGSize
    ) async -> UIImage? {
        let size = Self.pixelSize(targetSize)
        let key = Self.cacheKey(localIdentifier, size)
        if let cached = ThumbnailCache.shared.image(for: key) { return cached }

        let asset: PHAsset?
        if let cachedAsset = PhotoAssetCache.shared.asset(for: localIdentifier) {
            asset = cachedAsset
        } else {
            asset = await Task.detached(priority: .userInitiated) {
                PhotoAssetCache.shared.fetchOrLookup(localIdentifier: localIdentifier)
            }.value
        }
        guard let asset, !Task.isCancelled else { return nil }

        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        let box = ImageRequestBox()
        let cache = ThumbnailCache.shared

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.setContinuation(continuation)
                let requestID = manager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { image, info in
                    if (info?[PHImageCancelledKey] as? Bool) == true {
                        box.finish(nil)
                        return
                    }
                    // 高质量模式会先给一张糊图再给原图。糊图不入库，也不当作这张照片的结果。
                    let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    if degraded { return }
                    guard let image else {
                        box.finish(nil)
                        return
                    }
                    if Thread.isMainThread {
                        Self.decodeQueue.async {
                            let prepared = image.preparingForDisplay() ?? image
                            cache.store(prepared, for: key)
                            box.finish(prepared)
                        }
                    } else {
                        let prepared = image.preparingForDisplay() ?? image
                        cache.store(prepared, for: key)
                        box.finish(prepared)
                    }
                }
                box.setRequestID(requestID)
                if requestID == PHInvalidImageRequestID { box.finish(nil) }
            }
        } onCancel: {
            box.cancel()
        }
    }

    private static func pixelSize(_ targetSize: CGSize) -> CGSize {
        CGSize(
            width: max(1, Int(targetSize.width.rounded())),
            height: max(1, Int(targetSize.height.rounded()))
        )
    }

    private static func cacheKey(_ id: String, _ size: CGSize) -> String {
        return "\(id)#\(Int(size.width))x\(Int(size.height))"
    }
}

struct PhotoThumbnail: View {
    let localIdentifier: String
    var side: CGFloat? = nil
    var cornerRadius: CGFloat = 10
    /// 宽 / 高。默认正方形，首页大图用更宽的比例。
    var aspectRatio: CGFloat = 1
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var loadedKey: String?

    var body: some View {
        Group {
            if let side {
                let pixels = Self.pixelBucket(side * displayScale)
                let requestSize = CGSize(width: pixels, height: pixels)
                thumbnailContent(requestSize: requestSize, width: side, height: side)
            } else {
                Color.clear
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .overlay {
                        GeometryReader { proxy in
                            let pixelsW = Self.pixelBucket(proxy.size.width * displayScale)
                            let pixelsH = Self.pixelBucket(proxy.size.height * displayScale)
                            let requestSize = CGSize(width: pixelsW, height: pixelsH)
                            thumbnailContent(
                                requestSize: requestSize,
                                width: proxy.size.width,
                                height: proxy.size.height
                            )
                        }
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    @ViewBuilder
    private func thumbnailContent(requestSize: CGSize, width: CGFloat, height: CGFloat) -> some View {
        let key = "\(localIdentifier)#\(Int(requestSize.width))x\(Int(requestSize.height))"
        let cached = ImageLoader.shared.cachedImage(
            localIdentifier: localIdentifier,
            targetSize: requestSize
        )
        let displayed = cached ?? (loadedKey == key ? image : nil)
        ZStack {
            if let displayed {
                Image(uiImage: displayed)
                    .resizable()
                    .scaledToFill()
            } else {
                PsColor.fill
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .task(id: key) {
            if let hit = ImageLoader.shared.cachedImage(
                localIdentifier: localIdentifier,
                targetSize: requestSize
            ) {
                if image !== hit || loadedKey != key {
                    image = hit
                    loadedKey = key
                }
                return
            }
            let loaded = await ImageLoader.shared.image(
                localIdentifier: localIdentifier,
                targetSize: requestSize
            )
            guard !Task.isCancelled else { return }
            image = loaded
            loadedKey = key
        }
    }

    /// 尺寸抖一下就重新要图会把滚动打成请求风暴。64 像素一档够网格使用。
    private static func pixelBucket(_ pixels: CGFloat) -> Int {
        let value = max(1, Int(pixels.rounded()))
        let step = 64
        return ((value + step - 1) / step) * step
    }
}
