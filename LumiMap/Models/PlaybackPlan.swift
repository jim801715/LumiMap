//
//  PlaybackPlan.swift
//  LumiMap
//
//  足迹回放（FR-12）：把当前筛选与聚合结果编排成「像视频一样」的时间轴。
//  时间轴按「画点 → 全屏照片 → 画轨迹」三段循环：
//    - 画点：镜头放大到刚好容下该汇聚点（按行政区版图外接矩形），显示区域名 + 时间；
//    - 全屏照片：把该汇聚点的一张代表照片铺满屏幕展示；
//    - 画轨迹：镜头缩小到容下相邻两点之间的弧线，逐段画出，光点走到末端。
//  整体按汇聚点时间升序从第一个点播到最后一个点。
//

import Foundation
import CoreLocation

/// 回放中的一个汇聚点停靠站
struct PlaybackStop: Identifiable {
    let id: String                 // 复用 CityCluster.id
    let cluster: CityCluster
    let date: Date                 // 停靠时间：汇聚点最早一张照片时间
    let photoCount: Int

    /// 该汇聚点用于镜头放大的外接坐标（优先行政区版图，缺失时用照片点）
    let frameCoordinates: [CLLocationCoordinate2D]

    /// 展示的代表照片：该汇聚点时间最早的一张
    var representativePhoto: PhotoSpot? { cluster.sortedSpots.first }

    var name: String { cluster.name }
}

/// 一段回放镜头。节奏为「画点 → 全屏照片 → 画轨迹」循环：
///   - point：在地图上画出一个汇聚点（累积保留），镜头放大、显示区域名/时间
///   - photo：把该汇聚点的代表照片全屏铺满展示
///   - transit：镜头缩小到两点范围，把弧线轨迹逐段画出，光点走到末端
enum PlaybackStep: Identifiable {
    case point(PlaybackStop)                      // 画一个汇聚点
    case photo(PlaybackStop)                      // 全屏展示该点代表照片
    case transit(from: PlaybackStop, to: PlaybackStop)  // 画一段轨迹

    var id: String {
        switch self {
        case .point(let s): return "point-\(s.id)"
        case .photo(let s): return "photo-\(s.id)"
        case .transit(let a, let b): return "transit-\(a.id)-\(b.id)"
        }
    }

    /// 镜头时长（秒）：画点短、全屏照片停留久、画轨迹适中
    var duration: TimeInterval {
        switch self {
        case .point: return 1.2
        case .photo: return 2.6
        case .transit: return 1.5
        }
    }

    /// 该镜头是否处于照片全屏阶段（浮层据此切换全屏/紧凑形态）
    var isPhotoPhase: Bool {
        if case .photo = self { return true }
        return false
    }
}

/// 回放时间轴编排器：纯数据，不依赖地图 SDK
enum PlaybackPlanBuilder {

    /// 由汇聚点与版图查询闭包构建时间轴
    /// - Parameters:
    ///   - clusters: 当前地图上的汇聚点
    ///   - ringsFor: 取某汇聚点版图坐标的闭包（由 RootViewController 提供，含降级逻辑）
    /// - Returns: stop → transit → stop → … 的镜头序列；不足 2 个汇聚点时只有 stop
    static func build(clusters: [CityCluster],
                      ringsFor: (CityCluster) -> [[CLLocationCoordinate2D]]) -> [PlaybackStep] {
        // 回放按时间升序：与轨迹动线一致（汇聚点时间 = 最早一张照片）
        let ordered = clusters.sorted {
            ($0.earliestDate ?? Date.distantFuture) < ($1.earliestDate ?? Date.distantFuture)
        }
        let stops: [PlaybackStop] = ordered.compactMap { cluster in
            guard let date = cluster.earliestDate else { return nil }
            let rings = ringsFor(cluster)
            // 镜头范围优先用行政区版图（能「容下一个汇聚点」），
            // 没有版图时退回到该汇聚点内所有照片坐标。
            let frame: [CLLocationCoordinate2D]
            if rings.isEmpty {
                frame = cluster.spots.map(\.coordinateGCJ02)
            } else {
                frame = rings.flatMap { $0 }
            }
            return PlaybackStop(id: cluster.id,
                                cluster: cluster,
                                date: date,
                                photoCount: cluster.count,
                                frameCoordinates: frame)
        }

        guard !stops.isEmpty else { return [] }
        var steps: [PlaybackStep] = []
        steps.reserveCapacity(stops.count * 3 - 1)
        for (index, stop) in stops.enumerated() {
            // 节奏：画点 → 全屏照片 → （若有下一个点）画轨迹 → 重复
            steps.append(.point(stop))
            steps.append(.photo(stop))
            if index + 1 < stops.count {
                steps.append(.transit(from: stop, to: stops[index + 1]))
            }
        }
        return steps
    }

    /// 时间轴完整时长（含每段镜头时长）
    static func totalDuration(_ steps: [PlaybackStep]) -> TimeInterval {
        steps.reduce(0) { $0 + $1.duration }
    }
}
