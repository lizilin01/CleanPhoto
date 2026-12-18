//
//  ReviewSettingsSheet.swift
//  整理照片
//
//  回顾设置：每组张数、放手后的冷却时间。
//

import SwiftUI

struct ReviewSettingsSheet: View {
    @Bindable var model: ReviewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClearICloud = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("回顾设置")
                            .font(PsFont.sheetTitle())
                            .foregroundStyle(PsColor.text)
                        Text("每组张数与冷却从下一组生效")
                            .font(.footnote)
                            .foregroundStyle(PsColor.sub)
                    }
                    Spacer()
                    PsGlassIconButton(systemName: "xmark", iconSize: 15, label: "关闭") {
                        dismiss()
                    }
                }

                groupSizeSection
                cooldownSection
                iCloudSyncSection

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PsColor.sub)
                        .padding(.top, 2)
                    Text(privacyNote)
                        .font(.footnote)
                        .foregroundStyle(PsColor.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PsColor.page)
        .psFloatingSheet([.height(640), .large])
        .confirmationDialog(
            "清除 iCloud 云端记录？",
            isPresented: $confirmClearICloud,
            titleVisibility: .visible
        ) {
            Button("清除云端记录", role: .destructive) {
                Task { await model.clearICloudProgress() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会删除 iCloud 里保存的整理进度并关闭同步。这台手机上的记录和相册照片都不会受影响。")
        }
    }

    private var groupSizeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("每组张数")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PsColor.text)

            Picker("每组张数", selection: groupSizeBinding) {
                ForEach(ReviewModel.groupSizeOptions, id: \.self) { size in
                    Text("\(size) 张").tag(size)
                }
            }
            .pickerStyle(.segmented)

            Text("一组看完会先确认待删照片，再继续下一组。")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
        }
    }

    private var cooldownSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("放手后的冷却")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PsColor.text)

            Picker("放手后的冷却", selection: cooldownBinding) {
                ForEach(ReviewModel.cooldownOptions, id: \.self) { months in
                    Text(cooldownLabel(months)).tag(months)
                }
            }
            .pickerStyle(.segmented)

            Text("刚放手的照片在冷却期内不会再被抽到。留下和正在看的照片本来就不会重复出现。")
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var iCloudSyncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: iCloudSyncBinding) {
                Text("iCloud 同步")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PsColor.text)
            }
            .tint(PsColor.accent)

            if model.iCloudSyncEnabled {
                HStack(spacing: 10) {
                    syncStatusIndicator
                    Text(syncStatusText)
                        .font(.footnote)
                        .foregroundStyle(syncStatusColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        model.syncWithICloudNow()
                    } label: {
                        Text(model.iCloudSyncStatus.isSyncing ? "同步中" : "立即同步")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                    }
                    .psButton(.secondary)
                    .disabled(model.iCloudSyncStatus.isSyncing || model.isClearingICloudData)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: PsRadius.field, style: .continuous)
                        .fill(PsColor.card)
                )
            }

            if model.iCloudSyncEnabled || model.lastICloudSyncAt != nil {
                Button {
                    confirmClearICloud = true
                } label: {
                    HStack(spacing: 6) {
                        if model.isClearingICloudData {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(model.isClearingICloudData ? "正在清除云端记录…" : "清除 iCloud 云端记录")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                }
                .psButton(.inlineDelete)
                .disabled(model.isClearingICloudData || model.iCloudSyncStatus.isSyncing)
            }

            if let notice = model.iCloudClearNotice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(PsColor.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(iCloudHelperText)
                .font(.footnote)
                .foregroundStyle(PsColor.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var iCloudHelperText: String {
        if model.iCloudSyncEnabled {
            return "换机或重装后，重新打开此开关即可接上整理进度；跨设备同步需开启系统「iCloud 照片」。"
        }
        return "开启后，把「看过 / 留下 / 放手」记录、当前进度和以上设置存到你的 iCloud。换机或重装后，再次打开此开关就能恢复进度。"
    }

    @ViewBuilder
    private var syncStatusIndicator: some View {
        switch model.iCloudSyncStatus {
        case .syncing:
            ProgressView()
                .controlSize(.small)
        case .synced:
            Image(systemName: "checkmark.icloud")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PsColor.greenText)
        case .unavailable:
            Image(systemName: "exclamationmark.icloud")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PsColor.sub)
        case .failed:
            Image(systemName: "icloud.slash")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PsColor.redText)
        case .idle, .disabled:
            Image(systemName: "icloud")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PsColor.sub)
        }
    }

    private var syncStatusText: String {
        switch model.iCloudSyncStatus {
        case .disabled:
            return "未开启"
        case .idle:
            return "等待同步"
        case .syncing:
            return "正在同步整理进度…"
        case .synced(let date):
            return "已同步 · \(Self.formatSyncTime(date))"
        case .unavailable(let message):
            return message
        case .failed(let message):
            return message
        }
    }

    private var syncStatusColor: Color {
        switch model.iCloudSyncStatus {
        case .failed:
            return PsColor.redText
        case .synced:
            return PsColor.text
        default:
            return PsColor.sub
        }
    }

    private var privacyNote: String {
        if model.iCloudSyncEnabled {
            return "只同步整理进度到你自己的 iCloud，照片、相册名和截图文字都不会上传。"
        }
        return "目前所有记录都只保存在这台设备上，照片不会上传。"
    }

    private var iCloudSyncBinding: Binding<Bool> {
        Binding(
            get: { model.iCloudSyncEnabled },
            set: { model.setICloudSyncEnabled($0) }
        )
    }

    private var groupSizeBinding: Binding<Int> {
        Binding(
            get: { model.groupSize },
            set: { model.setGroupSize($0) }
        )
    }

    private var cooldownBinding: Binding<Int> {
        Binding(
            get: { model.cooldownMonths },
            set: { model.setCooldownMonths($0) }
        )
    }

    private func cooldownLabel(_ months: Int) -> String {
        switch months {
        case 3: return "3 个月"
        case 6: return "6 个月"
        case 12: return "1 年"
        case 36: return "3 年"
        default: return "\(months) 个月"
        }
    }

    private static let syncTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let syncDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private static func formatSyncTime(_ date: Date) -> String {
        let elapsed = Date.now.timeIntervalSince(date)
        if elapsed < 60 { return "刚刚" }
        if Calendar.current.isDateInToday(date) {
            return "今天 \(syncTimeFormatter.string(from: date))"
        }
        return syncDateTimeFormatter.string(from: date)
    }
}
