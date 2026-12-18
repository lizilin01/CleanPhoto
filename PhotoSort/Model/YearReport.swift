//
//  YearReport.swift
//  整理照片
//
//  年度报告：这一年入库了多少，回顾、留下、放手了多少。全部由本机记录算出。
//

import Foundation

struct YearReport: Equatable {
    var year: Int
    var heroID: String?
    var photoCount: Int
    var videoCount: Int
    var screenshotCount: Int
    /// 1 到 12 月各拍了多少张照片。
    var monthCounts: [Int]
    var reviewedCount: Int
    var keptCount: Int
    var releasedCount: Int
    var activeDays: Int
    var keptMosaicIDs: [String]

    var isEmpty: Bool {
        photoCount == 0 && videoCount == 0 && reviewedCount == 0
    }

    var busiestMonth: Int? {
        guard let maximum = monthCounts.max(), maximum > 0 else { return nil }
        return (monthCounts.firstIndex(of: maximum) ?? 0) + 1
    }

    var busiestMonthCount: Int {
        monthCounts.max() ?? 0
    }
}
