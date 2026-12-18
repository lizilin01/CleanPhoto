//
//  ReviewModel.swift
//  整理照片
//
//  把抽组状态机、PhotoKit、决策日志和三个界面缝在一起。
//

import AVFoundation
import Foundation
import Observation
import Photos
import SwiftUI
import UIKit

enum LibraryTab: Hashable, Sendable {
    case review
    case clean
    case records
}

/// 图库派生数据。整块在后台一次算好，主线程只做赋值。
nonisolated struct ReviewLibraryIndex: Sendable {
    var visibleIDs: [String] = []
    var photoScopeIDs: [String] = []
    var orderedScreenshotIDs: [String] = []
    var videoIDs: [String] = []
    var videoIDSet: Set<String> = []
    var livePhotoIDSet: Set<String> = []
    var allVisibleIDs: Set<String> = []
    var createdAtByID: [String: Date] = [:]
    var videoDurations: [String: TimeInterval] = [:]
    var photoCandidates: [MediaCandidate] = []
    var photoYearCounts: [Int: Int] = [:]
    var videoYearCounts: [Int: Int] = [:]
    var screenshotYearCounts: [Int: Int] = [:]
    var photoYearMonthCounts: [Int: [Int]] = [:]
    var heroByYear: [Int: String] = [:]
    var memories: [MemoryYear] = []
    var timeline: [TimelineMonth] = []
    var timelineMonths: [TimelineMonth] = []
    var unknownDateTimeline: TimelineMonth?
    var monthKeyByPhotoID: [String: String] = [:]
    var photoDays: [PhotoDay] = []
    var dayIndexByKey: [String: Int] = [:]
    var dayIndexByPhotoID: [String: Int] = [:]
    var homeHeroID: String?

    static func make(from stamps: [PhotoStamp], now: Date = .now) -> ReviewLibraryIndex {
        var index = ReviewLibraryIndex()
        let calendar = LibraryGrouping.calendar
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let todayYear = today.year
        let todayMonth = today.month
        let todayDay = today.day

        index.visibleIDs.reserveCapacity(stamps.count)
        index.allVisibleIDs.reserveCapacity(stamps.count)
        var dates: [String: Date] = [:]
        dates.reserveCapacity(stamps.count)
        var durations: [String: TimeInterval] = [:]
        var monthCounts: [Int: [Int]] = [:]
        var heroes: [Int: String] = [:]

        var memoryBuckets: [Int: [String]] = [:]
        var timelineIndexByKey: [Int: Int] = [:]
        var datedMonths: [TimelineMonth] = []
        var unknownDateIDs: [String] = []
        var monthKeyByID: [String: String] = [:]
        monthKeyByID.reserveCapacity(stamps.count)
        var dayIndexByIntKey: [Int: Int] = [:]
        var days: [PhotoDay] = []
        var dayIndexByKey: [String: Int] = [:]
        var dayIndexByPhotoID: [String: Int] = [:]
        dayIndexByPhotoID.reserveCapacity(stamps.count)
        var firstPhotoID: String?

        for stamp in stamps {
            let id = stamp.id
            index.allVisibleIDs.insert(id)
            let date = stamp.createdAt
            if let date { dates[id] = date }

            if stamp.isVideo {
                index.videoIDs.append(id)
                index.videoIDSet.insert(id)
                if let duration = stamp.duration { durations[id] = duration }
                if let date {
                    let year = calendar.component(.year, from: date)
                    index.videoYearCounts[year, default: 0] += 1
                    if heroes[year] == nil { heroes[year] = id }
                }
                continue
            }

            if firstPhotoID == nil { firstPhotoID = id }
            index.visibleIDs.append(id)
            if stamp.isLivePhoto {
                index.livePhotoIDSet.insert(id)
            }
            if stamp.isScreenshot {
                index.orderedScreenshotIDs.append(id)
            } else {
                index.photoScopeIDs.append(id)
                index.photoCandidates.append(
                    MediaCandidate(
                        id: id,
                        createdAt: date,
                        burstIdentifier: stamp.burstIdentifier
                    )
                )
            }

            guard let date else {
                unknownDateIDs.append(id)
                monthKeyByID[id] = "unknown"
                continue
            }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            guard let year = parts.year, let month = parts.month, let day = parts.day else {
                unknownDateIDs.append(id)
                monthKeyByID[id] = "unknown"
                continue
            }

            index.photoYearCounts[year, default: 0] += 1
            if stamp.isScreenshot {
                index.screenshotYearCounts[year, default: 0] += 1
            } else if heroes[year] == nil {
                heroes[year] = id
            }
            if month >= 1 && month <= 12 {
                if monthCounts[year] == nil {
                    monthCounts[year] = Array(repeating: 0, count: 12)
                }
                monthCounts[year]![month - 1] += 1
            }

            if let todayMonth, let todayDay, let todayYear,
               month == todayMonth, day == todayDay, year < todayYear {
                memoryBuckets[year, default: []].append(id)
            }

            let monthIntKey = year * 16 + month
            let monthID: String
            if let idx = timelineIndexByKey[monthIntKey] {
                datedMonths[idx].ids.append(id)
                monthID = datedMonths[idx].id
            } else {
                let entry = TimelineMonth(year: year, month: month, ids: [id])
                timelineIndexByKey[monthIntKey] = datedMonths.count
                datedMonths.append(entry)
                monthID = entry.id
            }
            monthKeyByID[id] = monthID

            let dayIntKey = (year * 16 + month) * 32 + day
            let dayIdx: Int
            if let existing = dayIndexByIntKey[dayIntKey] {
                days[existing].ids.append(id)
                dayIdx = existing
            } else {
                dayIdx = days.count
                dayIndexByIntKey[dayIntKey] = dayIdx
                let key = LibraryGrouping.dayKeyString(year: year, month: month, day: day)
                dayIndexByKey[key] = dayIdx
                let start = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? date
                days.append(PhotoDay(key: key, date: start, ids: [id]))
            }
            dayIndexByPhotoID[id] = dayIdx
        }

        var allTimeline = datedMonths
        let unknownTimeline: TimelineMonth?
        if !unknownDateIDs.isEmpty {
            let unknown = TimelineMonth(year: 0, month: 0, ids: unknownDateIDs)
            allTimeline.append(unknown)
            unknownTimeline = unknown
        } else {
            unknownTimeline = nil
        }

        index.videoDurations = durations
        index.createdAtByID = dates
        index.photoYearMonthCounts = monthCounts
        index.heroByYear = heroes
        index.memories = memoryBuckets.keys.sorted(by: >).map {
            MemoryYear(year: $0, ids: memoryBuckets[$0] ?? [])
        }
        index.timeline = allTimeline
        index.timelineMonths = datedMonths
        index.unknownDateTimeline = unknownTimeline
        index.monthKeyByPhotoID = monthKeyByID
        index.photoDays = days
        index.dayIndexByKey = dayIndexByKey
        index.dayIndexByPhotoID = dayIndexByPhotoID
        index.homeHeroID = index.memories.first?.ids.first
            ?? index.photoScopeIDs.first
            ?? firstPhotoID
        return index
    }
}

@MainActor
@Observable
final class ReviewModel {
    enum Screen: Equatable {
        case loading
        case permission
        case ready
        case empty
        case reviewing
    }

    static let groupSizeOptions = [10, 15, 20, 25]
    static let cooldownOptions = [3, 6, 12, 36]
    static let defaultGroupSize = 15
    static let defaultCooldownMonths = 12

    private static let groupSizeKey = "photosort.review.groupSize"
    private static let cooldownKey = "photosort.review.cooldownMonths"
    private static let iCloudSyncEnabledKey = "photosort.icloud.syncEnabled"
    private static let insightsCompletedOnceKey = "photosort.insights.completedOnce"

    private let library: PhotoLibraryClient
    private let albums: AlbumClient
    private let images: ImageLoader
    private let store: SwiftDataKeptStore
    private let syncClient: ICloudProgressClient
    private let syncStateStore: LocalSyncStateStore

    private(set) var screen: Screen = .loading
    private(set) var access: LibraryAccess = .undetermined
    private(set) var currentID: String?
    private(set) var currentImage: UIImage?
    private(set) var currentDate: Date?
    private(set) var isCurrentPending = false
    private(set) var cloudProgress: Double?
    private(set) var pendingIDs: [String] = []
    private(set) var albumRows: [AlbumSummary] = []
    private(set) var albumsHoldingCurrent: Set<String> = []

    var notice: String?
    var showsDeleteConfirm = false
    var showsAlbumSheet = false
    var showsReview = false
    var showsSettings = false
    var showsBlindBox = false
    var showsVideoPlayer = false
    var showsSimilarGroups = false
    var showsDuplicateGroups = false
    var showsDayMemory = false
    var showsAlbums = false
    var lookPhotoID: String?
    /// 小组件深链在启动完成前先记这里。
    private var pendingWidgetLookID: String?
    var selectedTab: LibraryTab = .review

    private(set) var memories: [MemoryYear] = []
    private(set) var timeline: [TimelineMonth] = []
    private(set) var timelineMonths: [TimelineMonth] = []
    private(set) var unknownDateTimeline: TimelineMonth?
    private(set) var photoDays: [PhotoDay] = []
    private(set) var reviewedCountByMonthKey: [String: Int] = [:]

    private(set) var keptIDs: Set<String> = []
    private(set) var keptRecords: [KeptRecord] = []
    private(set) var videoIDs: [String] = []
    private(set) var videoDurations: [String: TimeInterval] = [:]
    private(set) var activeScope: ReviewScope = .photos
    private(set) var weeklySummary = WeeklyReviewSummary(viewed: 0, kept: 0, released: 0)
    private(set) var homeHeroID: String?
    private(set) var groupSize: Int
    private(set) var cooldownMonths: Int
    private(set) var iCloudSyncEnabled: Bool
    private(set) var iCloudSyncStatus: ICloudSyncStatus
    private(set) var lastICloudSyncAt: Date?
    private(set) var isClearingICloudData = false
    private(set) var iCloudClearNotice: String?
    private(set) var releasedCount = 0
    private(set) var reportYears: [Int] = []
    private(set) var hasUnkeptPhotos = false

    private(set) var insights: MediaInsights?
    private(set) var insightProgress: Double?
    private(set) var isAnalyzingInsights = false
    private(set) var insightError: String?
    private(set) var videoPlayerID: String?
    private(set) var dayFocus: PhotoDay?

    private(set) var albumSummaries: [AlbumSummary] = []
    private(set) var isLoadingAlbums = false
    private(set) var deletingAlbumID: String?
    var albumError: String?
    /// 加入相册面板的异步加载与新建/加入操作共用，过期的加载结果直接丢弃。
    @ObservationIgnored private var albumRowsRevision = 0

