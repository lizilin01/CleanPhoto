//
//  VideoPlayerSheet.swift
//  整理照片
//
//  回顾里点开视频。系统播放器，不改照片状态。
//

import AVKit
import SwiftUI

struct VideoPlayerSheet: View {
    @Bindable var model: ReviewModel
    let localIdentifier: String

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else if failed {
                VStack(spacing: 12) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 32, weight: .regular))
                        .foregroundStyle(.white.opacity(0.7))
                    Text("这个视频打不开")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("可能还在 iCloud 里，或已经不在图库中。")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                }
            } else {
                ProgressView()
                    .tint(.white)
            }

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.tint(.black.opacity(0.3)), in: .circle)
                    }
                    .accessibilityLabel("关闭视频")

                    Spacer()

                    if let date = model.createdAt(for: localIdentifier) {
                        Text(PsDate.day(date))
                            .font(PsFont.date())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .glassEffect(.regular.tint(.black.opacity(0.3)), in: .capsule)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)

                Spacer()
            }
        }
        .statusBarHidden()
        .task(id: localIdentifier) {
            guard let item = await model.playerItem(for: localIdentifier) else {
                failed = true
                return
            }
            let created = AVPlayer(playerItem: item)
            player = created
            created.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}
