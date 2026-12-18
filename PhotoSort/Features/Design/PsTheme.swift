//
//  PsTheme.swift
//  整理照片
//
//  设计规范：石墨中性色承托照片，照片本身是唯一的色彩来源。
//  系统蓝只标记标签选中和整理进度；绿 / 红只表达留下 / 删除。
//

import SwiftUI
import UIKit

extension Color {
    /// 一份布局、两套色值：外观切换只换颜色，不换结构。
    init(light: UInt32, dark: UInt32) {
        self.init(
            light: UIColor(hex: light),
            dark: UIColor(hex: dark)
        )
    }

    init(light: UIColor, dark: UIColor) {
        self = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

enum PsColor {
    static let page = Color(light: 0xF2F2F0, dark: 0x0E0E0F)
    static let text = Color(light: 0x1C1C1E, dark: 0xF2F2F2)
    static let sub = Color(light: 0x6C6C70, dark: 0xA1A1A6)
    static let card = Color(light: 0xFFFFFF, dark: 0x1C1C1E)
    /// 系统蓝只出现在标签选中和整理进度，其余控件保持石墨。
    static let accent = Color(light: 0x007AFF, dark: 0x0A84FF)
    /// 主按钮：浅色黑底白字，深色白底黑字。
    static let primaryFill = Color(light: 0x1C1C1E, dark: 0xF2F2F2)
    static let primaryLabel = Color(light: 0xF2F2F2, dark: 0x1C1C1E)
    /// 留下按钮底，浅色深色同一个绿。
    static let green = Color(light: 0x2F7A55, dark: 0x2F7A55)
    /// 绿色文字。深色要提亮，否则贴在深底上不够对比。
    static let greenText = Color(light: 0x2A6E4C, dark: 0x6CC496)
    /// 删除按钮底。
    static let red = Color(light: 0xD13B30, dark: 0xD13B30)
    /// 删除文字。深色提亮。
    static let redText = Color(light: 0xD13B30, dark: 0xFF6B60)
    static let fill = Color(
        light: UIColor(red: 60 / 255, green: 60 / 255, blue: 67 / 255, alpha: 0.10),
        dark: UIColor(white: 1, alpha: 0.16)
    )
    static let line = Color(
        light: UIColor(red: 60 / 255, green: 60 / 255, blue: 67 / 255, alpha: 0.14),
        dark: UIColor(white: 1, alpha: 0.12)
    )
}

enum PsFont {
    static func date() -> Font { .system(size: 15, weight: .semibold) }
    static func button() -> Font { .system(size: 17, weight: .semibold) }
    static func sheetTitle() -> Font { .system(size: 20, weight: .bold) }
    static func emptyTitle() -> Font { .system(size: 24, weight: .bold) }
    static func stat() -> Font { .system(size: 30, weight: .bold) }
}

enum PsRadius {
    static let photo: CGFloat = 28
    static let stat: CGFloat = 20
    static let deleteThumb: CGFloat = 14
    static let gridThumb: CGFloat = 12
    static let field: CGFloat = 16
}

enum PsControl {
    /// 页面级主操作。
    static let pageAction: CGFloat = 52
    /// 卡片里的紧凑操作、页头按钮。
    static let cardAction: CGFloat = 44
    /// 胶囊筛选、快捷入口。
    static let chip: CGFloat = 40
    /// 自定义按钮的禁用透明度。
    static let disabledOpacity: CGFloat = 0.4
}

/// 全 App 只有五种按钮角色：石墨主操作、玻璃次级操作、留下、放手、行内删除。
enum PsButtonKind {
    case primary
    case secondary
    case keep
    case release
    /// 行内删除用玻璃底红字，重量低于整块决定按钮。
    case inlineDelete
}

extension Button {
    @ViewBuilder
    func psButton(_ kind: PsButtonKind) -> some View {
        switch kind {
        case .primary:
            self
                .psGlassButtonStyle(prominent: true)
                .buttonBorderShape(.capsule)
                .tint(PsColor.primaryFill)
                .foregroundStyle(PsColor.primaryLabel)
        case .secondary:
            self
                .psGlassButtonStyle()
                .buttonBorderShape(.capsule)
                .tint(PsColor.text)
                .foregroundStyle(PsColor.text)
        case .keep:
            self
                .psGlassButtonStyle(prominent: true)
                .buttonBorderShape(.capsule)
                .tint(PsColor.green)
                .foregroundStyle(.white)
        case .release:
            self
                .psGlassButtonStyle(prominent: true)
                .buttonBorderShape(.capsule)
                .tint(PsColor.red)
                .foregroundStyle(.white)
        case .inlineDelete:
            self
                .psGlassButtonStyle()
                .buttonBorderShape(.capsule)
                .tint(PsColor.red)
                .foregroundStyle(PsColor.redText)
        }
    }
}

enum PsDate {
    // Formatter 创建很贵，列表里每行都建一个会拖慢滚动。这里只读，复用同一份。
    // zh_CN 会在数字和汉字之间插空格，日期用 en_US_POSIX 保持设计稿的「2024年3月2日」。
    private nonisolated static let dayFormatter = makeFormatter("yyyy年M月d日")
    private nonisolated static let dayTimeFormatter = makeFormatter("yyyy年M月d日 HH:mm")
    private nonisolated static let monthDayFormatter = makeFormatter("M月d日")
    private nonisolated static let weekdayFormatter = makeFormatter("EEEE", locale: "zh_CN")
    private nonisolated static let monthDayWeekdayFormatter = makeFormatter("M月d日 · EEE", locale: "zh_CN")

    private nonisolated static func makeFormatter(_ format: String, locale: String = "en_US_POSIX") -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = format
        return formatter
    }

    /// 「2024年3月2日」，月份和日期不补零。
    nonisolated static func day(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    /// 「2024年3月2日 14:25」。全屏详情用。
    nonisolated static func dayTime(_ date: Date) -> String {
        dayTimeFormatter.string(from: date)
    }

    /// 「3月2日」。往年今日的小节标题用。
    nonisolated static func monthDay(_ date: Date) -> String {
        monthDayFormatter.string(from: date)
    }

    /// 「星期日」。
    nonisolated static func weekday(_ date: Date) -> String {
        weekdayFormatter.string(from: date)
    }

    /// 「3月2日 · 周日」。首页副标题用。
    nonisolated static func monthDayWeekday(_ date: Date) -> String {
        monthDayWeekdayFormatter.string(from: date)
    }

    /// 视频时长「1:05」，超过一小时「65:05」。
    nonisolated static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// iOS 26+ 使用系统 GlassEffectContainer；iOS 17–25 直接渲染内容。
struct PsGlassContainer<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

extension View {
    /// iOS 26+ 使用系统液态玻璃按钮样式；iOS 17–25 回退到系统 bordered 按钮样式。
    @ViewBuilder
    func psGlassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }

    /// iOS 26+ 使用系统液态玻璃；iOS 17–25 回退到毛玻璃材质 + 细描边。
    @ViewBuilder
    func psGlassEffect<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(tint)
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                }
        }
    }

    /// 卡片用系统液态玻璃，不铺实色，底下的页面颜色才能透出来。
    func psGlassCard(_ radius: CGFloat = PsRadius.stat) -> some View {
        psGlassEffect(in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// 输入框统一用实色填充，和玻璃按钮拉开层级。
    func psFieldBackground() -> some View {
        background(PsColor.fill, in: RoundedRectangle(cornerRadius: PsRadius.field, style: .continuous))
    }

    /// 系统 Sheet 自己就是液态玻璃。不要再铺实色底，也不要清掉系统背景。
    func psFloatingSheet(_ detents: Set<PresentationDetent>) -> some View {
        presentationDetents(detents)
            .presentationDragIndicator(.visible)
    }
}

/// 把大图先缩成 64px 级小图并缓存，避免每帧在全屏高分辨率图上跑大半径高斯模糊。
private final class AtmosphereDownsampleCache {
    static let shared = AtmosphereDownsampleCache()
    private let cache = NSCache<NSNumber, UIImage>()

    private init() {
        cache.countLimit = 16
    }

    func smallImage(for source: UIImage) -> UIImage {
        let key = NSNumber(value: UInt(bitPattern: ObjectIdentifier(source)))
        if let hit = cache.object(forKey: key) { return hit }
        let maxDim: CGFloat = 64
        let size = source.size
        guard size.width > maxDim || size.height > maxDim, size.width > 0, size.height > 0 else {
            return source
        }
        let scale = maxDim / max(size.width, size.height)
        let target = CGSize(
            width: max(1, (size.width * scale).rounded()),
            height: max(1, (size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let downsampled = renderer.image { _ in
            source.draw(in: CGRect(origin: .zero, size: target))
        }
        cache.setObject(downsampled, forKey: key)
        return downsampled
    }
}

/// 主界面把当前照片模糊铺在石墨底上，给液态玻璃一点可折射的内容。
struct AtmosphereBackground: View {
    let image: UIImage?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            PsColor.page
            if let image {
                let small = AtmosphereDownsampleCache.shared.smallImage(for: image)
                Image(uiImage: small)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 36, opaque: true)
                    .opacity(colorScheme == .dark ? 0.32 : 0.22)
                    .ignoresSafeArea()
            }
        }
        .drawingGroup(opaque: true)
        .ignoresSafeArea()
    }
}

struct PsDecisionCapsule: View {
    let text: String
    let systemImage: String
    let tint: Color
    var height: CGFloat = 44

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: height >= 44 ? 15 : 13, weight: .semibold))
            Text(text)
                .font(.system(size: height >= 44 ? 16 : 14, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, height >= 44 ? 16 : 12)
        .frame(height: height)
        .psGlassEffect(in: Capsule(), tint: tint)
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

struct PsGlassIconButton: View {
    let systemName: String
    var side: CGFloat = 44
    var iconSize: CGFloat = 21
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(PsColor.text)
                .frame(width: side, height: side)
        }
        .psGlassButtonStyle()
        .buttonBorderShape(.circle)
        .tint(PsColor.text)
        .accessibilityLabel(label)
    }
}

