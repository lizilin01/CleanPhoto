//
//  MediaInsights.swift
//  整理照片
//
//  端侧找相似和重复：Vision 特征向量比画面，32×32 灰度指纹找完全重复。
//  结果持久化在本机，操作后直接裁剪已删条目，无需重复全量检测；可按需手动重新检测。
//

import CoreGraphics
import Foundation
import Photos
import UIKit
import Vision

nonisolated struct MediaCandidate: Sendable, Equatable {
    var id: String
    var createdAt: Date?
    var burstIdentifier: String?
}

nonisolated struct SimilarGroup: Identifiable, Equatable, Codable, Sendable {
    var ids: [String]
    /// 组内照片的缩略图指纹完全一致，跨日期也能认出来。
    var isDuplicate = false
    var id: String { ids.first ?? "" }
}

nonisolated struct MediaInsights: Equatable, Codable, Sendable {
    var similarGroups: [SimilarGroup]
    var duplicateGroups: [SimilarGroup]
    var analyzedCount: Int

    static let empty = MediaInsights(similarGroups: [], duplicateGroups: [], analyzedCount: 0)

    /// 过滤掉已不在图库里的照片；剩余不足 2 张的组自动移除。
    func pruned(visibleIDs: Set<String>) -> MediaInsights {
        let nextSimilar = similarGroups.compactMap { group -> SimilarGroup? in
            let remaining = group.ids.filter { visibleIDs.contains($0) }
            guard remaining.count >= 2 else { return nil }
            return SimilarGroup(ids: remaining, isDuplicate: group.isDuplicate)
        }
        let nextDuplicate = duplicateGroups.compactMap { group -> SimilarGroup? in
            let remaining = group.ids.filter { visibleIDs.contains($0) }
            guard remaining.count >= 2 else { return nil }
            return SimilarGroup(ids: remaining, isDuplicate: true)
        }
        return MediaInsights(
            similarGroups: nextSimilar,
            duplicateGroups: nextDuplicate,
            analyzedCount: analyzedCount
        )
    }
}

nonisolated final class MediaInsightsStore: @unchecked Sendable {
    private let fileURL: URL
    private let writeQueue = DispatchQueue(label: "com.photosort.insights.write", qos: .utility)

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base
                .appendingPathComponent("PhotoSort", isDirectory: true)
                .appendingPathComponent("media-insights.json")
        }
    }

    func load() -> MediaInsights? {
        writeQueue.sync {
            guard let data = try? Data(contentsOf: fileURL) else { return nil }
            return try? JSONDecoder().decode(MediaInsights.self, from: data)
        }
    }

    func save(_ insights: MediaInsights) {
        let url = fileURL
        writeQueue.async {
            let folder = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(insights) else { return }
            try? data.write(to: url, options: [.atomic])
        }
    }
}

