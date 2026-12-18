//
//  PhotoLibraryClient.swift
//  整理照片
//
//  授权、枚举 id、确认后删除、变更观察。照片只在本机处理。
//

import AVFoundation
import Photos
import PhotosUI
import UIKit

enum LibraryAccess: Equatable {
    case undetermined
    case full
    case limited
    case denied

    init(_ status: PHAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .undetermined
        case .authorized: self = .full
        case .limited: self = .limited
        case .denied, .restricted: self = .denied
        @unknown default: self = .denied
        }
    }

    /// 只有完全访问时，才删掉「图库里已经不存在」的旧保留记录。
    var grantsFullAccess: Bool { self == .full }
    var canRead: Bool { self == .full || self == .limited }
}

enum PhotoLibraryError: LocalizedError {
    case nothingToDelete

    var errorDescription: String? {
        switch self {
        case .nothingToDelete: return "这些照片已经不在图库里"
        }
    }
}

/// 线程安全的 PHAsset 内存缓存。
/// 全库枚举时顺手填充，之后 ImageLoader 按 id 取 PHAsset 不再在主线程做同步 XPC 查询。
nonisolated final class PhotoAssetCache: @unchecked Sendable {
    static let shared = PhotoAssetCache()

    private let lock = NSLock()
    private var assets: [String: PHAsset] = [:]

    private init() {}

    func replaceAll(_ next: [String: PHAsset]) {
        lock.lock()
        assets = next
        lock.unlock()
    }

    func asset(for localIdentifier: String) -> PHAsset? {
        lock.lock()
        let found = assets[localIdentifier]
        lock.unlock()
        return found
    }

    func store(_ asset: PHAsset) {
        lock.lock()
        assets[asset.localIdentifier] = asset
        lock.unlock()
    }

    func fetchOrLookup(localIdentifier: String) -> PHAsset? {
        if let cached = asset(for: localIdentifier) { return cached }
        guard let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
            return nil
        }
        store(fetched)
        return fetched
    }
}

@MainActor
final class PhotoLibraryClient: NSObject, PHPhotoLibraryChangeObserver {
    var onChange: (@MainActor () -> Void)?

    private var isObserving = false

    override init() {
        super.init()
    }

