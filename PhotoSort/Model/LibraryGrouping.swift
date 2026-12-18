//
//  LibraryGrouping.swift
//  整理照片
//
//  首页和时间轴用的纯分组。不碰 PhotoKit，日期在取到之后再算。
//

import Foundation

struct PhotoStamp: Sendable, Equatable {
    var id: String
    var createdAt: Date?
    var isScreenshot: Bool = false
    var isLivePhoto: Bool = false
    var isVideo: Bool = false
    var duration: TimeInterval?
    var burstIdentifier: String?
}

nonisolated struct MemoryYear: Identifiable, Equatable, Sendable {
    var year: Int
    var ids: [String]
    var id: Int { year }
}

nonisolated struct TimelineMonth: Identifiable, Equatable, Sendable {
    /// month 为 0 表示没有拍摄日期。
    var year: Int
    var month: Int
    var ids: [String]

    var id: String { month == 0 ? "unknown" : "\(year)-\(month)" }

    var title: String {
        month == 0 ? "日期不详" : "\(year)年\(month)月"
    }
}

nonisolated struct PhotoDay: Identifiable, Equatable, Sendable {
    /// "2026-10-18"，没有拍摄日期的照片不进按天分组。
    var key: String
    var date: Date
    var ids: [String]

    var id: String { key }
}

nonisolated struct LibraryGroupings: Sendable {
    var memories: [MemoryYear]
    var timeline: [TimelineMonth]
    var days: [PhotoDay]
}

nonisolated enum LibraryGrouping {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    static func dayKeyString(year: Int, month: Int, day: Int) -> String {
        let m = month < 10 ? "0\(month)" : "\(month)"
        let d = day < 10 ? "0\(day)" : "\(day)"
        return "\(year)-\(m)-\(d)"
    }

    /// 一次遍历同时得到往年今日、时间轴和按天分组。
    /// 使用整数键和原地追加，避免每张照片做 String(format:) 分配和数组 COW 拷贝。
    static func groups(
        _ stamps: [PhotoStamp],
        now: Date = .now,
        calendar: Calendar = calendar
    ) -> LibraryGroupings {
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let todayYear = today.year
        let todayMonth = today.month
        let todayDay = today.day

        var memoryBuckets: [Int: [String]] = [:]
        var timelineOrder: [Int] = []
        var timelineIndexByKey: [Int: Int] = [:]
        var timelineMonths: [TimelineMonth] = []
        var unknown: [String] = []
        var dayOrder: [Int] = []
        var dayIndexByKey: [Int: Int] = [:]
        var photoDays: [PhotoDay] = []

        for stamp in stamps {
            guard let date = stamp.createdAt else {
                unknown.append(stamp.id)
                continue
            }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            guard let year = parts.year, let month = parts.month, let day = parts.day else {
                unknown.append(stamp.id)
                continue
            }

            if let todayMonth, let todayDay, let todayYear,
               month == todayMonth, day == todayDay, year < todayYear {
                memoryBuckets[year, default: []].append(stamp.id)
            }

            let monthKey = year * 16 + month
            if let idx = timelineIndexByKey[monthKey] {
                timelineMonths[idx].ids.append(stamp.id)
            } else {
                timelineIndexByKey[monthKey] = timelineMonths.count
                timelineOrder.append(monthKey)
                timelineMonths.append(TimelineMonth(year: year, month: month, ids: [stamp.id]))
            }

            let dayIntKey = (year * 16 + month) * 32 + day
            if let idx = dayIndexByKey[dayIntKey] {
                photoDays[idx].ids.append(stamp.id)
            } else {
                dayIndexByKey[dayIntKey] = photoDays.count
                dayOrder.append(dayIntKey)
                let start = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? date
                photoDays.append(
                    PhotoDay(
                        key: dayKeyString(year: year, month: month, day: day),
                        date: start,
                        ids: [stamp.id]
                    )
                )
            }
        }

        if !unknown.isEmpty {
            timelineMonths.append(TimelineMonth(year: 0, month: 0, ids: unknown))
        }

        return LibraryGroupings(
            memories: memoryBuckets.keys.sorted(by: >).map {
                MemoryYear(year: $0, ids: memoryBuckets[$0] ?? [])
            },
            timeline: timelineMonths,
            days: photoDays
        )
    }
}
