//
//  ClusterService.swift
//  LumiMap
//
//  城市聚合服务（对应 FR-05 城市聚合）
//  按城市名把足迹点归并为一个聚合标记。
//

import Foundation
import CoreLocation

@MainActor
final class ClusterService {

    static let shared = ClusterService()
    private init() {}

    /// 按城市把足迹点聚合成城市簇
    /// - Parameter spots: 筛选后的足迹点
    /// - Returns: 城市聚合数组，按照片数量降序
    func cluster(byCity spots: [PhotoSpot]) -> [CityCluster] {
        var buckets: [String: [PhotoSpot]] = [:]

        for spot in spots {
            let key = spot.city ?? spot.displayCity
            buckets[key, default: []].append(spot)
        }

        return buckets.compactMap { key, group in
            guard let first = group.first else { return nil }
            // 聚合中心 = 该城市所有点的平均坐标
            let lat = group.reduce(0.0) { $0 + $1.coordinateGCJ02.latitude } / Double(group.count)
            let lon = group.reduce(0.0) { $0 + $1.coordinateGCJ02.longitude } / Double(group.count)
            return CityCluster(
                id: key,
                name: key,
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                spots: group
            )
        }
        .sorted { $0.count > $1.count }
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
                    coordinate: spot.coordinateGCJ02,
                    spots: [spot]
                ))
            }
        }

        return clusters.sorted { $0.count > $1.count }
    }
}
