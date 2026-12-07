//
//  OfflineMapView.swift
//  LumiMap
//
//  离线地图管理界面
//  职责：按城市下载/删除离线底图，查看下载进度与占用空间
//

import SwiftUI

struct OfflineMapView: View {
    @StateObject private var service = OfflineMapService()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if service.isRefreshing && !service.isReady {
                    ProgressView("正在读取离线地图列表…")
                } else {
                    offlineList
                }
            }
            .navigationTitle("离线地图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("提示", isPresented: Binding(
                get: { service.errorMessage != nil },
                set: { if !$0 { service.errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(service.errorMessage ?? "")
            }
            .task {
                service.prepareIfNeeded()
            }
        }
    }

    // MARK: - 列表

    private var offlineList: some View {
        List {
            infoSection

            if !service.downloading.isEmpty {
                Section("下载中") {
                    ForEach(service.downloading) { item in
                        downloadingRow(item)
                    }
                }
            }

            ForEach(service.regions) { region in
                if region.isProvince {
                    Section(region.name) {
                        ForEach(region.children) { city in
                            regionRow(city)
                        }
                    }
                } else {
                    Section {
                        regionRow(region)
                    }
                }
            }
        }
        .refreshable {
            service.refresh()
        }
    }

    /// 顶部说明与空间占用
    private var infoSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("离线底图只保存地图影像，照片与足迹始终在本机。", systemImage: "hand.raised.shield.fill")
                Label("已下载 \(service.downloadedCount) 个区域，占用 \(ByteCountFormatter.string(fromByteCount: service.downloadedSize, countStyle: .file))", systemImage: "internaldrive")
                Text("省份请展开后下载具体城市；全国概要适合看整体，明细请下城市包。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(.vertical, 4)
        } header: {
            Text("说明")
        }
    }

    /// 单个城市/区域行
    @ViewBuilder
    private func regionRow(_ region: OfflineMapService.OfflineRegion) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(region.name)
                    .font(.body)
                HStack(spacing: 8) {
                    Text(region.formattedSize)
                    if !region.statusText.isEmpty {
                        Text(region.statusText)
                            .foregroundStyle(region.status == .outdated ? .orange : .secondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if region.status == .updated {
                Button("删除") { service.delete(region) }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
            } else {
                Button(region.status == .outdated ? "更新" : "下载") {
                    service.download(region)
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
                .disabled(service.downloading.contains { $0.id == region.id })
            }
        }
        .padding(.vertical, 2)
    }

    /// 下载中行：进度条 + 取消
    private func downloadingRow(_ item: OfflineMapService.DownloadInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.name)
                Spacer()
                Button("取消") { cancel(item) }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
            }
            if let progress = item.progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
        }
        .padding(.vertical, 4)
    }

    /// 构造一个最小区域用于取消下载（服务层按 id 反查 SDK 的 QOfflineItem）
    private func cancel(_ item: OfflineMapService.DownloadInfo) {
        let region = OfflineMapService.OfflineRegion(
            id: item.id,
            name: item.name,
            pinyin: "",
            sizeBytes: 0,
            status: .none,
            isProvince: false,
            children: []
        )
        service.cancelDownload(region)
    }
}

#Preview {
    OfflineMapView()
}