    var showsTextSearch = false
    var showsYearReport = false
    private(set) var screenshotTexts: [String: String] = [:]
    private(set) var isIndexingScreenshotText = false
    private(set) var screenshotTextProgress: Double?
    private(set) var screenshotTextError: String?
    private(set) var indexedScreenshotCount = 0
    private var didLoadScreenshotTexts = false
    private var textIndexTask: Task<Void, Never>?

    private var pool = ReviewPool()
    private var resumable: ReviewSessionSnapshot?
    private var visibleIDs: [String] = []
    private var photoScopeIDs: [String] = []
    private var orderedScreenshotIDs: [String] = []
    private var videoIDSet: Set<String> = []
    private var livePhotoIDSet: Set<String> = []
    private var allVisibleIDs: Set<String> = []
    private var createdAtByID: [String: Date] = [:]
    private var photoCandidates: [MediaCandidate] = []
    private var photoYearCounts: [Int: Int] = [:]
    private var videoYearCounts: [Int: Int] = [:]
    private var screenshotYearCounts: [Int: Int] = [:]
    private var photoYearMonthCounts: [Int: [Int]] = [:]
    private var heroByYear: [Int: String] = [:]
    private var customRoundIDs: [String] = []
    private var pendingCustomReview: (scope: ReviewScope, ids: [String])?
    @ObservationIgnored private let insightsStore = MediaInsightsStore()
    @ObservationIgnored private var didLoadPersistedInsights = false
    private var insightsGeneration = 0
    private var insightsTask: Task<Void, Never>?
    private var decisionEntries: [DecisionEntry] = []
    private var latestActions: [String: DecisionAction] = [:]
    private var lastDecidedAt: [String: Date] = [:]
    private var decisionYears: Set<Int> = []
    @ObservationIgnored private var monthKeyByPhotoID: [String: String] = [:]
    @ObservationIgnored private var dayIndexByKey: [String: Int] = [:]
    @ObservationIgnored private var dayIndexByPhotoID: [String: Int] = [:]
    private var yearReportRevision = 0
    @ObservationIgnored private var yearReportCache: [Int: YearReport] = [:]
    @ObservationIgnored private var libraryIndexGeneration = 0
    @ObservationIgnored private var libraryChangeTask: Task<Void, Never>?
    @ObservationIgnored private var libraryRefreshQueued = false
    @ObservationIgnored private var libraryRefreshRunning = false
    @ObservationIgnored private var imageLoadGeneration = 0
    @ObservationIgnored private let cachedImages = NSCache<NSString, UIImage>()
    @ObservationIgnored private var activeRequest: PHImageRequestID?
    @ObservationIgnored private var neighborRequests: [String: PHImageRequestID] = [:]
    @ObservationIgnored private var sessionPersistTask: Task<Void, Never>?
    @ObservationIgnored private let notificationFeedback = UINotificationFeedbackGenerator()
    @ObservationIgnored private let selectionFeedback = UISelectionFeedbackGenerator()
    @ObservationIgnored private var targetSize = CGSize(width: 900, height: 900)
    @ObservationIgnored private var started = false
    @ObservationIgnored private var syncState: LocalSyncState
    @ObservationIgnored private var cloudSyncDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var cloudSyncRunning = false
    @ObservationIgnored private var cloudSyncQueued = false
    @ObservationIgnored private var cloudSyncRevision = 0
    @ObservationIgnored private var hasPendingCloudChanges = false
    @ObservationIgnored private var lastSyncAttemptAt: Date?
    @ObservationIgnored private var kvsChangeObserver: NSObjectProtocol?

    init(
        store: SwiftDataKeptStore,
        library: PhotoLibraryClient,
        albums: AlbumClient,
        images: ImageLoader,
        syncClient: ICloudProgressClient = ICloudProgressClient(),
        syncStateStore: LocalSyncStateStore = LocalSyncStateStore()
    ) {
        self.store = store
        self.library = library
        self.albums = albums
        self.images = images
        self.syncClient = syncClient
        self.syncStateStore = syncStateStore
        cachedImages.countLimit = 6
        cachedImages.totalCostLimit = 48 * 1024 * 1024

        let defaults = UserDefaults.standard
        let savedGroupSize = defaults.integer(forKey: Self.groupSizeKey)
        groupSize = Self.groupSizeOptions.contains(savedGroupSize) ? savedGroupSize : Self.defaultGroupSize
        let savedCooldown = defaults.integer(forKey: Self.cooldownKey)
        cooldownMonths = Self.cooldownOptions.contains(savedCooldown) ? savedCooldown : Self.defaultCooldownMonths

        let syncEnabled = defaults.object(forKey: Self.iCloudSyncEnabledKey) as? Bool ?? false
        iCloudSyncEnabled = syncEnabled
        let loadedSyncState = syncStateStore.load()
        syncState = loadedSyncState
        lastICloudSyncAt = loadedSyncState.lastSyncedAt
        iCloudSyncStatus = syncEnabled ? (loadedSyncState.lastSyncedAt.map { .synced($0) } ?? .idle) : .disabled

        reloadJournal()
        library.onChange = { [weak self] in self?.libraryDidChange() }
        kvsChangeObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { [weak self] notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            guard reason == NSUbiquitousKeyValueStoreServerChange
                || reason == NSUbiquitousKeyValueStoreInitialSyncChange
            else { return }
            MainActor.assumeIsolated {
                self?.handleExternalICloudChange()
            }
        }
    }

    deinit {
        if let kvsChangeObserver {
            NotificationCenter.default.removeObserver(kvsChangeObserver)
        }
    }

    static func bootstrap() -> ReviewModel? {
        guard let container = try? SwiftDataKeptStore.makeContainer() else { return nil }
        return ReviewModel(
            store: SwiftDataKeptStore(container: container),
            library: PhotoLibraryClient(),
            albums: AlbumClient(),
            images: ImageLoader.shared
        )
    }

    // MARK: - 数字

    var seenCount: Int { latestActions.count }

    var keptCount: Int { keptIDs.count }

    var screenshotCount: Int { orderedScreenshotIDs.count }

    var imageCount: Int { visibleIDs.count }

    var videoCount: Int { videoIDs.count }

    var hasPhotosInLibrary: Bool { !visibleIDs.isEmpty }

    var hasMediaInLibrary: Bool { !visibleIDs.isEmpty || !videoIDs.isEmpty }

    var activeScopeTotal: Int { scopeIDs(for: activeScope).count }

    /// 当前范围里，清掉本轮已看过之后还能再次抽出的张数（已保留和冷却期内的不进候选）。
    var activeScopeReplayableCount: Int {
        guard !activeScope.isCustomRound else { return 0 }
        let cooled = cooledIDs
        return scopeIDs(for: activeScope).reduce(0) { count, id in
            count + (!keptIDs.contains(id) && !cooled.contains(id) ? 1 : 0)
        }
    }

    var canReplayActiveScope: Bool {
        activeScopeReplayableCount > 0
    }

    var currentIsVideo: Bool {
        guard let id = currentID else { return false }
        return videoIDSet.contains(id)
    }

    var currentIsLivePhoto: Bool {
        guard let id = currentID else { return false }
        return livePhotoIDSet.contains(id)
    }

    var currentVideoDuration: TimeInterval? {
        guard let id = currentID else { return nil }
        return videoDurations[id]
    }

    var analyzableCount: Int { photoCandidates.count }

    var insightsReady: Bool { insights != nil }

    var similarGroups: [SimilarGroup] { insights?.similarGroups ?? [] }

    var similarGroupCount: Int { similarGroups.count }

    var similarPhotoCount: Int {
        insights?.similarGroups.reduce(0) { $0 + $1.ids.count } ?? 0
    }

    var duplicateGroups: [SimilarGroup] { insights?.duplicateGroups ?? [] }

    var duplicateGroupCount: Int { duplicateGroups.count }

    var duplicatePhotoCount: Int {
        insights?.duplicateGroups.reduce(0) { $0 + $1.ids.count } ?? 0
    }

    var analyzedCount: Int { insights?.analyzedCount ?? 0 }

    var pendingScreenshotTextCount: Int {
        max(0, orderedScreenshotIDs.count - indexedScreenshotCount)
    }

    var hasScreenshotTextIndex: Bool {
        !orderedScreenshotIDs.isEmpty && pendingScreenshotTextCount == 0
    }

    var defaultReportYear: Int {
        let current = LibraryGrouping.calendar.component(.year, from: .now)
        if reportYears.contains(current) { return current }
        return reportYears.first ?? current
    }

    var dayFocusIDs: [String] {
        guard let key = dayFocus?.key, let idx = dayIndexByKey[key], photoDays.indices.contains(idx) else {
            return dayFocus?.ids ?? []
        }
        return photoDays[idx].ids
    }

    var resume: ReviewResumeSummary? {
        if screen == .reviewing, !pool.group.isEmpty {
            return ReviewResumeSummary(
                scope: activeScope,
                done: min(pool.index, pool.group.count),
                total: pool.group.count
            )
        }
        guard let resumable else { return nil }
        return ReviewResumeSummary(
            scope: resumable.scope,
            done: min(resumable.cursor, resumable.group.count),
            total: resumable.group.count
        )
    }

    var photosResume: ReviewResumeSummary? { resume?.scope == .photos ? resume : nil }

    func reviewedCount(for month: TimelineMonth) -> Int {
        reviewedCountByMonthKey[month.id] ?? 0
    }

    func reviewedCount(in ids: [String]) -> Int {
        ids.reduce(0) { $0 + (latestActions[$1] == nil ? 0 : 1) }
    }

    func createdAt(for id: String) -> Date? { createdAtByID[id] }

    func isKept(_ id: String) -> Bool { keptIDs.contains(id) }

    func isVideo(_ id: String) -> Bool { videoIDSet.contains(id) }

    /// 盲盒从还没留下、也不在冷却期里的照片中抽一张。
    func randomUnkeptID(excluding: String? = nil) -> String? {
        let available = visibleIDs.filter { !keptIDs.contains($0) }
        let cooled = cooledIDs
        let fresh = available.filter { !cooled.contains($0) && $0 != excluding }
        if let id = fresh.randomElement() { return id }
        return available.filter { $0 != excluding }.randomElement()
    }

    /// 盲盒翻开一张时记一次「看过」。
    func recordBlindBoxSeen(_ id: String) {
        noteDecision(id, action: .seen, source: .blindBox, scope: .photos)
    }

