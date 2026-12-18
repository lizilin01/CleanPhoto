//
//  WidgetPhotoService.swift
//  整理照片
//
//  从图库随机抽照片、按尺寸取图、裁出随机局部。
//  相册权限由主 App 授权并共享给扩展，这里只读状态、不弹窗。
//

import Photos
import UIKit

nonisolated enum WidgetPhotoService {

    /// 取图中转画布的边长（像素）。兼顾清晰度与小组件 30 MB 内存限制。
    private static let canvasPixels: CGFloat = 720
    /// 随机抽照片时避开同一张的尝试次数。
    private static let pickAttempts = 6

    // MARK: - 图库状态

    /// 扩展共享主 App 的授权；未授权时不能在这里请求（没有 UI 可弹）。
    static var canReadLibrary: Bool {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized, .limited: return true
        default: return false
        }
    }

    // MARK: - 随机抽照片

    /// 从全图库随机抽一张照片（不含视频、不含隐藏）。
    /// count 便宜、object(at:) 按需加载，不用把整本相册枚举一遍。
    static func randomPhoto(excluding excluded: Set<String>) -> PHAsset? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let fetch = PHAsset.fetchAssets(with: options)
        guard fetch.count > 0 else { return nil }
        for _ in 0..<pickAttempts {
            let asset = fetch.object(at: Int.random(in: 0..<fetch.count))
            if !excluded.contains(asset.localIdentifier) { return asset }
        }
        return nil
    }

    // MARK: - 取图 + 随机局部

    /// 取图并随机放大一个部位，裁成接近容器比例的位图。
    static func randomCrop(asset: PHAsset, containerAspect: CGFloat, zoom: CGFloat) async -> WidgetPhotoContent? {
        guard let canvas = await squareImage(asset: asset, pixels: canvasPixels) else { return nil }
        let cropped = autoreleasepool {
            cropRandomRegion(canvas: canvas, aspect: containerAspect, zoom: zoom)
        }
        return WidgetPhotoContent(
            image: cropped,
            localIdentifier: asset.localIdentifier,
            createdAt: asset.creationDate
        )
    }

    struct WidgetPhotoContent {
        let image: UIImage
        let localIdentifier: String
        let createdAt: Date?
    }

    /// 单次取图，模式与主 App 的 ImageLoader.image 一致：高质量、允许 iCloud、丢掉降质帧。
    private static func squareImage(asset: PHAsset, pixels: CGFloat) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        let box = ImageRequestBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.setContinuation(continuation)
                let requestID = PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: CGSize(width: pixels, height: pixels),
                    contentMode: .aspectFill,
                    options: options
                ) { image, info in
                    if (info?[PHImageCancelledKey] as? Bool) == true {
                        box.finish(nil)
                        return
                    }
                    // 高质量模式只在最后回调一次；万一给了降质帧也不当作结果。
                    let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    if degraded { return }
                    box.finish(image)
                }
                box.setRequestID(requestID)
                if requestID == PHInvalidImageRequestID { box.finish(nil) }
            }
        } onCancel: {
            box.cancel()
        }
    }

    /// PhotoKit 的回调可能在任意线程、也可能回调多次；用锁把取消和完成收在一处。
    /// 与主 App ImageLoader 的 ImageRequestBox 同款。
    private final class ImageRequestBox: @unchecked Sendable {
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
            // 取消后 PhotoKit 不一定再回调，这里把等待解开。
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

    // MARK: - 随机局部裁剪

    /// 在方图画布上先按容器比例取满幅，再在其中随机取 1/zoom 大小的一块。
    /// 锚点均匀分布，裁剪框始终落在图内。
    private static func cropRandomRegion(canvas: UIImage, aspect: CGFloat, zoom: CGFloat) -> UIImage {
        guard let cgImage = canvas.cgImage else { return canvas }
        let canvasW = CGFloat(cgImage.width)
        let canvasH = CGFloat(cgImage.height)

        let fillW: CGFloat
        let fillH: CGFloat
        if aspect >= 1 {
            fillW = canvasW
            fillH = min(canvasH, canvasW / aspect)
        } else {
            fillH = canvasH
            fillW = min(canvasW, canvasH * aspect)
        }
        let fillX = (canvasW - fillW) / 2
        let fillY = (canvasH - fillH) / 2

        let fraction = min(1, 1 / max(1, zoom))
        let cropW = fillW * fraction
        let cropH = fillH * fraction
        let cropX = fillX + CGFloat.random(in: 0...(fillW - cropW))
        let cropY = fillY + CGFloat.random(in: 0...(fillH - cropH))

        let rect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        guard let cropped = cgImage.cropping(to: rect) else { return canvas }
        // 重绘到独立的小位图，避免裁剪结果继续持有整张原图缓冲区导致小组件内存飙升。
        let targetSize = CGSize(width: cropped.width, height: cropped.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
