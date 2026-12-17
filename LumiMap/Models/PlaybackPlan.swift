//
//  PlaybackPlan.swift
//  LumiMap
//
//  足迹回放（FR-12）：把当前筛选与聚合结果编排成「像视频一样」的时间轴。
//  时间轴在「汇聚点镜头」与「轨迹段镜头」之间交替：
//    - 汇聚点镜头：镜头放大到刚好容下该汇聚点（按行政区版图外接矩形），
//      显示区域名 + 拍摄时间，并展示该汇聚点的一张代表照片。
//    - 轨迹段镜头：镜头缩小到容下相邻两点之间的轨迹，光点从 A 跳到 B。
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

/// 一段回放镜头
enum PlaybackStep: Identifiable {
    case stop(PlaybackStop)                       // 汇聚点镜头
    case transit(from: PlaybackStop, to: PlaybackStop)  // 轨迹段镜头

    var id: String {
        switch self {
        case .stop(let s): return "stop-\(s.id)"
        case .transit(let a, let b): return "transit-\(a.id)-\(b.id)"
        }
    }

    /// 镜头时长（秒）：汇聚点停留久一点，轨迹跳转快一点
    var duration: TimeInterval {
        switch self {
        case .stop: return 3.2
        case .transit: return 1.5
        }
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
        steps.reserveCapacity(stops.count * 2 - 1)
        for (index, stop) in stops.enumerated() {
            if index > 0 {
                steps.append(.transit(from: stops[index - 1], to: stop))
            }
            steps.append(.stop(stop))
        }
        return steps
    }

    /// 时间轴完整时长（含每段镜头时长）
    static func totalDuration(_ steps: [PlaybackStep]) -> TimeInterval {
        steps.reduce(0) { $0 + $1.duration }
    }
}
