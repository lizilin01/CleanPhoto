//
//  ScreenshotOCR.swift
//  整理照片
//
//  用 Vision 在本机识别截图文字。识别不了的截图不写缓存，下次可以重试。
//

import Foundation
import Photos
import UIKit
import Vision

struct ScreenshotOCRBatch: Sendable {
    var texts: [String: String]
    var failedCount: Int
    var errorMessage: String?
}

nonisolated enum ScreenshotOCR {
    static func recognize(
        ids: [String],
        progress: @escaping @MainActor @Sendable (Double) -> Void
    ) async -> ScreenshotOCRBatch {
        let task = Task.detached(priority: .userInitiated) {
            await run(ids: ids, progress: progress)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private enum ItemResult: Sendable {
        case recognized(String, String)
        case failed
        case fatalError(String)
    }

    private static func run(
        ids: [String],
        progress: @escaping @MainActor @Sendable (Double) -> Void
    ) async -> ScreenshotOCRBatch {
        guard !ids.isEmpty else {
            return ScreenshotOCRBatch(texts: [:], failedCount: 0, errorMessage: nil)
        }

        var assets: [String: PHAsset] = [:]
        assets.reserveCapacity(ids.count)
        var missingIDs: [String] = []
        for id in ids {
            if let cached = PhotoAssetCache.shared.asset(for: id) {
                assets[id] = cached
            } else {
                missingIDs.append(id)
            }
        }
        if !missingIDs.isEmpty {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: missingIDs, options: nil)
            fetched.enumerateObjects { asset, _, _ in
                assets[asset.localIdentifier] = asset
                PhotoAssetCache.shared.store(asset)
            }
        }

        let total = Double(ids.count)
        var texts: [String: String] = [:]
        texts.reserveCapacity(ids.count)
        var failedCount = 0
        var errorMessage: String?

        let maxConcurrency = min(3, max(2, ProcessInfo.processInfo.activeProcessorCount))
        var nextToSchedule = 0
        var completed = 0

        await withTaskGroup(of: ItemResult.self) { group in
            func enqueueNext() {
                while nextToSchedule < ids.count {
                    let id = ids[nextToSchedule]
                    nextToSchedule += 1
                    guard let asset = assets[id] else {
                        failedCount += 1
                        completed += 1
                        continue
                    }
                    group.addTask(priority: .userInitiated) {
                        guard !Task.isCancelled else { return .failed }
                        return autoreleasepool {
                            guard let image = thumbnail(for: asset), let cgImage = image.cgImage else {
                                return .failed
                            }
                            let request = VNRecognizeTextRequest()
                            request.recognitionLevel = .accurate
                            request.recognitionLanguages = ["zh-Hans", "en-US"]
                            request.usesLanguageCorrection = true
                            do {
                                try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
                                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                                return .recognized(id, lines.joined(separator: "\n"))
                            } catch {
                                return .fatalError("文字识别没跑起来：\(error.localizedDescription)")
                            }
                        }
                    }
                    return
                }
            }

            for _ in 0..<maxConcurrency {
                enqueueNext()
            }

            for await result in group {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                completed += 1
                switch result {
                case .recognized(let id, let text):
                    texts[id] = text
                case .failed:
                    failedCount += 1
                case .fatalError(let message):
                    // 推理上下文整体不可用时逐张重试没有意义，直接停下并说明。
                    errorMessage = message
                    group.cancelAll()
                }
                if errorMessage != nil { break }
                // 每张都回主线程刷进度会让长批次掉帧，四张一次足够顺滑。
                if completed % 4 == 0 {
                    let fraction = Double(completed) / total
                    await MainActor.run { progress(fraction) }
                }
                enqueueNext()
            }
        }

        await MainActor.run { progress(1) }
        return ScreenshotOCRBatch(texts: texts, failedCount: failedCount, errorMessage: errorMessage)
    }

    private static func thumbnail(for asset: PHAsset) -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.isSynchronous = true
        var result: UIImage?
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 1600, height: 1600),
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            result = image
        }
        return result
    }
}