    /// 盲盒上的留下。若这张正好是整理里的当前张，整理会跳到下一张。
    func keepBlindBox(_ id: String) async -> Bool {
        let now = Date.now
        let decisionID = UUID()
        let assetDate = createdAtByID[id]
        do {
            try store.keepAndRecordDecision(
                id,
                decisionID: decisionID,
                source: .blindBox,
                scope: .photos,
                at: now,
                assetDate: assetDate
            )
        } catch {
            return false
        }
        markKept(id, at: now, scheduleSync: false)
        applyDecisionInMemory(
            id: decisionID,
            assetID: id,
            action: .keep,
            source: .blindBox,
            scope: .photos,
            date: now,
            assetDate: assetDate
        )
        recomputeWeekly()
        scheduleCloudSync()
        if currentID == id { showCurrent() }
        return true
    }

    /// 时间轴或盲盒里点开的这一张。留下不翻页；若它正是整理里的当前张，整理会跳过。
    func keepLookPhoto(_ id: String) async -> Bool {
        let now = Date.now
        let decisionID = UUID()
        let scope = lookScope(for: id)
        let assetDate = createdAtByID[id]
        do {
            try store.keepAndRecordDecision(
                id,
                decisionID: decisionID,
                source: .look,
                scope: scope,
                at: now,
                assetDate: assetDate
            )
        } catch {
            return false
        }
        markKept(id, at: now, scheduleSync: false)
        applyDecisionInMemory(
            id: decisionID,
            assetID: id,
            action: .keep,
            source: .look,
            scope: scope,
            date: now,
            assetDate: assetDate
        )
        recomputeWeekly()
        scheduleCloudSync()
        if currentID == id {
            isCurrentPending = false
            showCurrent()
        }
        return true
    }

    /// 系统会再问一次。用户点取消时不动照片，返回 false 且不提示。
    func deleteLookPhoto(_ id: String, source: DecisionSource = .look) async -> Bool {
        await cacheCloudIdentifiers(for: [id])
        do {
            try await library.delete(assetIDs: [id])
        } catch {
            if Self.userCancelled(error) { return false }
            notice = "删除没成功：\(error.localizedDescription)"
            return false
        }
        noteDecision(id, action: .release, source: source, scope: lookScope(for: id))
        let wasKept = keptIDs.contains(id)
        try? store.remove([id])
        removeKeptLocally([id])
        if wasKept {
            syncState.recordUnkept(localID: id, cloudID: nil, at: .now)
            syncStateStore.save(syncState)
            scheduleCloudSync()
        }
        if currentID == id { isCurrentPending = false }
        await refreshLibraryIndex()
        pruneKeptRecords()
        if currentID == id { apply(pool.skipMissingCurrent()) }
        return true
    }

    private static func userCancelled(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == PHPhotosErrorDomain && ns.code == PHPhotosError.userCancelled.rawValue
    }

    var nextPhotoID: String? {
        let next = pool.index + 1
        guard pool.group.indices.contains(next) else { return nil }
        return pool.group[next]
    }

    var previousPhotoID: String? {
        var probe = pool.index
        while probe > 0 {
            probe -= 1
            if !pool.kept.contains(pool.group[probe]) { return pool.group[probe] }
        }
        return nil
    }

    func image(for id: String) -> UIImage? {
        cachedImages.object(forKey: id as NSString)
    }

    func isPendingDelete(id: String) -> Bool { pool.isPendingDelete(id) }

    func undoKeep(_ record: KeptRecord) {
        undoKeeps([record.localIdentifier])
    }

    func undoKeeps(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        do {
            try store.remove(ids)
        } catch {
            notice = "取消保留没成功"
            return
        }
        let now = Date.now
        for id in ids {
            syncState.recordUnkept(localID: id, cloudID: nil, at: now)
        }
        syncStateStore.save(syncState)
        removeKeptLocally(ids)
        scheduleCloudSync()
    }

    // MARK: - 设置

    func setGroupSize(_ value: Int) {
        guard Self.groupSizeOptions.contains(value) else { return }
        groupSize = value
        UserDefaults.standard.set(value, forKey: Self.groupSizeKey)
        syncState.preferencesUpdatedAt = .now
        syncStateStore.save(syncState)
        scheduleCloudSync()
    }

    func setCooldownMonths(_ value: Int) {
        guard Self.cooldownOptions.contains(value) else { return }
        cooldownMonths = value
        UserDefaults.standard.set(value, forKey: Self.cooldownKey)
        syncState.preferencesUpdatedAt = .now
        syncStateStore.save(syncState)
        scheduleCloudSync()
    }

