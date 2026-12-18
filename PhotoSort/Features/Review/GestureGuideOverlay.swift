//
//  GestureGuideOverlay.swift
//  整理照片
//
//  首次进入主界面盖一层四方向说明，点任意处关闭，之后不再出现。
//

import SwiftUI

struct GestureGuideOverlay: View {
    var onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                // 标题让开顶部日期胶囊，避免两行字叠在一起。
                Color.clear.frame(height: 52)
                VStack(spacing: 6) {
                    Text("四个方向，决定去留")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                    Text("也可以使用底部按钮完成同样的操作")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                }

                widePill(
                    title: "上滑 · 放手",
                    detail: "卡片向上飞出，出现「将放手」",
                    titleColor: Color(light: 0xFF8A82, dark: 0xFF8A82)
                )

                ZStack {
                    GuideArrows()
                    HStack {
                        sidePill("左滑", "下一张")
                        Spacer()
                        sidePill("右滑", "上一张")
                    }
                    .padding(.horizontal, 4)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 250)

                widePill(
                    title: "下滑 · 留下",
                    detail: "卡片向下收起，计入「已保留」",
                    titleColor: Color(light: 0x6CC496, dark: 0x6CC496)
                )

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("手势说明。上滑放手，下滑留下，左滑下一张，右滑上一张。点按关闭。")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onDismiss() }
    }

    private func widePill(title: String, detail: String, titleColor: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(titleColor)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.82))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sidePill(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            Text(detail)
                .font(.system(size: 13))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassEffect(.regular.tint(Color.black.opacity(0.35)), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct GuideArrows: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let color = GraphicsContext.Shading.color(.white)
            let ends = [
                CGPoint(x: center.x, y: 18),
                CGPoint(x: center.x, y: size.height - 18),
                CGPoint(x: 18, y: center.y),
                CGPoint(x: size.width - 18, y: center.y)
            ]
            for end in ends {
                var path = Path()
                path.move(to: center)
                path.addLine(to: end)
                context.stroke(path, with: color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                strokeHead(context: &context, from: center, to: end)
            }
            let circle = Path(ellipseIn: CGRect(x: center.x - 22, y: center.y - 22, width: 44, height: 44))
            context.fill(circle, with: .color(.white.opacity(0.18)))
            context.stroke(circle, with: color, lineWidth: 2.5)
        }
        .accessibilityHidden(true)
    }

    private func strokeHead(context: inout GraphicsContext, from: CGPoint, to: CGPoint) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let length: CGFloat = 11
        let spread: CGFloat = .pi / 6
        var path = Path()
        path.move(to: to)
        path.addLine(to: CGPoint(
            x: to.x - length * cos(angle - spread),
            y: to.y - length * sin(angle - spread)
        ))
        path.move(to: to)
        path.addLine(to: CGPoint(
            x: to.x - length * cos(angle + spread),
            y: to.y - length * sin(angle + spread)
        ))
        context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }
}
