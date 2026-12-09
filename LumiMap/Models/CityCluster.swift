//
//  CityCluster.swift
//  LumiMap
//
//  城市聚合模型：把一个城市内的多个足迹点汇聚成一个可展开的标记
//

import Foundation
import CoreLocation

/// 聚合标记（对应 FR-02 多级别聚合与照片展开）
struct CityCluster: Identifiable, Hashable {
    let id: String                    // 稳定标识：级别 + 行政区名
    let name: String                  // 行政区名（国家/省/市/区）
    let level: ClusterLevel           // 当前聚合级别
    let coordinate: CLLocationCoordinate2D  // 聚合中心点（GCJ-02）
    var spots: [PhotoSpot]            // 该行政区下的全部足迹点

    var count: Int { spots.count }

    /// 汇聚点时间：该汇聚点内所有照片最早一张的拍摄时间
    var earliestDate: Date? {
        spots.map(\.creationDate).min()
    }

    /// 按拍摄时间升序的照片
    var sortedSpots: [PhotoSpot] {
        spots.sorted { $0.creationDate < $1.creationDate }
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: CityCluster, rhs: CityCluster) -> Bool {
        lhs.id == rhs.id
    }
}
