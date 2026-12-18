//
//  ReviewJournal.swift
//  整理照片
//
//  所有入口共用的决策记忆：看过、留下、放手，以及可以断点续看的一组照片。
//

import Foundation
import SwiftData

nonisolated enum DecisionAction: String, Codable, Sendable {
    case seen
    case keep
    case release
}

nonisolated enum DecisionSource: String, Codable, Sendable {
    case review
    case cleanup
    case blindBox
    case look
}
@Model
final class DecisionRecord {
    @Attribute(.unique) var id: UUID
    var assetID: String
    var actionRaw: String
    var sourceRaw: String
    var scopeKey: String
    var decidedAt: Date
    /// 照片的拍摄时间。照片删除后仍能按年份统计。
    var assetDate: Date?

    init(
        id: UUID = UUID(),
        assetID: String,
        action: DecisionAction,
        source: DecisionSource,
        scopeKey: String,
        decidedAt: Date = .now,
        assetDate: Date? = nil
    ) {
        self.id = id
        self.assetID = assetID
        actionRaw = action.rawValue
        sourceRaw = source.rawValue
        self.scopeKey = scopeKey
        self.decidedAt = decidedAt
        self.assetDate = assetDate
    }

    var action: DecisionAction { DecisionAction(rawValue: actionRaw) ?? .seen }
    var source: DecisionSource { DecisionSource(rawValue: sourceRaw) ?? .review }
}

@Model
final class ReviewSessionRecord {
    @Attribute(.unique) var slot: String
    var scopeKey: String
    var groupIDs: [String]
    var cursor: Int
    var pendingIDs: [String]
    var groupSize: Int
    var updatedAt: Date

    init(
        scopeKey: String,
        groupIDs: [String],
        cursor: Int,
        pendingIDs: [String],
        groupSize: Int,
        updatedAt: Date = .now
    ) {
        slot = "active"
        self.scopeKey = scopeKey
        self.groupIDs = groupIDs
        self.cursor = cursor
        self.pendingIDs = pendingIDs
        self.groupSize = groupSize
        self.updatedAt = updatedAt
    }
}

nonisolated struct DecisionEntry: Equatable, Sendable {
    let id: UUID
    let assetID: String
    let action: DecisionAction
    let source: DecisionSource
    let scopeKey: String
    let date: Date
    let assetDate: Date?

    init(
        id: UUID = UUID(),
        assetID: String,
        action: DecisionAction,
        source: DecisionSource,
        scopeKey: String,
        date: Date,
        assetDate: Date?
    ) {
        self.id = id
        self.assetID = assetID
        self.action = action
        self.source = source
        self.scopeKey = scopeKey
        self.date = date
        self.assetDate = assetDate
    }
}

nonisolated enum ReviewScope: Hashable, Sendable {
    case photos
    case screenshots
    case videos
    case similar
    case duplicates
    case blurry
    case album(title: String)
    case month(year: Int, month: Int)

    var key: String {
        switch self {
        case .photos:
            return "photos"
        case .screenshots:
            return "screenshots"
        case .videos:
            return "videos"
        case .similar:
            return "similar"
        case .duplicates:
            return "duplicates"
        case .blurry:
            return "blurry"
        case .album(let title):
            return title.isEmpty ? "album" : "album:\(title)"
        case .month(let year, let month):
            return "month:\(year)-\(month)"
        }
    }

    init?(key: String) {
        switch key {
        case "photos": self = .photos
        case "screenshots": self = .screenshots
        case "videos": self = .videos
        case "similar": self = .similar
        case "duplicates": self = .duplicates
        case "blurry": self = .blurry
        case "album": self = .album(title: "")
        default:
            if key.hasPrefix("album:") {
                let title = String(key.dropFirst("album:".count))
                self = .album(title: title)
                return
            }
            guard key.hasPrefix("month:") else { return nil }
            let parts = key.dropFirst("month:".count).split(separator: "-")
            guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]) else { return nil }
            self = .month(year: year, month: month)
        }
    }

    /// 指定内容的回顾轮：看完就回到清理页，不再抽下一组。
    var isCustomRound: Bool {
        switch self {
        case .similar, .duplicates, .blurry, .album: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .photos:
            return "照片回顾"
        case .screenshots:
            return "截图清理"
        case .videos:
            return "视频回顾"
        case .similar:
            return "相似照片"
        case .duplicates:
            return "重复照片"
        case .blurry:
            return "可能模糊"
        case .album(let title):
            return title.isEmpty ? "相册回顾" : "相册 · \(title)"
        case .month(let year, let month):
            return "\(year)年\(month)月"
        }
    }

    var resumeTitle: String {
        switch self {
        case .photos:
            return "照片"
        case .screenshots:
            return "截图"
        case .videos:
            return "视频"
        case .similar:
            return "相似照片"
        case .duplicates:
            return "重复照片"
        case .blurry:
            return "模糊照片"
        case .album(let title):
            return title.isEmpty ? "相册" : title
        case .month(let year, let month):
            return "\(year)年\(month)月"
        }
    }
}

struct ReviewSessionSnapshot: Equatable, Sendable {
    var scope: ReviewScope
    var group: [String]
    var cursor: Int
    var pending: [String]
    var groupSize: Int
    var updatedAt: Date
}

struct ReviewResumeSummary: Equatable {
    var scope: ReviewScope
    var done: Int
    var total: Int

    var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(done) / Double(total)
    }
}

struct WeeklyReviewSummary: Equatable {
    var viewed: Int
    var kept: Int
    var released: Int

    var isEmpty: Bool { viewed == 0 && kept == 0 && released == 0 }
}