nonisolated enum MediaAnalyzer {
    /// 特征距离，越小越像。同一天里低于这个值就连成一组。
    static let similarThreshold: Float = 0.32
    /// 模拟器没有 Vision 的推理上下文时退回感知哈希，汉明距离不超过它算同组。
    static let hashThreshold = 12
    /// 256 像素灰度图上的拉普拉斯方差，低于它标成「可能模糊」。
    static let blurThreshold: Double = 200

    private static let graySpace = CGColorSpaceCreateDeviceGray()

    private struct PhotoAnalysisOutput: @unchecked Sendable {
        let id: String
        let feature: VNFeaturePrintObservation?
        let hash: UInt64?
        let exact: UInt64?
    }

    static func analyze(
        candidates: [MediaCandidate],
        progress: @escaping @MainActor @Sendable (Double) -> Void
    ) async -> MediaInsights {
        let task = Task.detached(priority: .userInitiated) {
            await run(allCandidates: candidates, progress: progress)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func run(
        allCandidates: [MediaCandidate],
        progress: @escaping @MainActor @Sendable (Double) -> Void
    ) async -> MediaInsights {
        let candidates = allCandidates
        guard !candidates.isEmpty else { return .empty }

        var assets: [String: PHAsset] = [:]
        assets.reserveCapacity(candidates.count)
        var missingIDs: [String] = []
        for candidate in candidates {
            if let cached = PhotoAssetCache.shared.asset(for: candidate.id) {
                assets[candidate.id] = cached
            } else {
                missingIDs.append(candidate.id)
            }
        }
        if !missingIDs.isEmpty {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: missingIDs, options: nil)
            fetched.enumerateObjects { asset, _, _ in
                assets[asset.localIdentifier] = asset
                PhotoAssetCache.shared.store(asset)
            }
        }

        let total = Double(max(candidates.count, 1))
        var features: [String: VNFeaturePrintObservation] = [:]
        features.reserveCapacity(candidates.count)
        var hashes: [String: UInt64] = [:]
        hashes.reserveCapacity(candidates.count)
        var exacts: [String: UInt64] = [:]
        exacts.reserveCapacity(candidates.count)

        let maxConcurrency = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount))
        var nextToSchedule = 0
        var completed = 0

        await withTaskGroup(of: PhotoAnalysisOutput?.self) { group in
            func enqueueNext() {
                while nextToSchedule < candidates.count {
                    let id = candidates[nextToSchedule].id
                    nextToSchedule += 1
                    guard let asset = assets[id] else {
                        completed += 1
                        continue
                    }
                    group.addTask(priority: .userInitiated) {
                        guard !Task.isCancelled else { return nil }
                        return autoreleasepool {
                            guard let image = thumbnail(for: asset) else { return nil }
                            return PhotoAnalysisOutput(
                                id: id,
                                feature: featurePrint(for: image),
                                hash: differenceHash(for: image),
                                exact: exactFingerprint(for: image)
                            )
                        }
                    }
                    return
                }
            }

            for _ in 0..<maxConcurrency {
                enqueueNext()
            }

            for await output in group {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                completed += 1
                if let output {
                    if let feature = output.feature { features[output.id] = feature }
                    if let hash = output.hash { hashes[output.id] = hash }
                    if let exact = output.exact { exacts[output.id] = exact }
                }
                if completed % 8 == 0 {
                    await progress(Double(completed) / total * 0.9)
                }
                enqueueNext()
            }
        }

        if Task.isCancelled { return .empty }

        await progress(0.92)
        if Task.isCancelled { return .empty }

        // 模拟器没有 Vision 的推理上下文，退回到感知哈希；设备上优先用特征向量。
        let useFeaturePrints = features.count >= max(2, Int(Double(hashes.count) * 0.8))
        let order = Dictionary(uniqueKeysWithValues: candidates.enumerated().map { ($1.id, $0) })

        // 完全重复组：跨日期也能识别。
        var exactBuckets: [UInt64: [String]] = [:]
        for candidate in candidates {
            guard let fp = exacts[candidate.id] else { continue }
            exactBuckets[fp, default: []].append(candidate.id)
        }
        let duplicateGroups = exactBuckets.values
            .filter { $0.count >= 2 }
            .map { ids in ids.sorted { (order[$0] ?? 0) < (order[$1] ?? 0) } }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return (order[lhs[0]] ?? 0) < (order[rhs[0]] ?? 0)
            }
            .map { SimilarGroup(ids: $0, isDuplicate: true) }

        let groupIDs = similarGroups(
            candidates: candidates,
            features: features,
            hashes: hashes,
            exacts: exacts,
            useFeaturePrints: useFeaturePrints
        )
        .map { ids in ids.sorted { (order[$0] ?? 0) < (order[$1] ?? 0) } }
        .sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return (order[lhs[0]] ?? 0) < (order[rhs[0]] ?? 0)
        }

        // 相似组排除「整组完全重复」的组，避免在「相似」和「重复」里重复出现。
        let similarOnlyGroups: [SimilarGroup] = groupIDs.compactMap { ids in
            let fingerprints = Set(ids.compactMap { exacts[$0] })
            let isPureDuplicate = fingerprints.count == 1 && ids.allSatisfy { exacts[$0] != nil }
            guard !isPureDuplicate else { return nil }
            return SimilarGroup(ids: ids, isDuplicate: false)
        }

        await progress(1)
        return MediaInsights(
            similarGroups: similarOnlyGroups,
            duplicateGroups: duplicateGroups,
            analyzedCount: max(features.count, hashes.count)
        )
    }

    // MARK: - 取图

    private static func thumbnail(for asset: PHAsset) -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.isSynchronous = true
        var result: UIImage?
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 320, height: 320),
            contentMode: .aspectFill,
            options: options
        ) { image, _ in
            result = image
        }
        return result
    }

    // MARK: - 相似

    private static func featurePrint(for image: UIImage) -> VNFeaturePrintObservation? {
        guard let cgImage = image.cgImage else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        request.imageCropAndScaleOption = .centerCrop
        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
            return request.results?.first
        } catch {
            return nil
        }
    }

    private static func similarGroups(
        candidates: [MediaCandidate],
        features: [String: VNFeaturePrintObservation],
        hashes: [String: UInt64],
        exacts: [String: UInt64],
        useFeaturePrints: Bool
    ) -> [[String]] {
        let analyzerIDs: Set<String> = (useFeaturePrints ? Set(features.keys) : Set(hashes.keys))
            .union(exacts.keys)
        guard !analyzerIDs.isEmpty else { return [] }
        var union = UnionFind(ids: Array(analyzerIDs))

        var bursts: [String: [String]] = [:]
        for candidate in candidates {
            guard let burst = candidate.burstIdentifier, analyzerIDs.contains(candidate.id) else { continue }
            bursts[burst, default: []].append(candidate.id)
        }
        for ids in bursts.values where ids.count > 1 {
            for id in ids.dropFirst() { union.union(ids[0], id) }
        }

        // 完全相同的照片先并组，跨日期也能找出来。
        var copies: [UInt64: [String]] = [:]
        for candidate in candidates where analyzerIDs.contains(candidate.id) {
            guard let fingerprint = exacts[candidate.id] else { continue }
            copies[fingerprint, default: []].append(candidate.id)
        }
        for ids in copies.values where ids.count > 1 {
            for id in ids.dropFirst() { union.union(ids[0], id) }
        }

        let calendar = LibraryGrouping.calendar
        var days: [Int: [String]] = [:]
        for candidate in candidates where analyzerIDs.contains(candidate.id) {
            guard let key = dayIntKey(candidate.createdAt, calendar: calendar) else { continue }
            days[key, default: []].append(candidate.id)
        }

        for ids in days.values where ids.count > 1 {
            if Task.isCancelled { return [] }
            for left in 0..<(ids.count - 1) {
                if left % 32 == 0, Task.isCancelled { return [] }
                let leftID = ids[left]
                for right in (left + 1)..<ids.count {
                    let rightID = ids[right]
                    if union.find(leftID) == union.find(rightID) { continue }
                    if isSimilar(leftID, rightID, features: features, hashes: hashes, useFeaturePrints: useFeaturePrints) {
                        union.union(leftID, rightID)
                    }
                }
            }
        }

        return union.components(minimumSize: 2)
    }

    private static func isSimilar(
        _ lhs: String,
        _ rhs: String,
        features: [String: VNFeaturePrintObservation],
        hashes: [String: UInt64],
        useFeaturePrints: Bool
    ) -> Bool {
        if useFeaturePrints {
            guard let first = features[lhs], let second = features[rhs] else { return false }
            var distance = Float.greatestFiniteMagnitude
            try? first.computeDistance(&distance, to: second)
            return distance < similarThreshold
        }
        guard let first = hashes[lhs], let second = hashes[rhs] else { return false }
        return (first ^ second).nonzeroBitCount <= hashThreshold
    }

    /// 9 × 8 灰度图的相邻像素差分，64 位。近似重复和连拍对微调亮度、裁剪不敏感。
    private static func differenceHash(for image: UIImage) -> UInt64? {
        guard let cgImage = image.cgImage else { return nil }
        let width = 9
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var hash: UInt64 = 0
        var bit = 0
        for y in 0..<height {
            for x in 0..<(width - 1) {
                if pixels[y * width + x] < pixels[y * width + x + 1] {
                    hash |= UInt64(1) << UInt64(bit)
                }
                bit += 1
            }
        }
        return hash
    }

    /// 32 × 32 灰度缩略图的 FNV 指纹，用来找完全相同的照片。画面太单一时不参与，避免纯色误判。
    private static func exactFingerprint(for image: UIImage) -> UInt64? {
        guard let cgImage = image.cgImage else { return nil }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side)
        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        let count = Double(pixels.count)
        var sum = 0.0
        var sumSquares = 0.0
        for pixel in pixels {
            let value = Double(pixel)
            sum += value
            sumSquares += value * value
        }
        let mean = sum / count
        guard sumSquares / count - mean * mean >= 9 else { return nil }

        var fingerprint: UInt64 = 0xcbf2_9ce4_8422_2325
        for pixel in pixels {
            fingerprint ^= UInt64(pixel)
            fingerprint = fingerprint &* 0x100_0000_01b3
        }
        return fingerprint
    }

    private static func dayIntKey(_ date: Date?, calendar: Calendar) -> Int? {
        guard let date else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return (year * 16 + month) * 32 + day
    }

    // MARK: - 模糊

    private static func laplacianVariance(for image: UIImage) -> Double? {
        guard let cgImage = image.cgImage else { return nil }
        let side = 256
        var pixels = [UInt8](repeating: 0, count: side * side)
        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var sum = 0.0
        var sumSquares = 0.0
        var count = 0.0
        for y in 1..<(side - 1) {
            let row = y * side
            for x in 1..<(side - 1) {
                let index = row + x
                let value = 4 * Int(pixels[index])
                    - Int(pixels[index - 1])
                    - Int(pixels[index + 1])
                    - Int(pixels[index - side])
                    - Int(pixels[index + side])
                let lap = Double(value)
                sum += lap
                sumSquares += lap * lap
                count += 1
            }
        }
        guard count > 0 else { return nil }
        let mean = sum / count
        return max(0, sumSquares / count - mean * mean)
    }
}