    var access: LibraryAccess {
        LibraryAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    /// 说明页上的按钮才触发系统弹窗。
    func requestAccess() async -> LibraryAccess {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: LibraryAccess(status))
            }
        }
    }

    /// 枚举在后台做。图片和视频都进来，按拍摄日期从新到旧。
    func mediaStamps() async -> [PhotoStamp] {
        await Task.detached(priority: .userInitiated, operation: Self.enumerateStamps).value
    }

    private nonisolated static func enumerateStamps() -> [PhotoStamp] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: options)
        var stamps: [PhotoStamp] = []
        stamps.reserveCapacity(result.count)
        var assetMap: [String: PHAsset] = [:]
        assetMap.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            let id = asset.localIdentifier
            assetMap[id] = asset
            let isVideo = asset.mediaType == .video
            stamps.append(
                PhotoStamp(
                    id: id,
                    createdAt: asset.creationDate,
                    isScreenshot: !isVideo && asset.mediaSubtypes.contains(.photoScreenshot),
                    isLivePhoto: !isVideo && asset.mediaSubtypes.contains(.photoLive),
                    isVideo: isVideo,
                    duration: isVideo ? asset.duration : nil,
                    burstIdentifier: asset.burstIdentifier
                )
            )
        }
        PhotoAssetCache.shared.replaceAll(assetMap)
        return stamps
    }

    /// 视频用系统播放器。iCloud 上的原片允许先下载。
    /// PhotoKit 可能回调多次，只接受第一次结果，下载多久都等它完成。
    func playerItem(for localIdentifier: String) async -> AVPlayerItem? {
        guard let asset = asset(for: localIdentifier), asset.mediaType == .video else { return nil }
        let options = PHVideoRequestOptions()
        options.deliveryMode = .automatic
        options.isNetworkAccessAllowed = true

        let box = OneShotValue<AVPlayerItem>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.setContinuation(continuation)
                let requestID = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, info in
                    if (info?[PHImageCancelledKey] as? Bool) == true {
                        box.finish(nil)
                        return
                    }
                    box.finish(item)
                }
                box.setRequestID(requestID)
                if requestID == PHInvalidImageRequestID { box.finish(nil) }
            }
        } onCancel: {
            box.cancel()
        }
    }

    func asset(for localIdentifier: String) -> PHAsset? {
        PhotoAssetCache.shared.fetchOrLookup(localIdentifier: localIdentifier)
    }

    func creationDate(for localIdentifier: String) -> Date? {
        asset(for: localIdentifier)?.creationDate
    }

    /// 批量把本机 localIdentifier 映射成跨设备稳定的 PHCloudIdentifier（未开启 iCloud 照片的条目会自动忽略）。
    func cloudIdentifiers(for localIdentifiers: [String]) async -> [String: String] {
        let unique = Array(Set(localIdentifiers)).filter { !$0.isEmpty }
        guard !unique.isEmpty else { return [:] }
        return await Task.detached(priority: .utility) {
            Self.resolveCloudIdentifiers(for: unique)
        }.value
    }

    /// 批量把 PHCloudIdentifier 映射回当前设备的 localIdentifier。
    func localIdentifiers(for cloudIdentifiers: [String]) async -> [String: String] {
        let unique = Array(Set(cloudIdentifiers)).filter { !$0.isEmpty }
        guard !unique.isEmpty else { return [:] }
        return await Task.detached(priority: .utility) {
            Self.resolveLocalIdentifiers(for: unique)
        }.value
    }

    private nonisolated static func resolveCloudIdentifiers(for localIDs: [String]) -> [String: String] {
        let library = PHPhotoLibrary.shared()
        var resolved: [String: String] = [:]
        resolved.reserveCapacity(localIDs.count)
        let chunkSize = 500
        var start = 0
        while start < localIDs.count {
            let end = min(start + chunkSize, localIDs.count)
            let slice = Array(localIDs[start..<end])
            let mappings = library.cloudIdentifierMappings(forLocalIdentifiers: slice)
            for (localID, result) in mappings {
                if case .success(let cloudID) = result {
                    let value = Self.cloudIdentifierString(cloudID)
                    if !value.isEmpty {
                        resolved[localID] = value
                    }
                }
            }
            start = end
        }
        return resolved
    }

    private nonisolated static func resolveLocalIdentifiers(for cloudIDs: [String]) -> [String: String] {
        let library = PHPhotoLibrary.shared()
        var resolved: [String: String] = [:]
        resolved.reserveCapacity(cloudIDs.count)
        let chunkSize = 500
        var start = 0
        while start < cloudIDs.count {
            let end = min(start + chunkSize, cloudIDs.count)
            let identifiers = cloudIDs[start..<end].compactMap { Self.makeCloudIdentifier(from: $0) }
            guard !identifiers.isEmpty else {
                start = end
                continue
            }
            let mappings = library.localIdentifierMappings(for: identifiers)
            for (cloudID, result) in mappings {
                if case .success(let localID) = result, !localID.isEmpty {
                    resolved[Self.cloudIdentifierString(cloudID)] = localID
                }
            }
            start = end
        }
        return resolved
    }

    private nonisolated static func cloudIdentifierString(_ cloudID: PHCloudIdentifier) -> String {
        if #available(iOS 18.2, *) {
            return cloudID.archivalStringValue
        } else {
            return cloudID.stringValue
        }
    }

    private nonisolated static func makeCloudIdentifier(from value: String) -> PHCloudIdentifier? {
        if #available(iOS 18.2, *) {
            return PHCloudIdentifier(archivalStringValue: value)
        } else {
            return PHCloudIdentifier(stringValue: value)
        }
    }

    /// 确认单确认之后才调用。系统会再问一次用户，拒绝时抛出。
    /// 用异步 performChanges，确认弹窗期间不占着后台线程。
    func delete(assetIDs: [String]) async throws {
        guard !assetIDs.isEmpty else { throw PhotoLibraryError.nothingToDelete }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: assetIDs, options: nil)
        guard assets.count > 0 else { throw PhotoLibraryError.nothingToDelete }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }

    /// 部分访问时让用户补充选照片。
    func presentLimitedLibraryPicker() {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first
        guard let root = window?.rootViewController else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: root)
    }

    func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        PHPhotoLibrary.shared().register(self)
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in self.onChange?() }
    }
}

/// PhotoKit 的视频回调次数不稳定。取消和完成都只碰一次 continuation。
private nonisolated final class OneShotValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T?, Never>?
    private var requestID: PHImageRequestID?
    private var cancelled = false
    private var finished = false

    func setContinuation(_ continuation: CheckedContinuation<T?, Never>) {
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
        finish(nil)
    }

    func finish(_ value: T?) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}
