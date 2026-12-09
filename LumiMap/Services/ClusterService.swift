//
//  ClusterService.swift
//  LumiMap
//
//  多级别聚合服务（对应 FR-02）：按国家/省/市/区把足迹点归并成一个可展开的标记。
//

import Foundation
import CoreLocation

@MainActor
final class ClusterService {

    static let shared = ClusterService()
    private init() {}

    /// 按指定行政级别聚合足迹点
    /// - Parameters:
    ///   - spots: 筛选后的足迹点
    ///   - level: 聚合级别（国家/省/市/区）
    /// - Returns: 聚合数组，按照片数量降序
    func cluster(spots: [PhotoSpot], level: ClusterLevel) -> [CityCluster] {
        var buckets: [String: [PhotoSpot]] = [:]

        for spot in spots {
            let key = spot.area?.name(for: level) ?? spot.displayCity
            buckets[key, default: []].append(spot)
        }

        return buckets.compactMap { key, group in
            guard !group.isEmpty else { return nil }
            // 聚合中心 = 该行政区所有点的平均坐标
            let lat = group.reduce(0.0) { $0 + $1.coordinateGCJ02.latitude } / Double(group.count)
            let lon = group.reduce(0.0) { $0 + $1.coordinateGCJ02.longitude } / Double(group.count)
            return CityCluster(
                id: "\(level.rawValue)-\(key)",
                name: key,
                level: level,
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                spots: group
            )
        }
        .sorted { $0.count > $1.count }
    }

    /// 兼容旧调用：按城市聚合
    func cluster(byCity spots: [PhotoSpot]) -> [CityCluster] {
        cluster(spots: spots, level: .city)
    }

    /// 按邻近距离把足迹点聚合（地图缩放级别较低时使用）
    /// - Parameters:
    ///   - spots: 足迹点
    ///   - distanceThreshold: 聚合距离阈值（米）
    func cluster(byDistance spots: [PhotoSpot],
                 distanceThreshold: CLLocationDistance) -> [CityCluster] {
        var clusters: [CityCluster] = []

        for spot in spots {
            let spLocation = CLLocation(latitude: spot.coordinateGCJ02.latitude,
                                        longitude: spot.coordinateGCJ02.longitude)
            var matched = false

            for index in clusters.indices {
                let center = clusters[index].coordinate
                let centerLocation = CLLocation(latitude: center.latitude, longitude: center.longitude)
                if spLocation.distance(from: centerLocation) <= distanceThreshold {
                    clusters[index].spots.append(spot)
                    matched = true
                    break
                }
            }

            if !matched {
                clusters.append(CityCluster(
                    id: spot.id,
                    name: spot.displayCity,
                    level: .city,
                    coordinate: spot.coordinateGCJ02,
                    spots: [spot]
                ))
            }
        }

        return clusters.sorted { $0.count > $1.count }
    }
}
