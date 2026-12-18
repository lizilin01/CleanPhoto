//
//  PermissionView.swift
//  整理照片
//
//  首次打开说明用途。系统权限弹窗只由「允许访问照片」触发。
//

import SwiftUI
import UIKit

struct PermissionView: View {
    let access: LibraryAccess
    let onRequest: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            PermissionMark()

            Text("整理照片")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(PsColor.text)
                .padding(.top, 28)

            Text("随机看自己的照片，按选择删除或归入相册，只在本机处理")
                .font(.system(size: 17))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.top, 12)
                .padding(.horizontal, 8)

            Spacer(minLength: 28)

            Button(action: start) {
                Text(access == .denied ? "去设置" : "允许访问照片")
                    .font(PsFont.button())
                    .frame(maxWidth: .infinity)
                    .frame(height: PsControl.pageAction)
            }
            .psButton(.primary)

            if access == .denied {
                Text("可以在「设置」中允许访问照片。")
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
            }

            HStack(spacing: 6) {
                Image(systemName: "lock")
                    .font(.system(size: 12, weight: .semibold))
                Text("照片不会上传，可随时在「设置」中更改")
                    .font(.footnote)
            }
            .foregroundStyle(PsColor.sub)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PsColor.page)
    }

    private func start() {
        if access == .denied {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        } else {
            onRequest()
        }
    }
}

/// 叠放的卡片和绿色勾，对应图标里的图形，不读图库。
private struct PermissionMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(PsColor.green.opacity(0.14))
                .frame(width: 104, height: 128)
                .rotationEffect(.degrees(-12))
                .offset(x: -26, y: 12)

            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(PsColor.fill)
                .frame(width: 104, height: 128)
                .rotationEffect(.degrees(10))
                .offset(x: 28, y: 8)

            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(PsColor.card)
                .frame(width: 118, height: 146)
                .overlay {
                    ZStack {
                        Circle()
                            .fill(Color(light: 0xE4C4A0, dark: 0xC4A574))
                            .frame(width: 18, height: 18)
                            .offset(x: 26, y: -34)
                        PermissionMountain()
                            .fill(PsColor.green.opacity(0.55))
                            .frame(width: 78, height: 42)
                            .offset(y: 32)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(PsColor.line, lineWidth: 0.5)
                }

            Circle()
                .fill(PsColor.green)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
                .offset(x: 46, y: 52)
        }
        .frame(width: 200, height: 200)
        .accessibilityHidden(true)
    }
}

private struct PermissionMountain: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.28, y: rect.minY + rect.height * 0.35))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.46, y: rect.maxY * 0.72))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.68, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
