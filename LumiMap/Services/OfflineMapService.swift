//
//  OfflineMapService.swift
//  LumiMap
//
//  离线底图服务：封装腾讯地图 QOfflineMap 单例
//  职责：
//   1) 初始化离线数据（reloadItems）
//   2) 读取城市列表（全国概要 / 省份 / 城市）
//   3) 下载、取消、删除离线包
//   4) 状态与进度的 Swift 侧映射
//
//  注意：SDK 的 block 回调不在主线程，UI 状态更新统一切回主线程。
//

import Foundation
import QMapKit

@MainActor
final class OfflineMapService: ObservableObject {

    // MARK: - 对外模型

    /// 离线区域（省份本身不可下载，只作为分组容器）
    struct OfflineRegion: Identifiable, Hashable {
        let id: String
        let name: String
        let pinyin: String
        let sizeBytes: Int64
        let status: ItemStatus
        let isProvince: Bool
        let children: [OfflineRegion]

        var formattedSize: String {
            ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
        }

        var statusText: String {
            switch status {
            case .updated: return "已下载"
            case .outdated: return "有更新"
            case .none: return isProvince ? "" : "未下载"
            }
        }

        var isDownloadable: Bool { !isProvince }
    }

    /// 对应 QOfflineItemStatus（用 rawValue 映射，避免 OC 枚举导入 Swift 的命名差异）
    enum ItemStatus: Int {
        case none = 0
        case updated = 1
        case outdated = 2
    }

    /// 对应 QOfflineItemDownloadStatus
    enum DownloadStatus: Int {
        case none = 0
        case downloading = 1
        case completed = 2
        case failed = 3
    }

    /// 下载中的区域及其进度（0~1，未知进度为 nil）
    struct DownloadInfo: Identifiable {
        let id: String      // 与 OfflineRegion.id 一致（拼音|名称）
        let name: String
        let progress: Double?
    }

    // MARK: - 发布状态

    @Published private(set) var isReady = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var regions: [OfflineRegion] = []
    @Published private(set) var downloading: [DownloadInfo] = []
    @Published var errorMessage: String?

    /// 已下载区域的总占用
    var downloadedSize: Int64 {
        allRegions.filter { $0.status != .none && !$0.isProvince }
            .reduce(0) { $0 + $1.sizeBytes }
    }

    var downloadedCount: Int {
        allRegions.filter { $0.status != .none && !$0.isProvince }.count
    }

    private var allRegions: [OfflineRegion] {
        regions.flatMap { [$0] + $0.children }
    }

    // MARK: - 初始化

    /// 首次使用离线地图必须调用：重建离线地图数据，否则 items 可能为空
    func prepareIfNeeded() {
        guard !isReady else { return }
        isRefreshing = true
        QOfflineMap.sharedOfflineMap().reloadItems { [weak self] success in
            Task { @MainActor in
                guard let self else { return }
                self.isRefreshing = false
                if success {
                    self.isReady = true
                    self.refresh()
                } else {
                    self.errorMessage = "离线地图数据初始化失败，请检查网络后重试。"
                }
            }
        }
    }

    /// 重新读取 SDK 的城市列表与状态
    func refresh() {
        let rawItems = QOfflineMap.sharedOfflineMap().items
        var index: [String: QOfflineItem] = [:]

        regions = rawItems.compactMap { item in
            let key = Self.key(of: item)
            index[key] = item
            return Self.region(from: item, key: key, index: &index)
        }
        itemIndex = index
        syncDownloading()
    }

    // MARK: - 下载管理

