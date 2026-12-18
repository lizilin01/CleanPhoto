import Foundation
import Testing
@testable import PhotoSort

@Suite("ReviewScope 与摘要")
struct ReviewScopeTests {
    @Test("所有范围的 key 可以往返解析")
    func keyRoundTrip() {
        let scopes: [ReviewScope] = [
            .photos, .screenshots, .videos, .similar, .duplicates, .blurry,
            .album(title: "旅行 2024"), .album(title: ""), .month(year: 2026, month: 3)
        ]
        for scope in scopes {
            #expect(ReviewScope(key: scope.key) == scope, "\(scope.key)")
        }
    }

    @Test("非法 key 返回 nil")
    func invalidKeys() {
        #expect(ReviewScope(key: "nope") == nil)
        #expect(ReviewScope(key: "month:2026") == nil)
        #expect(ReviewScope(key: "month:abc-3") == nil)
        #expect(ReviewScope(key: "month:2026-3-1") == nil)
    }

    @Test("自定义轮判断与标题")
    func customRoundsAndTitles() {
        #expect(ReviewScope.photos.isCustomRound == false)
        #expect(ReviewScope.month(year: 2026, month: 1).isCustomRound == false)
        #expect(ReviewScope.similar.isCustomRound)
        #expect(ReviewScope.duplicates.isCustomRound)
        #expect(ReviewScope.blurry.isCustomRound)
        #expect(ReviewScope.album(title: "x").isCustomRound)
        #expect(ReviewScope.photos.title == "照片回顾")
        #expect(ReviewScope.screenshots.title == "截图清理")
        #expect(ReviewScope.videos.title == "视频回顾")
        #expect(ReviewScope.similar.title == "相似照片")
        #expect(ReviewScope.duplicates.title == "重复照片")
        #expect(ReviewScope.blurry.title == "可能模糊")
        #expect(ReviewScope.album(title: "家").title == "相册 · 家")
        #expect(ReviewScope.album(title: "").title == "相册回顾")
        #expect(ReviewScope.month(year: 2025, month: 7).title == "2025年7月")
        #expect(ReviewScope.album(title: "家").resumeTitle == "家")
        #expect(ReviewScope.album(title: "").resumeTitle == "相册")
        #expect(ReviewScope.blurry.resumeTitle == "模糊照片")
    }

    @Test("断点摘要进度与空周统计")
    func summaries() {
        let r = ReviewResumeSummary(scope: .photos, done: 3, total: 12)
        #expect(r.fraction == 0.25)
        #expect(ReviewResumeSummary(scope: .photos, done: 0, total: 0).fraction == 0)
        #expect(WeeklyReviewSummary(viewed: 0, kept: 0, released: 0).isEmpty)
        #expect(!WeeklyReviewSummary(viewed: 1, kept: 0, released: 0).isEmpty)
    }
}
