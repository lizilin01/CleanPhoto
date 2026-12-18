//
//  ScreenshotTextIndex.swift
//  整理照片
//
//  截图里识别出来的文字存在本机，下次搜索不用重新跑。
//

import Foundation
import SwiftData

@Model
final class ScreenshotTextRecord {
    @Attribute(.unique) var assetID: String
    var text: String
    var indexedAt: Date

    init(assetID: String, text: String, indexedAt: Date = .now) {
        self.assetID = assetID
        self.text = text
        self.indexedAt = indexedAt
    }
}

nonisolated struct ScreenshotTextHit: Identifiable, Equatable, Sendable {
    var assetID: String
    var snippet: String
    var date: Date?

    var id: String { assetID }
}
