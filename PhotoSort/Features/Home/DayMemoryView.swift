//
//  DayMemoryView.swift
//  整理照片
//
//  「回到那天」：一天里的大图和胶片条。可以留下或删除，左右换一天。
//

import SwiftUI
import UIKit

struct DayMemoryView: View {
    @Bindable var model: ReviewModel

    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String?
    @State private var image: UIImage?
    @State private var busy = false
    @State private var confirmingDelete = false
    @State private var errorText: String?

    private var ids: [String] { model.dayFocusIDs }

    private var selectedIsKept: Bool {
        selectedID.map { model.isKept($0) } ?? false
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 6)
                .padding(.horizontal, 16)

            photoArea
                .padding(.horizontal, 16)
                .padding(.top, 12)

            if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(PsColor.redText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
            }

            if !ids.isEmpty {
                filmstrip
                    .padding(.top, 12)

                actions
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
            } else {
                Spacer(minLength: 12)
            }
        }
        .background {
            AtmosphereBackground(image: image)
        }
        .statusBarHidden()
        .confirmationDialog("删除这张照片？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                Task { await deleteSelected() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("照片会进入「最近删除」，约 30 天内可在「照片」App 找回")
        }
        .task(id: selectedID) {
            await loadSelected()
        }
        .onAppear {
            if selectedID == nil { selectedID = ids.first }
        }
        .onChange(of: model.dayFocus?.key) { _, _ in
            errorText = nil
            image = nil
            selectedID = ids.first
        }
        .onChange(of: model.dayFocusIDs) { _, newIDs in
            if let selectedID, newIDs.contains(selectedID) { return }
            self.selectedID = newIDs.first
        }
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 2) {
                dayStepButton("chevron.left", delta: 1, label: "前一天")

                VStack(spacing: 1) {
                    Text(model.dayFocus.map { PsDate.day($0.date) } ?? " ")
                        .font(PsFont.date())
                        .foregroundStyle(PsColor.text)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(PsColor.sub)
                        .lineLimit(1)
                }
                .frame(minWidth: 132)
                .padding(.horizontal, 6)

                dayStepButton("chevron.right", delta: -1, label: "后一天")
            }
            .padding(.horizontal, 6)
            .frame(height: 50)
            .glassEffect(.regular, in: .capsule)

            HStack(spacing: 0) {
                PsGlassIconButton(systemName: "xmark", iconSize: 16, label: "关闭") {
                    dismiss()
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var subtitle: String {
        guard let date = model.dayFocus?.date else { return "" }
        return "\(PsDate.weekday(date)) · \(ids.count) 张"
    }

    private func dayStepButton(_ symbol: String, delta: Int, label: String) -> some View {
        Button {
            errorText = nil
            model.stepDay(by: delta)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PsColor.text)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canStepDay(by: delta))
        .opacity(model.canStepDay(by: delta) ? 1 : PsControl.disabledOpacity)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var photoArea: some View {
        if ids.isEmpty {
            VStack(spacing: 12) {
                Circle()
                    .fill(PsColor.fill)
                    .frame(width: 84, height: 84)
                    .overlay {
                        Image(systemName: "calendar")
                            .font(.system(size: 28, weight: .regular))
                            .foregroundStyle(PsColor.sub)
                    }
                Text("这一天没有照片了")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(PsColor.text)
                Text("左右换一天，看看别的日子。")
                    .font(.system(size: 15))
                    .foregroundStyle(PsColor.sub)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: PsRadius.photo, style: .continuous)
                    .fill(PsColor.fill.opacity(0.5))
                ProgressView()
                    .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var filmstrip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(ids, id: \.self) { id in
                        Button {
                            selectedID = id
                            errorText = nil
                        } label: {
                            PhotoThumbnail(localIdentifier: id, side: 58, cornerRadius: PsRadius.gridThumb)
                                .overlay {
                                    if selectedID == id {
                                        RoundedRectangle(cornerRadius: PsRadius.gridThumb, style: .continuous)
                                            .strokeBorder(PsColor.text, lineWidth: 2)
                                    }
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    if model.isKept(id) {
                                        Circle()
                                            .fill(PsColor.green)
                                            .frame(width: 16, height: 16)
                                            .overlay {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundStyle(.white)
                                            }
                                            .padding(3)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .id(id)
                        .accessibilityLabel(model.isKept(id) ? "已留下的照片" : "照片")
                        .accessibilityAddTraits(selectedID == id ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
            .onChange(of: selectedID) { _, next in
                guard let next else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    reader.scrollTo(next, anchor: .center)
                }
            }
        }
        .frame(height: 58)
    }

    private var actions: some View {
        GlassEffectContainer(spacing: 16) {
            HStack(spacing: 16) {
                Button {
                    confirmingDelete = true
                } label: {
                    PsActionLabel(symbol: "trash", title: "删除")
                }
                .psButton(.release)
                .disabled(busy || selectedID == nil)
                .accessibilityLabel("删除")

                if selectedIsKept {
                    PsActionLabel(symbol: "checkmark", title: "已留下")
                        .foregroundStyle(PsColor.greenText)
                        .glassEffect(.regular, in: .capsule)
                        .accessibilityLabel("已留下")
                } else {
                    Button {
                        Task { await keepSelected() }
                    } label: {
                        PsActionLabel(symbol: "checkmark", title: "留下")
                    }
                    .psButton(.keep)
                    .disabled(busy || selectedID == nil)
                    .accessibilityLabel("留下")
                }
            }
        }
    }

    private func loadSelected() async {
        guard let id = selectedID else {
            image = nil
            return
        }
        image = nil
        let loaded = await ImageLoader.shared.image(
            localIdentifier: id,
            targetSize: CGSize(width: 1600, height: 1600)
        )
        guard selectedID == id else { return }
        image = loaded
    }

    private func keepSelected() async {
        guard let id = selectedID else { return }
        busy = true
        defer { busy = false }
        if await model.keepLookPhoto(id) {
            errorText = nil
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            errorText = "没保存上，这张还留着"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func deleteSelected() async {
        guard let id = selectedID else { return }
        let index = ids.firstIndex(of: id) ?? 0
        busy = true
        defer { busy = false }
        if await model.deleteLookPhoto(id) {
            errorText = nil
            let remaining = model.dayFocusIDs
            selectedID = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)]
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if let notice = model.notice {
            errorText = notice
            model.notice = nil
        }
    }
}
