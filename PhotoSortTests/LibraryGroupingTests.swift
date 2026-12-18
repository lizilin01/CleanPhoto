import Foundation
import Testing
@testable import PhotoSort

@Suite("LibraryGrouping 与图库索引")
struct LibraryGroupingTests {
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    @Test("dayKeyString 补零")
    func dayKey() {
        #expect(LibraryGrouping.dayKeyString(year: 2026, month: 3, day: 5) == "2026-03-05")
        #expect(LibraryGrouping.dayKeyString(year: 2026, month: 12, day: 31) == "2026-12-31")
    }

    @Test("时间轴按出现顺序分组，无日期归入 unknown")
    func timelineAndUnknown() {
        let now = date(2026, 12, 17)
        let stamps = [
            PhotoStamp(id: "a", createdAt: date(2026, 10, 1)),
            PhotoStamp(id: "b", createdAt: date(2026, 9, 1)),
            PhotoStamp(id: "c", createdAt: date(2026, 10, 2)),
            PhotoStamp(id: "u", createdAt: nil)
        ]
        let g = LibraryGrouping.groups(stamps, now: now)
        #expect(g.timeline.map(\.id) == ["2026-10", "2026-9", "unknown"])
        #expect(g.timeline[0].ids == ["a", "c"])
        #expect(g.timeline[2].title == "日期不详")
        #expect(g.timeline[1].title == "2026年9月")
        #expect(g.days.map(\.key) == ["2026-10-01", "2026-09-01", "2026-10-02"])
    }

    @Test("往年今日只收更早年份同月同日")
    func memories() {
        let now = date(2026, 12, 17)
        let stamps = [
            PhotoStamp(id: "thisYear", createdAt: date(2026, 12, 17)),
            PhotoStamp(id: "y2024", createdAt: date(2024, 12, 17)),
            PhotoStamp(id: "y2020", createdAt: date(2020, 12, 17, 23)),
            PhotoStamp(id: "otherDay", createdAt: date(2024, 12, 16))
        ]
        let g = LibraryGrouping.groups(stamps, now: now)
        #expect(g.memories.map(\.year) == [2024, 2020])
        #expect(g.memories[0].ids == ["y2024"])
        #expect(g.memories[1].ids == ["y2020"])
    }

    @Test("ReviewLibraryIndex 区分照片/截图/视频/实况，并统计年月与年度")
    func libraryIndex() {
        let now = date(2026, 12, 17)
        let stamps = [
            PhotoStamp(id: "photo1", createdAt: date(2026, 3, 5), isLivePhoto: true),
            PhotoStamp(id: "shot1", createdAt: date(2026, 3, 6), isScreenshot: true),
            PhotoStamp(id: "video1", createdAt: date(2025, 1, 1), isVideo: true, duration: 12.5),
            PhotoStamp(id: "oldMem", createdAt: date(2024, 12, 17)),
            PhotoStamp(id: "unknown", createdAt: nil)
        ]
        let idx = ReviewLibraryIndex.make(from: stamps, now: now)
        #expect(idx.photoScopeIDs == ["photo1", "oldMem", "unknown"])
        #expect(idx.orderedScreenshotIDs == ["shot1"])
        #expect(idx.videoIDs == ["video1"])
        #expect(idx.videoIDSet == ["video1"])
        #expect(idx.livePhotoIDSet == ["photo1"])
        #expect(idx.allVisibleIDs == Set(["photo1", "shot1", "video1", "oldMem", "unknown"]))
        #expect(idx.videoDurations["video1"] == 12.5)
        #expect(idx.createdAtByID["unknown"] == nil)
        // 截图计入 photoYearCounts 与 screenshotYearCounts，不进 photoCandidates
        #expect(idx.photoYearCounts[2026] == 2)
        #expect(idx.screenshotYearCounts[2026] == 1)
        #expect(idx.videoYearCounts[2025] == 1)
        #expect(idx.photoCandidates.map(\.id) == ["photo1", "oldMem", "unknown"])
        #expect(idx.photoYearMonthCounts[2026] == [0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        #expect(idx.heroByYear[2026] == "photo1")
        #expect(idx.heroByYear[2025] == "video1")
        #expect(idx.memories.map(\.year) == [2024])
        #expect(idx.memories[0].ids == ["oldMem"])
        #expect(idx.unknownDateTimeline?.ids == ["unknown"])
        #expect(idx.timelineMonths.map(\.id) == ["2026-3", "2024-12"])
        #expect(idx.monthKeyByPhotoID["oldMem"] == "2024-12")
        #expect(idx.monthKeyByPhotoID["unknown"] == "unknown")
        #expect(idx.dayIndexByKey["2026-03-05"] != nil)
        #expect(idx.dayIndexByPhotoID["photo1"] == idx.dayIndexByKey["2026-03-05"])
        #expect(idx.homeHeroID == "oldMem")
    }

    @Test("空图库索引安全")
    func emptyIndex() {
        let idx = ReviewLibraryIndex.make(from: [])
        #expect(idx.visibleIDs.isEmpty)
        #expect(idx.homeHeroID == nil)
        #expect(idx.memories.isEmpty)
        #expect(idx.timeline.isEmpty)
        #expect(idx.timelineMonths.isEmpty)
        #expect(idx.unknownDateTimeline == nil)
    }
}
