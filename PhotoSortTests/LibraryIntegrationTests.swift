import Foundation
import Photos
import SwiftData
import Testing
import UIKit
@testable import PhotoSort

@Suite("图库、相册与取图（真实相册）", .serialized)
@MainActor
struct LibraryIntegrationTests {
    private func makeModel() throws -> ReviewModel {
        let schema = Schema([
            KeptAsset.self, DecisionRecord.self, ReviewSessionRecord.self, ScreenshotTextRecord.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let model = ReviewModel(
            store: SwiftDataKeptStore(container: container),
            library: PhotoLibraryClient(),
            albums: AlbumClient(),
            images: ImageLoader.shared,
            syncClient: ICloudProgressClient(),
            syncStateStore: LocalSyncStateStore(
                fileURL: FileManager.default.temporaryDirectory
                    .appendingPathComponent("photosort-album-\(UUID().uuidString).json")
            )
        )
        return model
    }

    private func waitUntil(timeout: TimeInterval = 10, _ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    @Test("授权状态映射")
    func accessMapping() {
        #expect(LibraryAccess(.notDetermined) == .undetermined)
        #expect(LibraryAccess(.authorized) == .full)
        #expect(LibraryAccess(.limited) == .limited)
        #expect(LibraryAccess(.denied) == .denied)
        #expect(LibraryAccess(.restricted) == .denied)
        #expect(LibraryAccess.full.canRead)
        #expect(LibraryAccess.limited.canRead)
        #expect(!LibraryAccess.denied.canRead)
        #expect(LibraryAccess.full.grantsFullAccess)
        #expect(!LibraryAccess.limited.grantsFullAccess)
    }

    @Test("取图：正常照片返回图像，不存在的 id 返回 missing")
    func imageLoading() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard let photo = stamps.first(where: { !$0.isVideo }) else { return }

        final class Box {
            var image: UIImage?
            var missing = false
        }
        let box = Box()
        _ = ImageLoader.shared.request(
            localIdentifier: photo.id,
            targetSize: CGSize(width: 400, height: 400)
        ) { event in
            switch event {
            case .image(let image, let degraded):
                if !degraded { box.image = image }
            case .missing:
                box.missing = true
            case .failed, .progress:
                break
            }
        }
        await waitUntil { box.image != nil || box.missing }
        #expect(box.image != nil)
        #expect(box.image?.size.width ?? 0 > 0)
        #expect(!box.missing)

        var missing = false
        _ = ImageLoader.shared.request(localIdentifier: "missing/asset/id", targetSize: CGSize(width: 100, height: 100)) { event in
            if case .missing = event { missing = true }
        }
        #expect(missing)
    }

    @Test("相册：新建、加入、列表、按相册回顾与删除空相册")
    func albumLifecycle() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        let photos = stamps.filter { !$0.isVideo }
        guard photos.count >= 2 else { return }

        let client = AlbumClient()
        let title = "PhotoSortTest-\(UUID().uuidString.prefix(8))"
        let albumID = try await client.create(title: title, adding: photos[0].id)
        #expect((await client.albums()).contains {
            $0.localIdentifier == albumID && $0.title == title && $0.assetCount == 1
        })
        #expect((await client.albumIDs(containing: photos[0].id)).contains(albumID))
        #expect((await client.photoIDs(in: albumID)) == [photos[0].id])

        try await client.add(photos[1].id, to: albumID)
        let contents = await client.photoIDs(in: albumID)
        #expect(Set(contents) == Set([photos[0].id, photos[1].id]))

        await #expect(throws: AlbumError.albumNotEmpty) {
            try await client.deleteEmpty(albumID)
        }

        // 不存在的相册、空标题、空 id 都给出明确错误
        // 注意：真正删除相册会弹系统确认框，属于人工测试项，这里不触发。
        await #expect(throws: AlbumError.emptyTitle) {
            try await client.create(title: "   ", adding: photos[0].id)
        }
        await #expect(throws: AlbumError.missingAlbum) {
            try await client.deleteEmpty("missing/album")
        }
        await #expect(throws: AlbumError.missingAlbum) {
            try await client.add(photos[0].id, to: "missing/album")
        }
        await #expect(throws: AlbumError.missingAsset) {
            try await client.add("missing/asset", to: albumID)
        }

    }

    @Test("从整理页新建相册并直接按相册回顾")
    func albumReviewFlow() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        let stamps = await PhotoLibraryClient().mediaStamps()
        guard stamps.contains(where: { !$0.isVideo }) else { return }

        let model = try makeModel()
        await model.start()
        model.startScope(.photos)
        let current = try #require(model.currentID)
        model.openAlbumSheet()
        await waitUntil { !model.isLoadingAlbums }
        #expect(model.showsAlbumSheet)

        let title = "PhotoSortFlow-\(UUID().uuidString.prefix(8))"
        await model.createAlbum(named: title)
        await waitUntil { model.albumRows.contains { $0.title == title } }
        let album = try #require(model.albumRows.first { $0.title == title })
        #expect(model.albumsHoldingCurrent.contains(album.localIdentifier))
        #expect(album.coverAssetID == current)

        await model.startAlbumReview(album)
        #expect(!model.showsAlbums)
        model.activatePendingCustomReview()
        #expect(model.screen == .reviewing)
        #expect(model.activeScope == .album(title: title))
        #expect(model.resume?.total == 1)
        #expect(model.currentID == current)

        // 非空相册不能删，错误会显示在相册页
        await model.reloadAlbums()
        let nonEmpty = try #require(model.albumSummaries.first { $0.localIdentifier == album.localIdentifier })
        await model.deleteEmptyAlbum(nonEmpty)
        #expect(model.albumError != nil)

    }

    @Test("删除入口对空 id 给出明确错误")
    func deleteEmptyIDs() async {
        let client = PhotoLibraryClient()
        await #expect(throws: PhotoLibraryError.self) {
            try await client.delete(assetIDs: [])
        }
        await #expect(throws: PhotoLibraryError.self) {
            try await client.delete(assetIDs: ["missing/asset"])
        }
    }

    @Test("iCloud 同步默认关闭，关闭状态下操作是安全的空操作")
    func iCloudDisabledByDefault() async throws {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        // 用本机 UserDefaults 干净状态启动，测试结束恢复
        let defaults = UserDefaults.standard
        let key = "photosort.icloud.syncEnabled"
        let saved = defaults.object(forKey: key)
        defaults.removeObject(forKey: key)
        defer {
            if let saved { defaults.set(saved, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        let model = try makeModel()
        await model.start()
        #expect(!model.iCloudSyncEnabled)
        #expect(model.iCloudSyncStatus == .disabled)
        model.syncWithICloudNow()          // 关闭时不应发起请求
        model.setICloudSyncEnabled(false)  // 已是关闭，不改变状态
        #expect(!model.iCloudSyncEnabled)
        #expect(!model.isClearingICloudData)
    }
}