    func download(_ region: OfflineRegion) {
        guard let item = itemIndex[region.id] else {
            errorMessage = "找不到「\(region.name)」的离线数据项，请稍后重试。"
            return
        }
        guard region.status != .updated else { return }

        if !downloading.contains(where: { $0.id == region.id }) {
            downloading.append(DownloadInfo(id: region.id, name: region.name, progress: nil))
        }

        QOfflineMap.sharedOfflineMap().downloadItem(item) { [weak self] _, status, info in
            guard let phase = DownloadStatus(rawValue: status.rawValue) else { return }
            Task { @MainActor in
                guard let self else { return }
                switch phase {
                case .downloading:
                    let progress = Self.progress(from: info)
                    self.updateProgress(id: region.id, name: region.name, progress: progress)
                case .completed:
                    self.removeDownloading(id: region.id)
                    self.refresh()
                case .failed:
                    self.removeDownloading(id: region.id)
                    self.errorMessage = "「\(region.name)」离线地图下载失败，请检查网络后重试。"
                case .none:
                    break
                }
            }
        }
    }

    func cancelDownload(_ region: OfflineRegion) {
        guard let item = itemIndex[region.id] else { return }
        QOfflineMap.sharedOfflineMap().cancelDownload(item)
        removeDownloading(name: region.name)
    }

    func delete(_ region: OfflineRegion) {
        guard let item = itemIndex[region.id] else { return }
        QOfflineMap.sharedOfflineMap().deleteItem(item)
        refresh()
    }

    // MARK: - 私有

    private var itemIndex: [String: QOfflineItem] = [:]

    /// 用 pinyin + name 作为稳定 key（SDK 的 QOfflineItem 是 class 但不符合 Hashable）
    private static func key(of item: QOfflineItem) -> String {
        "\(item.pinyin ?? "")|\(item.name ?? "")"
    }

    private static func region(from item: QOfflineItem,
                               key: String,
                               index: inout [String: QOfflineItem]) -> OfflineRegion? {
        let name = item.name ?? ""
        guard !name.isEmpty else { return nil }

        // QOfflineProvince 继承 QOfflineItem，但省份本身不支持下载，只作为分组容器
        if let province = item as? QOfflineProvince {
            let children: [OfflineRegion] = province.items.compactMap { child in
                let childKey = Self.key(of: child)
                index[childKey] = child
                return OfflineRegion(
                    id: childKey,
                    name: child.name ?? "",
                    pinyin: child.pinyin ?? "",
                    sizeBytes: child.size,
                    status: ItemStatus(rawValue: child.status.rawValue) ?? .none,
                    isProvince: false,
                    children: []
                )
            }
            return OfflineRegion(
                id: key,
                name: name,
                pinyin: item.pinyin ?? "",
                sizeBytes: item.size,
                status: ItemStatus(rawValue: item.status.rawValue) ?? .none,
                isProvince: true,
                children: children
            )
        }

        return OfflineRegion(
            id: key,
            name: name,
            pinyin: item.pinyin ?? "",
            sizeBytes: item.size,
            status: ItemStatus(rawValue: item.status.rawValue) ?? .none,
            isProvince: false,
            children: []
        )
    }

    /// 从 SDK 回调的 info 中解析进度；SDK 未公开该字段结构，做兼容处理
    private static func progress(from info: Any) -> Double? {
        if let number = info as? NSNumber {
            let value = number.doubleValue
            return (0...1).contains(value) ? value : nil
        }
        if let dict = info as? [String: Any] {
            for key in ["progress", "percent", "Progress"] {
                if let number = dict[key] as? NSNumber {
                    let value = number.doubleValue
                    return (0...1).contains(value) ? value : nil
                }
            }
        }
        return nil
    }

    private func syncDownloading() {
        let active = Set(QOfflineMap.sharedOfflineMap().downloadingItems.map { Self.key(of: $0) })
        // 保留仍在进行中的条目；已完成/失败的由回调移除
        downloading = downloading.filter { active.contains($0.id) }
    }

    private func updateProgress(id: String, name: String, progress: Double?) {
        guard let index = downloading.firstIndex(where: { $0.id == id }) else { return }
        downloading[index] = DownloadInfo(id: id, name: name, progress: progress)
    }

    private func removeDownloading(id: String) {
        downloading.removeAll { $0.id == id }
    }
}
