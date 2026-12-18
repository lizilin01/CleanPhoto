//
//  LibraryShellView.swift
//  整理照片
//
//  回顾、清理、记录三个入口用系统 TabView。iOS 27 会把标签栏画成底部的液态玻璃，
//  滚动时按系统默认收成小条。不要自己铺一层底，否则玻璃没有东西可折射。
//

import SwiftUI

struct LibraryShellView: View {
    @Bindable var model: ReviewModel

    var body: some View {
        tabContent
            // 选中项用强调色。只加在标签栏上，整理页的按钮各自有 tint。
            .tint(PsColor.accent)
            .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private var tabContent: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $model.selectedTab) {
                Tab("回顾", systemImage: "photo.on.rectangle", value: LibraryTab.review) {
                    tabRoot { HomeView(model: model) }
                }
                Tab("清理", systemImage: "trash", value: LibraryTab.clean) {
                    tabRoot { CleanupView(model: model) }
                }
                Tab("记录", systemImage: "chart.bar", value: LibraryTab.records) {
                    tabRoot { DoneListView(model: model) }
                }
            }
        } else {
            TabView(selection: $model.selectedTab) {
                tabRoot { HomeView(model: model) }
                    .tabItem { Label("回顾", systemImage: "photo.on.rectangle") }
                    .tag(LibraryTab.review)
                tabRoot { CleanupView(model: model) }
                    .tabItem { Label("清理", systemImage: "trash") }
                    .tag(LibraryTab.clean)
                tabRoot { DoneListView(model: model) }
                    .tabItem { Label("记录", systemImage: "chart.bar") }
                    .tag(LibraryTab.records)
            }
        }
    }

    private func tabRoot<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            if model.access == .limited {
                PsPartialAccessBanner {
                    model.openMorePhotos()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PsColor.page.ignoresSafeArea())
    }

}
