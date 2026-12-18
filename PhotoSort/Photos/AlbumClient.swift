//
//  AlbumClient.swift
//  整理照片
//
//  普通相册列表、新建、加入、是否已在其中。智能相册不出现。
//

import Photos

struct AlbumSummary: Identifiable, Equatable {
    let localIdentifier: String
    let title: String
    let assetCount: Int
    /// 列表封面。没有照片的相册为 nil。
    let coverAssetID: String?

    var id: String { localIdentifier }
}

enum AlbumError: LocalizedError {
    case emptyTitle
    case missingAlbum
    case missingAsset
    case notEditable
    case albumNotEmpty

    var errorDescription: String? {
        switch self {
        case .emptyTitle: return "相册名字不能空着"
        case .missingAlbum: return "找不到那个相册"
        case .missingAsset: return "这张照片已经不在图库里"
        case .notEditable: return "这个相册不能修改"
        case .albumNotEmpty: return "相册里还有照片，不能这样删"
        }
    }
}

@MainActor
final class AlbumClient {
    func albums() async -> [AlbumSummary] {
        await Task.detached(priority: .userInitiated, operation: Self.enumerateAlbums).value
    }

    /// 当前照片已经在哪些普通相册里。
    func albumIDs(containing localIdentifier: String) async -> Set<String> {
        await Task.detached(priority: .userInitiated) { Self.containingAlbumIDs(localIdentifier) }.value
    }

    /// 相册里的静态图片，按拍摄日期从新到旧。视频留给视频入口。
    func photoIDs(in albumID: String) async -> [String] {
        await Task.detached(priority: .userInitiated) { Self.photoIDs(in: albumID) }.value
    }

    /// 只删空相册。相册里的照片不受影响。
    func deleteEmpty(_ albumID: String) async throws {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [albumID],
            options: nil
        ).firstObject else {
            throw AlbumError.missingAlbum
        }
        guard PHAsset.fetchAssets(in: collection, options: nil).count == 0 else {
            throw AlbumError.albumNotEmpty
        }
        guard collection.canPerform(.delete) else { throw AlbumError.notEditable }
        let collections = [collection] as NSArray
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.deleteAssetCollections(collections)
        }
    }

    func add(_ assetID: String, to albumID: String) async throws {
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject else {
            throw AlbumError.missingAlbum
        }
        guard album.canPerform(.addContent) else { throw AlbumError.notEditable }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil)
        guard assets.count > 0 else { throw AlbumError.missingAsset }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: album)?.addAssets(assets)
        }
    }

    @discardableResult
    func create(title: String, adding assetID: String) async throws -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AlbumError.emptyTitle }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil)
        let created = CreatedID()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: trimmed)
            if assets.count > 0 { request.addAssets(assets) }
            created.value = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard !created.value.isEmpty else { throw AlbumError.missingAlbum }
        return created.value
    }

    private nonisolated static func enumerateAlbums() -> [AlbumSummary] {
        let result = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var albums: [AlbumSummary] = []
        albums.reserveCapacity(result.count)
        result.enumerateObjects { collection, _, _ in
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            let cover = PHAsset.fetchKeyAssets(in: collection, options: nil)?.firstObject?.localIdentifier
                ?? assets.firstObject?.localIdentifier
            albums.append(
                AlbumSummary(
                    localIdentifier: collection.localIdentifier,
                    title: collection.localizedTitle ?? "",
                    assetCount: assets.count,
                    coverAssetID: cover
                )
            )
        }
        return albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private nonisolated static func containingAlbumIDs(_ assetID: String) -> Set<String> {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return [] }
        let result = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        var ids: Set<String> = []
        result.enumerateObjects { collection, _, _ in
            if collection.assetCollectionSubtype == .albumRegular { ids.insert(collection.localIdentifier) }
        }
        return ids
    }

    private nonisolated static func photoIDs(in albumID: String) -> [String] {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [albumID],
            options: nil
        ).firstObject else { return [] }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let assets = PHAsset.fetchAssets(in: collection, options: options)
        var ids: [String] = []
        ids.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, _ in
            if asset.mediaType == .image { ids.append(asset.localIdentifier) }
        }
        return ids
    }
}

/// performChanges 的闭包不在调用方的隔离域里跑，用它把新建相册的 id 带出来。
private nonisolated final class CreatedID: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = ""

    var value: String {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }
}
