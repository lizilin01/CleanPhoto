//
//  WidgetTheme.swift
//  整理照片
//
//  复刻主 App 的石墨主题（PsTheme.swift）。widget 是独立 target，
//  文件夹同步组共享源文件要配成员例外，抄最小的一份更省事。
//

import SwiftUI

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

extension Color {
    /// 一份布局、两套色值：外观切换只换颜色，不换结构。
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

enum PsColor {
    static let page = Color(light: 0xF2F2F0, dark: 0x0E0E0F)
    static let text = Color(light: 0x1C1C1E, dark: 0xF2F2F2)
    static let sub = Color(light: 0x6C6C70, dark: 0xA1A1A6)
}

enum PsDate {
    // zh_CN 会在数字和汉字之间插空格，日期用 en_US_POSIX 保持「2024年3月2日」。
    private nonisolated static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()

    /// 「2024年3月2日」，与主 App 同款。
    nonisolated static func day(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }
}