/// 相册没有封面时的占位。
struct PsIconTile: View {
    let symbol: String
    var side: CGFloat = 50

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.38, weight: .medium))
            .foregroundStyle(PsColor.sub)
            .frame(width: side, height: side)
            .background(PsColor.fill, in: RoundedRectangle(cornerRadius: PsRadius.gridThumb, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// 部分照片访问提示。Tab 外壳和回顾页共用同一套文案和按钮。
struct PsPartialAccessBanner: View {
    let onOpenMore: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("当前只能访问部分照片")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onOpenMore()
            } label: {
                Text("选择更多照片")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PsColor.text)
                    .padding(.horizontal, 14)
                    .frame(height: PsControl.chip)
                    .contentShape(Capsule())
            }
            .psButton(.secondary)
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .psGlassEffect(in: Capsule())
    }
}

/// 未看完的一轮。首页和清理页共用。
struct PsResumeCard: View {
    let resume: ReviewResumeSummary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(PsColor.fill, lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: max(0.02, resume.fraction))
                        .stroke(PsColor.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(PsColor.text)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text("继续上次 · \(resume.scope.resumeTitle)")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PsColor.text)
                    Text("\(resume.done) / \(resume.total) 张")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(PsColor.sub)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PsColor.sub)
            }
            .padding(16)
            .psGlassCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("继续上次，\(resume.scope.title)，\(resume.done) / \(resume.total) 张")
    }
}

/// 决定按钮里的图标 + 文字，统一宽度和高度。
struct PsActionLabel: View {
    let symbol: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
            Text(title)
                .font(PsFont.button())
        }
        .frame(maxWidth: .infinity)
        .frame(height: PsControl.pageAction)
    }
}

/// 记录页和年度报告共用的数字卡。
struct PsStatCard: View {
    let title: String
    let value: Int
    let tint: Color

    var body: some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(PsFont.stat())
                .monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(title)
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 4)
        .psGlassCard()
        .accessibilityElement()
        .accessibilityLabel("\(title) \(value)")
    }
}