private nonisolated struct UnionFind {
    private var parent: [String: String]
    private var rank: [String: Int]

    init(ids: [String]) {
        parent = Dictionary(uniqueKeysWithValues: ids.map { ($0, $0) })
        rank = Dictionary(uniqueKeysWithValues: ids.map { ($0, 0) })
    }

    mutating func find(_ id: String) -> String {
        var root = id
        while let next = parent[root], next != root { root = next }
        var probe = id
        while let next = parent[probe], next != root {
            parent[probe] = root
            probe = next
        }
        return root
    }

    mutating func union(_ lhs: String, _ rhs: String) {
        let left = find(lhs)
        let right = find(rhs)
        guard left != right else { return }
        let leftRank = rank[left] ?? 0
        let rightRank = rank[right] ?? 0
        if leftRank < rightRank {
            parent[left] = right
        } else if leftRank > rightRank {
            parent[right] = left
        } else {
            parent[right] = left
            rank[left] = leftRank + 1
        }
    }

    func components(minimumSize: Int) -> [[String]] {
        var buckets: [String: [String]] = [:]
        for id in parent.keys {
            var root = id
            while let next = parent[root], next != root { root = next }
            buckets[root, default: []].append(id)
        }
        return buckets.values.filter { $0.count >= minimumSize }
    }
}