    func setICloudSyncEnabled(_ enabled: Bool) {
        guard iCloudSyncEnabled != enabled else { return }
        iCloudClearNotice = nil
        iCloudSyncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.iCloudSyncEnabledKey)
        if enabled {
            iCloudSyncStatus = lastICloudSyncAt.map { .synced($0) } ?? .idle
            Task { await self.syncWithICloud(manual: true) }
        } else {
            cloudSyncDebounceTask?.cancel()
            cloudSyncDebounceTask = nil
            cloudSyncQueued = false
            iCloudSyncStatus = .disabled
        }
    }

    func syncWithICloudNow() {
        guard iCloudSyncEnabled else { return }
        iCloudClearNotice = nil
        Task { await self.syncWithICloud(manual: true) }
    }

    func clearICloudProgress() async {
        guard !isClearingICloudData, !cloudSyncRunning else { return }
        cloudSyncDebounceTask?.cancel()
        cloudSyncDebounceTask = nil
        cloudSyncQueued = false
        isClearingICloudData = true
        iCloudClearNotice = nil

        let outcome = await syncClient.deleteRemoteProgress()
        switch outcome {
        case .deleted:
            iCloudSyncEnabled = false
            UserDefaults.standard.set(false, forKey: Self.iCloudSyncEnabledKey)
            syncState = LocalSyncState()
            syncStateStore.save(syncState)
            lastICloudSyncAt = nil
            hasPendingCloudChanges = false
            iCloudSyncStatus = .disabled
            iCloudClearNotice = "已清除 iCloud 云端记录，本机记录不受影响"
        case .unavailable(let message), .failed(let message):
            iCloudClearNotice = message
        }
        isClearingICloudData = false
    }

    func syncOnForeground() {
        guard iCloudSyncEnabled, started, access.canRead, screen != .loading else { return }
        if !hasPendingCloudChanges, let last = lastSyncAttemptAt, Date.now.timeIntervalSince(last) < 30 {
            return
        }
        Task { await self.syncWithICloud(manual: false) }
    }

    func flushSyncOnBackground() {
        guard iCloudSyncEnabled, hasPendingCloudChanges, started, access.canRead else { return }
        cloudSyncDebounceTask?.cancel()
        cloudSyncDebounceTask = nil
        var taskID: UIBackgroundTaskIdentifier = .invalid
        taskID = UIApplication.shared.beginBackgroundTask(withName: "PhotoSortICloudSync") {
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
        Task {
            await self.syncWithICloud(manual: false)
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
    }

    // MARK: - 启动

    func start() async {
        guard !started else { return }
        started = true
        library.startObserving()
        access = library.access
        if access.canRead { await reload() } else { screen = .permission }
    }

    /// 说明页上的按钮才触发系统权限弹窗。
    func requestAccess() async {
        access = await library.requestAccess()
        if access.canRead { await reload() } else { screen = .permission }
    }

    func openMorePhotos() {
        library.presentLimitedLibraryPicker()
    }

    /// 小组件深链进单张照片页。启动还没完成时先记下，索引就绪再落导航。
    func openFromWidget(_ id: String) {
        guard !id.isEmpty else { return }
        if screen == .loading {
            pendingWidgetLookID = id
            return
        }
        lookPhotoID = id
    }

    private func reload() async {
        screen = .loading
        access = library.access
        libraryIndexGeneration += 1
        let generation = libraryIndexGeneration

        async let stampsTask = library.mediaStamps()
        async let storeSnapshotTask = store.loadInitialSnapshotAsync()
        let (stamps, initialStore) = await (stampsTask, storeSnapshotTask)

        let index = await Task.detached(priority: .userInitiated) {
            ReviewLibraryIndex.make(from: stamps)
        }.value

        if generation == libraryIndexGeneration {
            applyLibraryIndex(index)
        }
        applyStoreSnapshot(initialStore)
        pruneKeptRecords()
        loadResumableSession(preloaded: initialStore.session)
        // 打开 App 停在回顾页，整理要等用户从主按钮或范围入口进去。
        screen = .ready
        if let pendingWidgetLookID {
            self.pendingWidgetLookID = nil
            lookPhotoID = pendingWidgetLookID
        }
        if libraryRefreshQueued {
            libraryRefreshQueued = false
            await refreshLibraryCoalesced()
        }
        if iCloudSyncEnabled {
            Task { await self.syncWithICloud(manual: false) }
        }
    }

    /// 系统一次图库变更往往连发多条通知，合并成一次索引刷新。
    /// 正在读图库时先记下，这次刷新结束再补，避免通知被丢掉。
    private func libraryDidChange() {
        guard access.canRead else { return }
        if screen == .loading || libraryRefreshRunning {
            libraryRefreshQueued = true
            return
        }
        libraryChangeTask?.cancel()
        libraryChangeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            await self.refreshLibraryCoalesced()
        }
    }

    private func refreshLibraryCoalesced() async {
        if screen == .loading || libraryRefreshRunning {
            libraryRefreshQueued = true
            return
        }
        libraryRefreshRunning = true
        await handleLibraryChange()
        libraryRefreshRunning = false
        guard libraryRefreshQueued else { return }
        libraryRefreshQueued = false
        await refreshLibraryCoalesced()
    }

    private func handleLibraryChange() async {
        access = library.access
        await refreshLibraryIndex()
        await promoteUnmatchedRemoteKeptIfAvailable()
        pruneKeptRecords()
        guard screen == .reviewing else {
            loadResumableSession()
            return
        }
        if let id = currentID, !allVisibleIDs.contains(id) {
            apply(pool.skipMissingCurrent())
        } else {
            persistSession()
        }
    }

    private func refreshLibraryIndex() async {
        libraryIndexGeneration += 1
        let generation = libraryIndexGeneration
        let stamps = await library.mediaStamps()
        let index = await Task.detached(priority: .userInitiated) {
            ReviewLibraryIndex.make(from: stamps)
        }.value
        guard generation == libraryIndexGeneration else { return }
        applyLibraryIndex(index)
    }

    private func applyLibraryIndex(_ index: ReviewLibraryIndex) {
        visibleIDs = index.visibleIDs
        photoScopeIDs = index.photoScopeIDs
        orderedScreenshotIDs = index.orderedScreenshotIDs
        videoIDs = index.videoIDs
        videoIDSet = index.videoIDSet
        livePhotoIDSet = index.livePhotoIDSet
        allVisibleIDs = index.allVisibleIDs
        createdAtByID = index.createdAtByID
        videoDurations = index.videoDurations
        photoCandidates = index.photoCandidates
        photoYearCounts = index.photoYearCounts
        videoYearCounts = index.videoYearCounts
        screenshotYearCounts = index.screenshotYearCounts
        photoYearMonthCounts = index.photoYearMonthCounts
        heroByYear = index.heroByYear
        memories = index.memories
        timeline = index.timeline
        timelineMonths = index.timelineMonths
        unknownDateTimeline = index.unknownDateTimeline
        monthKeyByPhotoID = index.monthKeyByPhotoID
        photoDays = index.photoDays
        dayIndexByKey = index.dayIndexByKey
        dayIndexByPhotoID = index.dayIndexByPhotoID
        homeHeroID = index.homeHeroID

        if let focus = dayFocus {
            if let idx = dayIndexByKey[focus.key], photoDays.indices.contains(idx) {
                dayFocus = photoDays[idx]
            }
        }
        refreshHasUnkeptPhotos()
        refreshScreenshotTextCount()
        rebuildMonthReviewedCounts()
        rebuildReportYears()
        invalidateYearReportCache()
        syncInsightsWithLibrary()
    }

    private func applyStoreSnapshot(_ snapshot: InitialStoreSnapshot) {
        keptRecords = snapshot.keptRecords
        keptIDs = Set(snapshot.keptRecords.map(\.localIdentifier))
        pool.apply(kept: keptIDs)
        refreshHasUnkeptPhotos()
        applyJournal(snapshot.decisions)
        backfillKeptDecisions()
    }

    private func reloadStoreState() {
        let records = store.all()
        keptRecords = records
        keptIDs = Set(records.map(\.localIdentifier))
        pool.apply(kept: keptIDs)
        refreshHasUnkeptPhotos()
        reloadJournal()
        backfillKeptDecisions()
    }

    /// 老版本只有保留记录，没有决策日志。补一条 keep，数字和日志才对得上。
    private func backfillKeptDecisions() {
        let missing = keptRecords.filter { latestActions[$0.localIdentifier] == nil }
        guard !missing.isEmpty else { return }
        let calendar = LibraryGrouping.calendar
        let entries = missing.map { record in
            DecisionEntry(
                assetID: record.localIdentifier,
                action: .keep,
                source: .look,
                scopeKey: ReviewScope.photos.key,
                date: record.keptAt,
                assetDate: createdAtByID[record.localIdentifier]
            )
        }
        // 整批写失败就保持原样，下次启动再补，避免内存和数据库各记各的。
        do { try store.recordDecisions(entries) }
        catch { return }
        for entry in entries {
            decisionEntries.append(entry)
            latestActions[entry.assetID] = entry.action
            lastDecidedAt[entry.assetID] = entry.date
            if let assetDate = entry.assetDate {
                decisionYears.insert(calendar.component(.year, from: assetDate))
            }
        }
        decisionEntries.sort { $0.date < $1.date }
        rebuildMonthReviewedCounts()
        rebuildReportYears()
        recomputeWeekly()
        invalidateYearReportCache()
    }

    private func reloadJournal() {
        applyJournal(store.loadDecisions())
    }

    private func applyJournal(_ entries: [DecisionEntry]) {
        decisionEntries = entries
        latestActions.removeAll(keepingCapacity: true)
        lastDecidedAt.removeAll(keepingCapacity: true)
        decisionYears.removeAll(keepingCapacity: true)
        let calendar = LibraryGrouping.calendar
        for entry in decisionEntries {
            latestActions[entry.assetID] = entry.action
            lastDecidedAt[entry.assetID] = entry.date
            if let date = entry.assetDate ?? createdAtByID[entry.assetID] {
                decisionYears.insert(calendar.component(.year, from: date))
            }
        }
        releasedCount = latestActions.values.reduce(0) { $0 + ($1 == .release ? 1 : 0) }
        rebuildMonthReviewedCounts()
        rebuildReportYears()
        recomputeWeekly()
        invalidateYearReportCache()
    }

    private func rebuildMonthReviewedCounts() {
        var counts: [String: Int] = [:]
        counts.reserveCapacity(timelineMonths.count)
        for id in latestActions.keys {
            if let monthKey = monthKeyByPhotoID[id] {
                counts[monthKey, default: 0] += 1
            }
        }
        reviewedCountByMonthKey = counts
    }

    private func recomputeWeekly() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .distantPast
        var viewed: Set<String> = []
        var kept = 0
        var released = 0
        for entry in decisionEntries.reversed() {
            if entry.date < cutoff { break }
            viewed.insert(entry.assetID)
            if entry.action == .keep { kept += 1 }
            if entry.action == .release { released += 1 }
        }
        weeklySummary = WeeklyReviewSummary(viewed: viewed.count, kept: kept, released: released)
    }

    private func rebuildReportYears() {
        reportYears = Set(photoYearCounts.keys)
            .union(videoYearCounts.keys)
            .union(decisionYears)
            .sorted(by: >)
    }

    private func noteDecision(
        _ id: String,
        action: DecisionAction,
        source: DecisionSource,
        scope: ReviewScope,
        at date: Date = .now
    ) {
        // 同一张的「看过」只在第一次落库，翻来翻去不把日志撑大。
        if action == .seen, latestActions[id] != nil { return }
        let assetDate = createdAtByID[id]
        let entryID = UUID()
        do {
            try store.recordDecision(
                id: entryID,
                assetID: id,
                action: action,
                source: source,
                scope: scope,
                at: date,
                assetDate: assetDate
            )
        } catch {
            if notice == nil { notice = "这次操作没写进本机记录" }
        }

        applyDecisionInMemory(
            id: entryID,
            assetID: id,
            action: action,
            source: source,
            scope: scope,
            date: date,
            assetDate: assetDate
        )
        recomputeWeekly()
        scheduleCloudSync()
    }

    private func applyDecisionInMemory(
        id entryID: UUID,
        assetID id: String,
        action: DecisionAction,
        source: DecisionSource,
        scope: ReviewScope,
        date: Date,
        assetDate: Date?
    ) {
        let previous = latestActions[id]
        decisionEntries.append(
            DecisionEntry(
                id: entryID,
                assetID: id,
                action: action,
                source: source,
                scopeKey: scope.key,
                date: date,
                assetDate: assetDate
            )
        )
        latestActions[id] = action
        lastDecidedAt[id] = date
        if previous == nil, let monthKey = monthKeyByPhotoID[id] {
            reviewedCountByMonthKey[monthKey, default: 0] += 1
        }
        if previous == .release {
            if action != .release { releasedCount -= 1 }
        } else if action == .release {
            releasedCount += 1
        }
        if let assetDate {
            let year = LibraryGrouping.calendar.component(.year, from: assetDate)
            if decisionYears.insert(year).inserted { rebuildReportYears() }
        }
        invalidateYearReportCache()
    }

    private func lookScope(for id: String) -> ReviewScope {
        if videoIDSet.contains(id) { return .videos }
        guard let date = createdAtByID[id] else { return .photos }
        let parts = LibraryGrouping.calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return .photos }
        return .month(year: year, month: month)
    }

    /// 只有完全访问时，才删掉「图库里已经不存在」的旧保留记录。
    /// 部分访问时不删，避免当时看不见的照片以后被重新抽到。
    private func pruneKeptRecords() {
        guard access.grantsFullAccess else { return }
        let doomed = keptIDs.subtracting(allVisibleIDs)
        guard !doomed.isEmpty else { return }
        try? store.remove(doomed)
        let now = Date.now
        for id in doomed {
            syncState.recordUnkept(localID: id, cloudID: nil, at: now)
        }
        syncStateStore.save(syncState)
        removeKeptLocally(doomed)
        scheduleCloudSync()
    }

    private func markKept(_ id: String, at date: Date = .now, scheduleSync: Bool = true) {
        guard keptIDs.insert(id).inserted else { return }
        keptRecords.removeAll { $0.localIdentifier == id }
        keptRecords.insert(KeptRecord(localIdentifier: id, keptAt: date), at: 0)
        syncState.recordKept(localID: id, cloudID: syncState.knownCloudIDs[id])
        syncStateStore.save(syncState)
        refreshHasUnkeptPhotos()
        pool.apply(kept: keptIDs)
        invalidateYearReportCache()
        if scheduleSync { scheduleCloudSync() }
    }

    private func removeKeptLocally(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        keptIDs.subtract(ids)
        keptRecords.removeAll { ids.contains($0.localIdentifier) }
        refreshHasUnkeptPhotos()
        pool.apply(kept: keptIDs)
        invalidateYearReportCache()
    }

    private func refreshHasUnkeptPhotos() {
        hasUnkeptPhotos = visibleIDs.contains { !keptIDs.contains($0) }
    }

    // MARK: - 范围与断点

    private func scopeIDs(for scope: ReviewScope) -> [String] {
        switch scope {
        case .photos:
            return photoScopeIDs
        case .screenshots:
            return orderedScreenshotIDs
        case .videos:
            return videoIDs
        case .similar, .duplicates, .blurry, .album:
            return customRoundIDs
        case .month(let year, let month):
            return timeline.first { $0.year == year && $0.month == month }?.ids ?? []
        }
    }

    private var cooledIDs: Set<String> {
        guard cooldownMonths > 0 else { return [] }
        let cutoff = Calendar.current.date(byAdding: .month, value: -cooldownMonths, to: .now) ?? .distantPast
        var ids: Set<String> = []
        for (id, action) in latestActions where action == .release {
            if let date = lastDecidedAt[id], date > cutoff { ids.insert(id) }
        }
        return ids
    }

    private func loadResumableSession(preloaded: ReviewSessionSnapshot? = nil) {
        guard screen != .reviewing else { return }
        guard let saved = preloaded ?? store.loadSession() else {
            resumable = nil
            return
        }
        let visibleSet = allVisibleIDs
        let filtered = saved.group.filter { visibleSet.contains($0) }
        guard !filtered.isEmpty else {
            clearPersistedSession(recordCloudClear: false)
            resumable = nil
            return
        }
        let prefix = saved.group.prefix(min(max(saved.cursor, 0), saved.group.count))
        let cursor = prefix.reduce(0) { $0 + (visibleSet.contains($1) ? 1 : 0) }
        let pending = saved.pending.filter { visibleSet.contains($0) }
        resumable = ReviewSessionSnapshot(
            scope: saved.scope,
            group: filtered,
            cursor: min(cursor, filtered.count),
            pending: pending,
            groupSize: saved.groupSize,
            updatedAt: saved.updatedAt
        )
    }

    /// 连续翻页时合并断点写盘，减少每滑一张就同步 fsync 一次 SQLite；退后台和组尾立刻落盘。
    private func persistSession(immediately: Bool = false) {
        sessionPersistTask?.cancel()
        if immediately {
            sessionPersistTask = nil
            writeSession()
        } else {
            sessionPersistTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self else { return }
                self.sessionPersistTask = nil
                self.writeSession()
            }
        }
        scheduleCloudSync(delay: .seconds(4))
    }

    func saveSessionOnBackground() {
        sessionPersistTask?.cancel()
        sessionPersistTask = nil
        writeSession()
        syncStateStore.flush()
    }

    private func writeSession() {
        guard screen == .reviewing, !pool.group.isEmpty else { return }
        store.saveSession(
            ReviewSessionSnapshot(
                scope: activeScope,
                group: pool.group,
                cursor: pool.index,
                pending: Array(pool.pendingDelete),
                groupSize: groupSize,
                updatedAt: .now
            )
        )
    }

    private func clearPersistedSession(recordCloudClear: Bool = true) {
        sessionPersistTask?.cancel()
        sessionPersistTask = nil
        store.clearSession()
        guard recordCloudClear else { return }
        syncState.sessionClearedAt = .now
        syncStateStore.save(syncState)
        scheduleCloudSync()
    }

    // MARK: - 进入回顾

    /// 从首页或断点卡继续当前一组。没有断点就从照片开始新一组。
    func openReview() {
        showsReview = true
        switch screen {
        case .reviewing:
            if currentID == nil || currentID.map({ keptIDs.contains($0) }) == true {
                showCurrent()
            }
        case .ready:
            if let snapshot = resumable {
                resume(snapshot)
            } else {
                activeScope = .photos
                drawNextGroup()
            }
        case .empty, .loading, .permission:
            break
        }
    }

    /// 从范围入口开始新的一组，会覆盖掉之前的断点。
    func startScope(_ scope: ReviewScope) {
        guard access.canRead else { return }
        showsDeleteConfirm = false
        showsAlbumSheet = false
        showsVideoPlayer = false
        activeScope = scope
        resumable = nil
        customRoundIDs = []
        pendingCustomReview = nil
        clearPersistedSession()
        clearImageCache()
        pool = ReviewPool()
        pool.apply(kept: keptIDs)
        showsReview = true
        drawNextGroup()
    }

    /// 首页照片主按钮：有照片断点就接着看，否则从照片开始新一组。
    func startPhotosReview() {
        if photosResume != nil {
            openReview()
        } else {
            startScope(.photos)
        }
    }

    /// 「再看一轮」：清掉本轮记忆，已保留的仍然不进候选。
    func replayRound() {
        startScope(activeScope)
    }

    // MARK: - 相似、模糊与视频

    /// 相似组或模糊组：按给定顺序看，看完直接回到清理页。
    func startCustomGroup(_ ids: [String], scope: ReviewScope) {
        guard access.canRead else { return }
        let available = ids.filter { allVisibleIDs.contains($0) && !keptIDs.contains($0) }
        guard !available.isEmpty else {
            notice = "这些照片都已经留下了"
            return
        }
        showsDeleteConfirm = false
        showsAlbumSheet = false
        showsVideoPlayer = false
        activeScope = scope
        resumable = nil
        clearPersistedSession()
        clearImageCache()
        pool = ReviewPool()
        pool.apply(kept: keptIDs)
        customRoundIDs = available
        pendingIDs = []
        screen = .reviewing
        showsReview = true
        _ = pool.drawExactGroup(available)
        showCurrent()
    }

    /// 相似组列表点一组：先收起列表，等 sheet 真正关掉再推进回顾页。
    func startSimilarGroup(_ group: SimilarGroup) {
        pendingCustomReview = (scope: .similar, ids: group.ids)
        showsSimilarGroups = false
    }

    /// 重复组列表点一组：先收起列表，等 sheet 真正关掉再推进回顾页。
    func startDuplicateGroup(_ group: SimilarGroup) {
        pendingCustomReview = (scope: .duplicates, ids: group.ids)
        showsDuplicateGroups = false
    }

    func activatePendingCustomReview() {
        guard let pending = pendingCustomReview else { return }
        pendingCustomReview = nil
        startCustomGroup(pending.ids, scope: pending.scope)
    }

    func presentSimilarGroups() async {
        await prepareInsights()
        await insightsTask?.value
        guard insights != nil else {
            if insightError == nil { notice = "分析没完成，再试一次" }
            return
        }
        showsSimilarGroups = true
    }

    func presentDuplicateGroups() async {
        await prepareInsights()
        await insightsTask?.value
        guard insights != nil else {
            if insightError == nil { notice = "分析没完成，再试一次" }
            return
        }
        showsDuplicateGroups = true
    }

    // MARK: - 相册

    func presentAlbums() {
        albumError = nil
        showsAlbums = true
        Task { await reloadAlbums() }
    }

    func reloadAlbums() async {
        isLoadingAlbums = true
        defer { isLoadingAlbums = false }
        albumSummaries = await albums.albums()
    }

    func startAlbumReview(_ album: AlbumSummary) async {
        let ids = await albums.photoIDs(in: album.localIdentifier)
        guard !ids.isEmpty else {
            albumError = "这个相册里没有可回顾的照片"
            return
        }
        albumError = nil
        pendingCustomReview = (scope: .album(title: album.title), ids: ids)
        showsAlbums = false
    }

    func deleteEmptyAlbum(_ album: AlbumSummary) async {
        guard deletingAlbumID == nil else { return }
        deletingAlbumID = album.localIdentifier
        albumError = nil
        defer { deletingAlbumID = nil }
        do {
            try await albums.deleteEmpty(album.localIdentifier)
            await reloadAlbums()
        } catch {
            albumError = "没删掉：\(error.localizedDescription)"
        }
    }

    // MARK: - 截图找字

    func presentTextSearch() {
        showsTextSearch = true
        loadScreenshotTextsIfNeeded()
    }

    func indexScreenshotText() {
        loadScreenshotTextsIfNeeded()
        guard !isIndexingScreenshotText, access.canRead else { return }
        let pending = orderedScreenshotIDs.filter { screenshotTexts[$0] == nil }
        guard !pending.isEmpty else { return }
        screenshotTextError = nil
        isIndexingScreenshotText = true
        screenshotTextProgress = 0
        textIndexTask = Task { [weak self] in
            let batch = await ScreenshotOCR.recognize(ids: pending) { [weak self] value in
                self?.screenshotTextProgress = value
            }
            guard let self else { return }
            if !batch.texts.isEmpty {
                self.screenshotTexts.merge(batch.texts) { _, new in new }
                self.store.saveScreenshotTexts(batch.texts)
                self.refreshScreenshotTextCount()
            }
            self.isIndexingScreenshotText = false
            self.screenshotTextProgress = nil
            if let error = batch.errorMessage {
                self.screenshotTextError = error
            } else if batch.failedCount > 0 && batch.texts.isEmpty {
                self.screenshotTextError = "这 \(batch.failedCount) 张截图没读出文字，可以再试一次"
            }
            self.textIndexTask = nil
        }
    }

    func screenshotTextHits(for query: String) async -> [ScreenshotTextHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        let ids = orderedScreenshotIDs
        let texts = screenshotTexts
        let dates = createdAtByID
        return await Task.detached(priority: .userInitiated) {
            var hits: [ScreenshotTextHit] = []
            for id in ids {
                guard let text = texts[id], !text.isEmpty,
                      text.localizedCaseInsensitiveContains(needle) else { continue }
                hits.append(
                    ScreenshotTextHit(
                        assetID: id,
                        snippet: Self.snippet(text, needle: needle),
                        date: dates[id]
                    )
                )
                if hits.count >= 200 { break }
            }
            return hits
        }.value
    }

    private func loadScreenshotTextsIfNeeded() {
        guard !didLoadScreenshotTexts else { return }
        didLoadScreenshotTexts = true
        screenshotTexts = store.screenshotTexts()
        refreshScreenshotTextCount()
    }

    private func refreshScreenshotTextCount() {
        indexedScreenshotCount = orderedScreenshotIDs.reduce(0) {
            $0 + (screenshotTexts[$1] == nil ? 0 : 1)
        }
    }

    nonisolated private static func snippet(_ text: String, needle: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        let ns = flat as NSString
        let range = ns.range(of: needle, options: [.caseInsensitive])
        guard range.location != NSNotFound else { return String(flat.prefix(90)) }
        let start = max(0, range.location - 18)
        let end = min(ns.length, range.location + range.length + 42)
        let head = start > 0 ? "…" : ""
        let tail = end < ns.length ? "…" : ""
        return head + ns.substring(with: NSRange(location: start, length: end - start)) + tail
    }

    // MARK: - 年度报告

    private func invalidateYearReportCache() {
        yearReportCache.removeAll()
        yearReportRevision &+= 1
    }

    func yearReport(for year: Int) -> YearReport {
        _ = yearReportRevision
        if let cached = yearReportCache[year] { return cached }
        let report = makeYearReport(for: year)
        yearReportCache[year] = report
        return report
    }

    private func makeYearReport(for year: Int) -> YearReport {
        let calendar = LibraryGrouping.calendar
        var latestInYear: [String: DecisionEntry] = [:]
        var activeDays: Set<Date> = []

        for entry in decisionEntries {
            guard let date = entry.assetDate ?? createdAtByID[entry.assetID],
                  calendar.component(.year, from: date) == year else { continue }
            latestInYear[entry.assetID] = entry
            activeDays.insert(calendar.startOfDay(for: entry.date))
        }

        let mosaic = keptIDs.compactMap { id -> (String, Date)? in
            guard let date = createdAtByID[id],
                  calendar.component(.year, from: date) == year else { return nil }
            return (id, lastDecidedAt[id] ?? .distantPast)
        }
        .sorted { $0.1 > $1.1 }
        .prefix(6)
        .map(\.0)

        return YearReport(
            year: year,
            heroID: heroByYear[year],
            photoCount: photoYearCounts[year] ?? 0,
            videoCount: videoYearCounts[year] ?? 0,
            screenshotCount: screenshotYearCounts[year] ?? 0,
            monthCounts: photoYearMonthCounts[year] ?? Array(repeating: 0, count: 12),
            reviewedCount: latestInYear.count,
            keptCount: latestInYear.values.reduce(0) { $0 + ($1.action == .keep ? 1 : 0) },
            releasedCount: latestInYear.values.reduce(0) { $0 + ($1.action == .release ? 1 : 0) },
            activeDays: activeDays.count,
            keptMosaicIDs: Array(mosaic)
        )
    }

    /// 第一次打开「清理」页时自动跑一次端侧检测；完成过之后改为手动点击「重新检测」。
    func autoAnalyzeInsightsIfNeeded() {
        guard access.canRead, !photoCandidates.isEmpty else { return }
        loadPersistedInsightsIfNeeded()
        guard insights == nil, !isAnalyzingInsights else { return }
        guard !UserDefaults.standard.bool(forKey: Self.insightsCompletedOnceKey) else { return }
        Task { await prepareInsights() }
    }

    /// 手动触发重新检测。
    func reanalyzeInsights() {
        guard access.canRead else { return }
        Task { await prepareInsights(force: true) }
    }

    func prepareInsights(force: Bool = false) async {
        if !force {
            loadPersistedInsightsIfNeeded()
            guard insights == nil, !isAnalyzingInsights else { return }
        } else {
            insightsTask?.cancel()
            insightsTask = nil
        }
        guard !photoCandidates.isEmpty else {
            insightError = "图库里没有可分析的照片"
            return
        }
        insightError = nil
        insightProgress = 0
        isAnalyzingInsights = true
        insightsGeneration += 1
        let generation = insightsGeneration
        let candidates = photoCandidates
        insightsTask = Task { [weak self] in
            let result = await MediaAnalyzer.analyze(candidates: candidates) { progress in
                guard let self, self.insightsGeneration == generation else { return }
                self.insightProgress = progress
            }
            guard let self, !Task.isCancelled, self.insightsGeneration == generation else { return }
            let pruned = result.pruned(visibleIDs: self.allVisibleIDs)
            self.insights = pruned
            self.insightsStore.save(pruned)
            UserDefaults.standard.set(true, forKey: Self.insightsCompletedOnceKey)
            self.isAnalyzingInsights = false
            self.insightProgress = nil
            self.insightsTask = nil
        }
    }

    private func loadPersistedInsightsIfNeeded() {
        guard !didLoadPersistedInsights else { return }
        didLoadPersistedInsights = true
        guard insights == nil, let saved = insightsStore.load() else { return }
        let pruned = saved.pruned(visibleIDs: allVisibleIDs)
        insights = pruned
        if pruned != saved {
            insightsStore.save(pruned)
        }
    }

    /// 图库增删照片后保留已有检测结果，只剔除已删除的条目，不再强制重新全量检测。
    private func syncInsightsWithLibrary() {
        loadPersistedInsightsIfNeeded()
        guard let current = insights else { return }
        let pruned = current.pruned(visibleIDs: allVisibleIDs)
        if pruned != current {
            insights = pruned
            insightsStore.save(pruned)
        }
    }

    private func finishCustomRound() {
        images.cancel(activeRequest)
        cancelNeighbors()
        activeRequest = nil
        clearImageCache()
        pool = ReviewPool()
        pool.apply(kept: keptIDs)
        customRoundIDs = []
        pendingIDs = []
        showsDeleteConfirm = false
        showsAlbumSheet = false
        showsVideoPlayer = false
        videoPlayerID = nil
        clearPersistedSession()
        resumable = nil
        activeScope = .photos
        currentID = nil
        currentImage = nil
        currentDate = nil
        isCurrentPending = false
        cloudProgress = nil
        screen = .ready
        showsReview = false
    }

    func openVideoPlayer() {
        guard let id = currentID, videoIDSet.contains(id) else { return }
        videoPlayerID = id
        showsVideoPlayer = true
    }

    func closeVideoPlayer() {
        showsVideoPlayer = false
        videoPlayerID = nil
    }

    func playerItem(for id: String) async -> AVPlayerItem? {
        await library.playerItem(for: id)
    }

    // MARK: - 回到那天

    func openDayMemory(for id: String) {
        if let idx = dayIndexByPhotoID[id], photoDays.indices.contains(idx) {
            dayFocus = photoDays[idx]
            showsDayMemory = true
            return
        }
        guard let day = photoDays.first(where: { $0.ids.contains(id) }) else {
            notice = "这一天没有可看的照片"
            return
        }
        dayFocus = day
        showsDayMemory = true
    }

    func canStepDay(by delta: Int) -> Bool {
        guard let index = dayFocusIndex else { return false }
        return photoDays.indices.contains(index + delta)
    }

    func stepDay(by delta: Int) {
        guard let index = dayFocusIndex else { return }
        let next = index + delta
        guard photoDays.indices.contains(next) else { return }
        dayFocus = photoDays[next]
    }

    func closeDayMemory() {
        showsDayMemory = false
        dayFocus = nil
    }

    private var dayFocusIndex: Int? {
        guard let focus = dayFocus else { return nil }
        if let idx = dayIndexByKey[focus.key], photoDays.indices.contains(idx) {
            return idx
        }
        return photoDays.firstIndex { $0.date <= focus.date }
            ?? (photoDays.isEmpty ? nil : 0)
    }

    private func resume(_ snapshot: ReviewSessionSnapshot) {
        activeScope = snapshot.scope
        customRoundIDs = snapshot.scope.isCustomRound ? snapshot.group : []
        pool = ReviewPool()
        pool.apply(kept: keptIDs)
        pool.restore(
            group: snapshot.group,
            cursor: snapshot.cursor,
            pending: Set(snapshot.pending),
            kept: keptIDs
        )
        pendingIDs = Array(pool.pendingDelete)
        resumable = nil
        screen = .reviewing
        showCurrent()
    }

    // MARK: - 组内翻页

    private func drawNextGroup() {
        if activeScope.isCustomRound {
            finishCustomRound()
            return
        }
        pool.apply(kept: keptIDs)
        images.cancel(activeRequest)
        cancelNeighbors()
        activeRequest = nil
        clearImageCache()
        pendingIDs = []
        resumable = nil
        let drawn = pool.drawGroup(
            from: scopeIDs(for: activeScope),
            size: groupSize,
            excluding: cooledIDs
        )
        guard drawn > 0 else {
            screen = .empty
            currentID = nil
            currentImage = nil
            currentDate = nil
            isCurrentPending = false
            cloudProgress = nil
            showsDeleteConfirm = false
            clearPersistedSession()
            return
        }
        screen = .reviewing
        showCurrent()
    }

    private func showCurrent() {
        guard let id = pool.currentID else { finishGroup(); return }
        if pool.kept.contains(id) {
            apply(pool.passKeptCurrent())
            return
        }
        guard allVisibleIDs.contains(id) else {
            apply(pool.skipMissingCurrent())
            return
        }
        if pool.markAppearedCurrent() {
            noteDecision(id, action: .seen, source: .review, scope: activeScope)
        }
        currentID = id
        currentDate = createdAtByID[id]
        isCurrentPending = pool.isPendingDelete(id)
        notice = nil
        cloudProgress = nil
        loadImage(for: id)
        prefetchNeighbors()
        persistSession()
    }

    private func loadImage(for id: String) {
        images.cancel(activeRequest)
        activeRequest = nil
        imageLoadGeneration += 1
        let generation = imageLoadGeneration
        if let cached = image(for: id) {
            currentImage = cached
            return
        }
        currentImage = nil
        activeRequest = images.request(localIdentifier: id, targetSize: targetSize) { [weak self] event in
            guard let self, self.imageLoadGeneration == generation, self.currentID == id else { return }
            switch event {
            case .progress(let value):
                self.cloudProgress = value
            case .image(let image, let degraded):
                self.cloudProgress = nil
                self.currentImage = image
                if !degraded { self.storeCachedImage(image, for: id) }
            case .failed:
                self.cloudProgress = nil
                self.notice = "这张打不开"
            case .missing:
                self.apply(self.pool.skipMissingCurrent())
            }
        }
    }

    private var secondNextPhotoID: String? {
        let next = pool.index + 2
        guard pool.group.indices.contains(next) else { return nil }
        return pool.group[next]
    }

    private func prefetchNeighbors() {
        let desired = [nextPhotoID, secondNextPhotoID, previousPhotoID].compactMap { $0 }
        let desiredSet = Set(desired)
        // 保留仍在预取窗口内的进行中请求，避免连续翻页时重复取消再重取。
        for (id, requestID) in neighborRequests where !desiredSet.contains(id) {
            images.cancel(requestID)
            neighborRequests.removeValue(forKey: id)
        }
        for id in desired where self.image(for: id) == nil && neighborRequests[id] == nil {
            let request = images.request(localIdentifier: id, targetSize: targetSize) { [weak self] event in
                guard let self else { return }
                switch event {
                case .image(let image, let degraded):
                    guard !degraded else { return }
                    self.neighborRequests.removeValue(forKey: id)
                    self.storeCachedImage(image, for: id)
                case .failed, .missing:
                    self.neighborRequests.removeValue(forKey: id)
                case .progress:
                    break
                }
            }
            if let request { neighborRequests[id] = request }
        }
    }

    private func storeCachedImage(_ image: UIImage, for id: String) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cachedImages.setObject(image, forKey: id as NSString, cost: cost)
    }

    private func cancelNeighbors() {
        neighborRequests.values.forEach { images.cancel($0) }
        neighborRequests.removeAll()
    }

    private func clearImageCache() {
        cachedImages.removeAllObjects()
    }

    private func apply(_ move: PoolMove) {
        switch move {
        case .moved: showCurrent()
        case .groupEnd: finishGroup()
        case .blocked: break
        }
    }

    /// 本组走完：有待删就弹确认单，没有就直接抽下一组。
    private func finishGroup() {
        images.cancel(activeRequest)
        cancelNeighbors()
        activeRequest = nil
        persistSession(immediately: true)
        guard !pool.pendingDelete.isEmpty else {
            drawNextGroup()
            return
        }
        let ordered = pool.group.filter { pool.pendingDelete.contains($0) }
        let orderedSet = Set(ordered)
        let extras = pool.pendingDelete.filter { !orderedSet.contains($0) }
        pendingIDs = ordered + extras
        showsDeleteConfirm = true
    }

    // MARK: - 手势和按钮

    func swipeLeft() { apply(pool.swipeLeft()) }

    func swipeRight() { apply(pool.swipeRight()) }

    /// 上滑：标为待删并进入下一张。触感由手势越过阈值时给出，这里不再重复。
    func swipeUp() {
        apply(pool.swipeUp())
    }

    /// 底部垃圾桶：先播和上滑一样的飞出，再标待删。点按钮没有拖动阈值，触感在这里补一次。
    func markPendingFromButton() {
        feedback(.pending)
        swipeUp()
    }

    /// 待删状态下点「取消删除」，不翻页。
    func cancelPendingDelete() {
        guard let id = currentID, isCurrentPending else { return }
        feedback(.pending)
        pool.cancelPendingDelete(of: id)
        isCurrentPending = false
        persistSession()
    }

    /// 下滑或点「留下」：保存成功才翻页。
    func keepCurrent() async {
        guard let id = currentID else { return }
        let now = Date.now
        let decisionID = UUID()
        let assetDate = createdAtByID[id]
        do {
            try store.keepAndRecordDecision(
                id,
                decisionID: decisionID,
                source: .review,
                scope: activeScope,
                at: now,
                assetDate: assetDate
            )
        } catch {
            notice = "没保存上，这张还留着"
            return
        }
        markKept(id, at: now, scheduleSync: false)
        applyDecisionInMemory(
            id: decisionID,
            assetID: id,
            action: .keep,
            source: .review,
            scope: activeScope,
            date: now,
            assetDate: assetDate
        )
        recomputeWeekly()
        scheduleCloudSync()
        feedback(.keep)
        apply(pool.didKeepCurrent())
    }

    // MARK: - 确认删除

    func confirmDelete(selectedIDs: [String]? = nil) async {
        feedback(.delete)
        showsDeleteConfirm = false
        if let selectedIDs {
            let selectedSet = Set(selectedIDs)
            let excluded = pool.pendingDelete.subtracting(selectedSet)
            if !excluded.isEmpty {
                pool.excludeFromPendingDelete(excluded)
                pendingIDs = pendingIDs.filter { selectedSet.contains($0) }
                persistSession(immediately: true)
            }
        }
        let ids = Array(pool.pendingDelete)
        guard !ids.isEmpty else {
            pendingIDs = []
            drawNextGroup()
            return
        }
        await cacheCloudIdentifiers(for: ids)
        do {
            try await library.delete(assetIDs: ids)
        } catch {
            // 用户在系统弹窗里点了取消，待删标记还在，确认单重新打开。
            if Self.userCancelled(error) {
                showsDeleteConfirm = true
                return
            }
            notice = "删除没成功：\(error.localizedDescription)"
            pool.didCancelDeleteGroup()
            drawNextGroup()
            return
        }
        let now = Date.now
        var entries: [DecisionEntry] = []
        entries.reserveCapacity(ids.count)
        var unkeptAny = false
        for id in ids {
            let entry = DecisionEntry(
                assetID: id,
                action: .release,
                source: .review,
                scopeKey: activeScope.key,
                date: now,
                assetDate: createdAtByID[id]
            )
            entries.append(entry)
            if keptIDs.contains(id) {
                syncState.recordUnkept(localID: id, cloudID: nil, at: now)
                unkeptAny = true
            }
        }
        do {
            try store.recordDecisions(entries)
        } catch {
            if notice == nil { notice = "这次操作没写进本机记录" }
        }
        for entry in entries {
            applyDecisionInMemory(
                id: entry.id,
                assetID: entry.assetID,
                action: entry.action,
                source: entry.source,
                scope: activeScope,
                date: entry.date,
                assetDate: entry.assetDate
            )
        }
        recomputeWeekly()
        scheduleCloudSync()
        if unkeptAny { syncStateStore.save(syncState) }
        _ = pool.didConfirmDelete()
        pendingIDs = []
        await refreshLibraryIndex()
        drawNextGroup()
    }

    /// 确认单上的取消是整组一起取消。
    func cancelDeleteGroup() {
        showsDeleteConfirm = false
        pool.didCancelDeleteGroup()
        pendingIDs = []
        drawNextGroup()
    }

    // MARK: - 相册

    func openAlbumSheet() {
        guard currentID != nil else { return }
        notice = nil
        showsAlbumSheet = true
        Task { await loadAlbumRows() }
    }

    private func loadAlbumRows() async {
        guard let id = currentID else { return }
        albumRowsRevision += 1
        let revision = albumRowsRevision
        async let rowsTask = albums.albums()
        async let heldTask = albums.albumIDs(containing: id)
        let (rows, held) = await (rowsTask, heldTask)
        guard revision == albumRowsRevision, currentID == id else { return }
        albumRows = rows
        albumsHoldingCurrent = held
    }

    /// 加入相册不改变状态，也不自动翻页。
    func addToAlbum(_ album: AlbumSummary) async {
        guard let id = currentID else { return }
        do { try await albums.add(id, to: album.localIdentifier) }
        catch {
            notice = "加入相册失败：\(error.localizedDescription)"
            return
        }
        albumRowsRevision += 1
        albumsHoldingCurrent.insert(album.localIdentifier)
        if let row = albumRows.firstIndex(where: { $0.localIdentifier == album.localIdentifier }) {
            albumRows[row] = AlbumSummary(
                localIdentifier: album.localIdentifier,
                title: album.title,
                assetCount: album.assetCount + 1,
                coverAssetID: album.coverAssetID ?? id
            )
        }
    }

    func createAlbum(named title: String) async {
        guard let id = currentID else { return }
        do {
            let created = try await albums.create(title: title, adding: id)
            // 之前打开面板时的加载可能还没回来，改完后让它作废，避免把新相册状态冲掉。
            albumRowsRevision += 1
            albumsHoldingCurrent.insert(created)
            albumRows = await albums.albums()
            notice = nil
        } catch {
            notice = "新建相册失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 取图尺寸

    /// 要图尺寸只跟可用区域走，不跟卡片走：卡片随照片比例变，跟它走每张都要重取一次。
    /// 小幅旋转或分屏变化不超过 12% 时不重取。
    func updateAreaSize(_ area: CGSize, scale: CGFloat) {
        let box = CGSize(width: (area.width - 32) * scale, height: area.height * 0.62 * scale)
        guard box.width > 40, box.height > 40 else { return }
        let widthDelta = abs(box.width - targetSize.width) / max(targetSize.width, 1)
        let heightDelta = abs(box.height - targetSize.height) / max(targetSize.height, 1)
        guard widthDelta > 0.12 || heightDelta > 0.12 else { return }
        targetSize = box
        cancelNeighbors()
        clearImageCache()
        if let id = currentID {
            loadImage(for: id)
            prefetchNeighbors()
        }
    }

    private func feedback(_ kind: Feedback) {
        switch kind {
        case .keep: notificationFeedback.notificationOccurred(.success)
        case .pending: selectionFeedback.selectionChanged()
        case .delete: notificationFeedback.notificationOccurred(.warning)
        }
    }

    private enum Feedback {
        case keep
        case pending
        case delete
    }

    // MARK: - iCloud 同步

    private func handleExternalICloudChange() {
        guard iCloudSyncEnabled, started, access.canRead, screen != .loading else { return }
        scheduleCloudSync(delay: .milliseconds(600))
    }

    private func scheduleCloudSync(delay: Duration = .seconds(2.5)) {
        cloudSyncRevision += 1
        hasPendingCloudChanges = true
        guard iCloudSyncEnabled else { return }
        if cloudSyncRunning {
            cloudSyncQueued = true
            return
        }
        cloudSyncDebounceTask?.cancel()
        cloudSyncDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            await self.syncWithICloud(manual: false)
        }
    }

    private func cacheCloudIdentifiers(for localIDs: [String]) async {
        let missing = localIDs.filter { !$0.isEmpty && syncState.knownCloudIDs[$0] == nil }
        guard !missing.isEmpty else { return }
        let resolved = await library.cloudIdentifiers(for: missing)
        guard !resolved.isEmpty else { return }
        syncState.mergeKnownCloudIDs(resolved)
        syncStateStore.save(syncState)
    }

    private func syncWithICloud(manual: Bool) async {
        guard iCloudSyncEnabled else {
            iCloudSyncStatus = .disabled
            return
        }
        if cloudSyncRunning {
            cloudSyncQueued = true
            return
        }
        cloudSyncDebounceTask?.cancel()
        cloudSyncDebounceTask = nil
        cloudSyncRunning = true
        cloudSyncQueued = false
        lastSyncAttemptAt = .now
        let startRevision = cloudSyncRevision
        iCloudSyncStatus = .syncing

        let localPayload = await buildLocalSyncPayload()
        let outcome = await syncClient.sync(localPayload: localPayload, manual: manual)

        switch outcome {
        case .synced(let merged, _, let syncedAt):
            await applyMergedPayload(merged, syncedAt: syncedAt)
            if cloudSyncRevision == startRevision {
                hasPendingCloudChanges = false
            }
            lastICloudSyncAt = syncedAt
            iCloudSyncStatus = iCloudSyncEnabled ? .synced(syncedAt) : .disabled
        case .unavailable(let message):
            iCloudSyncStatus = iCloudSyncEnabled ? .unavailable(message) : .disabled
        case .failed(let message):
            iCloudSyncStatus = iCloudSyncEnabled ? .failed(message) : .disabled
            if manual { notice = message }
        }

        cloudSyncRunning = false
        if iCloudSyncEnabled && (cloudSyncQueued || cloudSyncRevision != startRevision) {
            cloudSyncQueued = false
            await syncWithICloud(manual: false)
        }
    }

    private func buildLocalSyncPayload() async -> CloudProgressPayload {
        let currentSession: ReviewSessionSnapshot?
        if screen == .reviewing, !pool.group.isEmpty {
            currentSession = ReviewSessionSnapshot(
                scope: activeScope,
                group: pool.group,
                cursor: pool.index,
                pending: Array(pool.pendingDelete),
                groupSize: groupSize,
                updatedAt: .now
            )
        } else {
            currentSession = store.loadSession()
        }

        var localIDsToResolve: Set<String> = []
        for record in keptRecords where allVisibleIDs.contains(record.localIdentifier) && syncState.knownCloudIDs[record.localIdentifier] == nil {
            localIDsToResolve.insert(record.localIdentifier)
        }
        for entry in decisionEntries where allVisibleIDs.contains(entry.assetID) && syncState.knownCloudIDs[entry.assetID] == nil {
            localIDsToResolve.insert(entry.assetID)
        }
        if let currentSession {
            for id in currentSession.group + currentSession.pending where allVisibleIDs.contains(id) && syncState.knownCloudIDs[id] == nil {
                localIDsToResolve.insert(id)
            }
        }
        for tombstone in syncState.unkeptTombstones where tombstone.cloudID == nil && allVisibleIDs.contains(tombstone.localID) {
            localIDsToResolve.insert(tombstone.localID)
        }

        if !localIDsToResolve.isEmpty {
            let resolved = await library.cloudIdentifiers(for: Array(localIDsToResolve))
            if !resolved.isEmpty {
                syncState.mergeKnownCloudIDs(resolved)
                syncStateStore.save(syncState)
            }
        }

        var keptStates: [SyncedKeptState] = []
        keptStates.reserveCapacity(keptRecords.count + syncState.remoteUnmatchedKept.count + syncState.unkeptTombstones.count)
        for record in keptRecords {
            keptStates.append(
                SyncedKeptState(
                    localID: record.localIdentifier,
                    cloudID: syncState.knownCloudIDs[record.localIdentifier],
                    isKept: true,
                    updatedAt: record.keptAt
                )
            )
        }
        keptStates.append(contentsOf: syncState.remoteUnmatchedKept)
        keptStates.append(contentsOf: syncState.unkeptTombstones)

        let decisions: [SyncedDecision] = decisionEntries.map { entry in
            let cloudID: String?
            if entry.assetID.hasPrefix("cloud:") {
                cloudID = String(entry.assetID.dropFirst("cloud:".count))
            } else {
                cloudID = syncState.knownCloudIDs[entry.assetID]
            }
            return SyncedDecision(
                id: entry.id,
                localID: entry.assetID.hasPrefix("cloud:") ? "" : entry.assetID,
                cloudID: cloudID,
                actionRaw: entry.action.rawValue,
                sourceRaw: entry.source.rawValue,
                scopeKey: CloudProgressMerger.sanitizeScopeKey(entry.scopeKey),
                date: entry.date,
                assetDate: entry.assetDate
            )
        }

        let syncedSession: SyncedSession? = currentSession.map { snapshot in
            SyncedSession(
                scopeKey: CloudProgressMerger.sanitizeScopeKey(snapshot.scope.key),
                group: snapshot.group.map { SyncedAssetRef(localID: $0, cloudID: syncState.knownCloudIDs[$0]) },
                cursor: snapshot.cursor,
                pending: snapshot.pending.map { SyncedAssetRef(localID: $0, cloudID: syncState.knownCloudIDs[$0]) },
                groupSize: snapshot.groupSize,
                updatedAt: snapshot.updatedAt
            )
        }

        let preferences: SyncedPreferences?
        if let updatedAt = syncState.preferencesUpdatedAt {
            preferences = SyncedPreferences(
                groupSize: groupSize,
                cooldownMonths: cooldownMonths,
                updatedAt: updatedAt
            )
        } else if groupSize != Self.defaultGroupSize || cooldownMonths != Self.defaultCooldownMonths {
            preferences = SyncedPreferences(
                groupSize: groupSize,
                cooldownMonths: cooldownMonths,
                updatedAt: .distantPast
            )
        } else {
            preferences = nil
        }

        return CloudProgressPayload(
            updatedAt: .now,
            keptStates: keptStates,
            decisions: decisions,
            session: syncedSession,
            sessionClearedAt: syncState.sessionClearedAt,
            preferences: preferences
        )
    }

    private func applyMergedPayload(_ merged: CloudProgressPayload, syncedAt: Date) async {
        var cloudIDsToResolve: Set<String> = []
        for state in merged.keptStates {
            if !allVisibleIDs.contains(state.localID), let cid = state.cloudID, !cid.isEmpty {
                cloudIDsToResolve.insert(cid)
            }
        }
        for decision in merged.decisions {
            if !allVisibleIDs.contains(decision.localID), let cid = decision.cloudID, !cid.isEmpty {
                cloudIDsToResolve.insert(cid)
            }
        }
        if let session = merged.session {
            for ref in session.group + session.pending {
                if !allVisibleIDs.contains(ref.localID), let cid = ref.cloudID, !cid.isEmpty {
                    cloudIDsToResolve.insert(cid)
                }
            }
        }

        let cloudToLocal = await library.localIdentifiers(for: Array(cloudIDsToResolve))
        if !cloudToLocal.isEmpty {
            var reverse: [String: String] = [:]
            reverse.reserveCapacity(cloudToLocal.count)
            for (cid, lid) in cloudToLocal { reverse[lid] = cid }
            syncState.mergeKnownCloudIDs(reverse)
        }

        func resolveVisibleLocalID(localID: String, cloudID: String?) -> String? {
            if !localID.isEmpty, allVisibleIDs.contains(localID) { return localID }
            if let cloudID, let mapped = cloudToLocal[cloudID], allVisibleIDs.contains(mapped) {
                return mapped
            }
            return nil
        }

        var upsertKept: [KeptRecord] = []
        var removeKeptIDs: Set<String> = []
        var nextUnmatchedKept: [SyncedKeptState] = []
        var nextTombstones: [SyncedKeptState] = []

        for state in merged.keptStates {
            let resolvedLocal = resolveVisibleLocalID(localID: state.localID, cloudID: state.cloudID)
            if state.isKept {
                if let lid = resolvedLocal {
                    upsertKept.append(KeptRecord(localIdentifier: lid, keptAt: state.updatedAt))
                } else {
                    nextUnmatchedKept.append(state)
                }
            } else {
                nextTombstones.append(state)
                if let lid = resolvedLocal, keptIDs.contains(lid) {
                    removeKeptIDs.insert(lid)
                } else if !state.localID.isEmpty, keptIDs.contains(state.localID) {
                    removeKeptIDs.insert(state.localID)
                }
            }
        }

        let existingDecisionIDs = Set(decisionEntries.map(\.id))
        var insertDecisions: [DecisionEntry] = []
        var remapDecisionAssetIDs: [String: String] = [:]

        for decision in merged.decisions {
            guard let action = DecisionAction(rawValue: decision.actionRaw),
                  let source = DecisionSource(rawValue: decision.sourceRaw)
            else { continue }

            let resolvedLocal = resolveVisibleLocalID(localID: decision.localID, cloudID: decision.cloudID)
            if let cid = decision.cloudID, !cid.isEmpty, let lid = resolvedLocal {
                remapDecisionAssetIDs["cloud:\(cid)"] = lid
            }
            if existingDecisionIDs.contains(decision.id) { continue }

            let effectiveAssetID: String
            if let lid = resolvedLocal {
                effectiveAssetID = lid
            } else if let cid = decision.cloudID, !cid.isEmpty {
                effectiveAssetID = "cloud:\(cid)"
            } else if !decision.localID.isEmpty {
                effectiveAssetID = decision.localID
            } else {
                continue
            }

            insertDecisions.append(
                DecisionEntry(
                    id: decision.id,
                    assetID: effectiveAssetID,
                    action: action,
                    source: source,
                    scopeKey: decision.scopeKey,
                    date: decision.date,
                    assetDate: decision.assetDate
                )
            )
        }

        let storeChanged = (try? store.applySyncedData(
            upsertKept: upsertKept,
            removeKeptIDs: removeKeptIDs,
            insertDecisions: insertDecisions,
            remapDecisionAssetIDs: remapDecisionAssetIDs
        )) ?? false

        syncState.remoteUnmatchedKept = nextUnmatchedKept
        syncState.unkeptTombstones = nextTombstones
        syncState.sessionClearedAt = merged.sessionClearedAt
        syncState.lastSyncedAt = syncedAt

        if let prefs = merged.preferences {
            let localPrefDate = syncState.preferencesUpdatedAt ?? .distantPast
            if prefs.updatedAt > localPrefDate {
                if Self.groupSizeOptions.contains(prefs.groupSize) {
                    groupSize = prefs.groupSize
                    UserDefaults.standard.set(prefs.groupSize, forKey: Self.groupSizeKey)
                }
                if Self.cooldownOptions.contains(prefs.cooldownMonths) {
                    cooldownMonths = prefs.cooldownMonths
                    UserDefaults.standard.set(prefs.cooldownMonths, forKey: Self.cooldownKey)
                }
                syncState.preferencesUpdatedAt = prefs.updatedAt
            }
        }

        syncStateStore.save(syncState)

        if storeChanged {
            reloadStoreState()
        }

        if screen != .reviewing {
            applyMergedSessionIfNewer(
                merged.session,
                clearedAt: merged.sessionClearedAt,
                resolveVisible: resolveVisibleLocalID
            )
        }
    }

    private func applyMergedSessionIfNewer(
        _ remoteSession: SyncedSession?,
        clearedAt: Date?,
        resolveVisible: (String, String?) -> String?
    ) {
        let localSaved = store.loadSession()
        let localUpdatedAt = localSaved?.updatedAt ?? .distantPast

        if let remoteSession,
           let scope = ReviewScope(key: remoteSession.scopeKey),
           remoteSession.updatedAt > localUpdatedAt {
            var resolvedGroup: [String] = []
            resolvedGroup.reserveCapacity(remoteSession.group.count)
            var adjustedCursor = 0
            let clampedCursor = min(max(remoteSession.cursor, 0), remoteSession.group.count)
            for (index, ref) in remoteSession.group.enumerated() {
                if let lid = resolveVisible(ref.localID, ref.cloudID) {
                    resolvedGroup.append(lid)
                    if index < clampedCursor { adjustedCursor += 1 }
                }
            }
            guard !resolvedGroup.isEmpty else { return }
            let resolvedPending = remoteSession.pending.compactMap { resolveVisible($0.localID, $0.cloudID) }
            let snapshot = ReviewSessionSnapshot(
                scope: scope,
                group: resolvedGroup,
                cursor: min(adjustedCursor, resolvedGroup.count),
                pending: resolvedPending,
                groupSize: remoteSession.groupSize,
                updatedAt: remoteSession.updatedAt
            )
            store.saveSession(snapshot)
            loadResumableSession()
        } else if let clearedAt, let localSaved, clearedAt >= localSaved.updatedAt {
            store.clearSession()
            resumable = nil
        }
    }

    /// 跨设备照片通过 iCloud 照片下载到本机后，把之前暂存的远端已保留记录自动还原到本机列表。
    private func promoteUnmatchedRemoteKeptIfAvailable() async {
        guard !syncState.remoteUnmatchedKept.isEmpty else { return }
        let cloudIDs = syncState.remoteUnmatchedKept.compactMap(\.cloudID)
        let cloudToLocal = await library.localIdentifiers(for: cloudIDs)

        var promoted: [KeptRecord] = []
        var remaining: [SyncedKeptState] = []
        var remapDecisionAssetIDs: [String: String] = [:]

        for state in syncState.remoteUnmatchedKept {
            let localID: String?
            if !state.localID.isEmpty, allVisibleIDs.contains(state.localID) {
                localID = state.localID
            } else if let cid = state.cloudID, let mapped = cloudToLocal[cid], allVisibleIDs.contains(mapped) {
                localID = mapped
            } else {
                localID = nil
            }

            if let localID {
                promoted.append(KeptRecord(localIdentifier: localID, keptAt: state.updatedAt))
                if let cid = state.cloudID, !cid.isEmpty {
                    syncState.knownCloudIDs[localID] = cid
                    remapDecisionAssetIDs["cloud:\(cid)"] = localID
                }
            } else {
                remaining.append(state)
            }
        }

        guard !promoted.isEmpty else { return }
        syncState.remoteUnmatchedKept = remaining
        syncStateStore.save(syncState)
        if (try? store.applySyncedData(
            upsertKept: promoted,
            removeKeptIDs: [],
            insertDecisions: [],
            remapDecisionAssetIDs: remapDecisionAssetIDs
        )) == true {
            reloadStoreState()
        }
    }
}
