//
//  PhotoSortApp.swift
//  整理照片
//
//  iPhone 竖屏，iOS 27 系统液态玻璃。无后端、无账号、照片只在本机处理。
//

import SwiftUI
import WidgetKit

@main
struct PhotoSortApp: App {
    private let model: ReviewModel?

    init() {
        model = ReviewModel.bootstrap()
    }

    var body: some Scene {
        WindowGroup("整理照片") {
            if let model {
                RootView(model: model)
            } else {
                StorageUnavailableView()
            }
        }
    }
}

struct RootView: View {
    @Bindable var model: ReviewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            Group {
                switch model.screen {
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(PsColor.page)
                case .permission:
                    PermissionView(
                        access: model.access,
                        onRequest: { Task { await model.requestAccess() } }
                    )
                case .ready, .empty, .reviewing:
                    LibraryShellView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationDestination(isPresented: $model.showsReview) {
                if model.screen == .empty {
                    EmptyStateView(model: model)
                } else {
                    ReviewView(model: model)
                }
            }
            .navigationDestination(item: $model.lookPhotoID) { id in
                PhotoLookView(model: model, id: id, date: model.createdAt(for: id))
            }
        }
        .task {
            await model.start()
        }
        .onOpenURL { url in
            // 小组件深链：photosort://look?id=<localIdentifier>
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  components.scheme == "photosort", components.host == "look",
                  let id = components.queryItems?.first(where: { $0.name == "id" })?.value,
                  !id.isEmpty
            else { return }
            model.openFromWidget(id)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                model.saveSessionOnBackground()
                model.flushSyncOnBackground()
            } else {
                // 打开 App 就换一张：让小组件重排时间线、重新随机。
                WidgetCenter.shared.reloadAllTimelines()
                model.syncOnForeground()
            }
        }
    }
}

private struct StorageUnavailableView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(PsColor.sub)
            Text("本机存储打不开")
                .font(PsFont.emptyTitle())
                .foregroundStyle(PsColor.text)
            Text("保留记录写不进本机数据库。重启 App 试试；如果一直这样，需要重装 App（照片本身不受影响）。")
                .font(.system(size: 17))
                .foregroundStyle(PsColor.sub)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PsColor.page)
    }
}
