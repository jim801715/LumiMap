//
//  MapViewModel.swift
//  LumiMap
//
//  主视图状态管理：扫描、筛选、聚合、选中态
//

import Foundation
import Combine
import CoreLocation

@MainActor
final class MapViewModel: ObservableObject {

    // MARK: - 发布状态
    @Published var allSpots: [PhotoSpot] = []       // 全部足迹点（已反查行政区）
    @Published var timeFilter: TimeFilter = .all    // 当前时间筛选
    @Published var clusterLevel: ClusterLevel = .city // 聚合级别：国家/省/市/区，默认市
    @Published var selectedCluster: CityCluster?    // 选中的聚合点（点开看照片）
    @Published var isLoading = false                // 是否扫描中
    @Published var progress: Double = 0             // 扫描进度
    @Published var showPermissionAlert = false      // 是否显示权限提示
    @Published var errorMessage: String?            // 错误信息
    @Published var mapDiagnostic = "地图初始化中…"   // 地图 SDK 诊断状态（排查底图空白用）

    // MARK: - 服务
    private let photoService = PhotoLibraryService.shared
    private let geocodingService = GeocodingService.shared
    private let clusterService = ClusterService.shared

    // MARK: - 计算属性

    /// 按当前时间筛选后的足迹点
    var filteredSpots: [PhotoSpot] {
        allSpots.filter { timeFilter.contains($0.creationDate) }
    }

    /// 当前聚合级别下的聚合标记
    var clusters: [CityCluster] {
        clusterService.cluster(spots: filteredSpots, level: clusterLevel)
    }

    /// 可用于筛选的年份列表（降序）
    var availableYears: [Int] {
        let years = Set(allSpots.map { Calendar.current.component(.year, from: $0.creationDate) })
        return years.sorted(by: >)
    }

    /// 生成轨迹线段：只连接当前聚合级别的聚合点，不连接照片原始坐标。
    /// 同一聚合点连续出现时只保留一个节点；相邻节点间隔过大则断开。
    /// - Parameter gapThreshold: 相邻节点最大时间间隔（秒），默认 12 小时
    func trackSegments(gapThreshold: TimeInterval = 12 * 3600) -> [[CLLocationCoordinate2D]] {
        let currentClusters = clusters
        guard !currentClusters.isEmpty else { return [] }

        let centerByName: [String: CLLocationCoordinate2D] = Dictionary(
            uniqueKeysWithValues: currentClusters.map { ($0.name, $0.coordinate) }
        )

        let sorted = filteredSpots.sorted { $0.creationDate < $1.creationDate }
        var segments: [[CLLocationCoordinate2D]] = []
        var current: [CLLocationCoordinate2D] = []
        var lastKey: String?
        var lastDate: Date?

        for spot in sorted {
            let key = spot.area?.name(for: clusterLevel) ?? spot.displayCity
            guard let center = centerByName[key] else { continue }
            // 连续照片落在同一聚合点：不重复连线
            if key == lastKey { continue }

            if let last = lastDate,
               spot.creationDate.timeIntervalSince(last) > gapThreshold {
                if current.count >= 2 { segments.append(current) }
                current = []
            }

            current.append(center)
            lastKey = key
            lastDate = spot.creationDate
        }

        if current.count >= 2 { segments.append(current) }
        return segments
    }

    /// 全部足迹的地图中心点
    var mapCenter: CLLocationCoordinate2D? {
        guard !filteredSpots.isEmpty else { return nil }
        let lat = filteredSpots.reduce(0.0) { $0 + $1.coordinateGCJ02.latitude }
        let lon = filteredSpots.reduce(0.0) { $0 + $1.coordinateGCJ02.longitude }
        return CLLocationCoordinate2D(latitude: lat / Double(filteredSpots.count),
                                      longitude: lon / Double(filteredSpots.count))
    }

    // MARK: - 操作

    /// 加载足迹（授权 → 扫描 → 反查四级行政区）
    func loadSpots() async {
        isLoading = true
        progress = 0
        errorMessage = nil
        defer { isLoading = false }

        let granted = await photoService.requestAuthorization()
        guard granted else {
            showPermissionAlert = true
            return
        }

        progress = 0.1
        let spots = await photoService.scanPhotoSpots { [weak self] p in
            Task { @MainActor in self?.progress = 0.1 + p * 0.7 }
        }

        guard !spots.isEmpty else {
            errorMessage = "相册中没有找到带定位信息的照片。请确认拍照时开启了定位，且照片未经微信等软件转存。"
            return
        }

        progress = 0.8
        // 反查行政区（只上传坐标给系统地理编码服务，不上传照片）
        let withAreas = await geocodingService.resolveAreas(for: spots)
        allSpots = withAreas
        progress = 1.0
    }

    func selectCluster(_ cluster: CityCluster) {
        selectedCluster = cluster
    }
}
