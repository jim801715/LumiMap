//
//  BoundaryService.swift
//  LumiMap
//
//  内置行政区边界（GCJ-02，与腾讯底图一致），按当前聚合级别点亮行政区版图。
//  数据为编译前抽稀内置的 GeoJSON，运行时纯本地读取，不联网、不上传坐标。
//

import Foundation
import CoreLocation

/// 一个行政区的外环边界，每个环是一串 [经度, 纬度]
struct BoundaryFeature: Decodable {
    let name: String
    // adcode 用 String：钓鱼岛等特殊条目为 "100000_JD"，
    // 若声明成 Int?，整个 JSON 会因单个字段类型不符而解码失败、版图全部不亮。
    let adcode: String?
    let province: String?
    let city: String?
    let rings: [[[Double]]]
}

struct BoundaryData: Decodable {
    let provinces: [BoundaryFeature]
    let cities: [BoundaryFeature]
    let districts: [BoundaryFeature]
}

@MainActor
final class BoundaryService {

    static let shared = BoundaryService()

    private var cached: BoundaryData?

    /// 按聚合级别和名称取边界环（坐标已转为 CLLocationCoordinate2D）
    /// - Parameters:
    ///   - level: 聚合级别
    ///   - name: 该级别下的行政区名称
    ///   - cityName: 所属城市名，用于「区」级别同名区县消歧（如朝阳区）
    func rings(for level: ClusterLevel, name: String,
               cityName: String? = nil) -> [[CLLocationCoordinate2D]] {
        let data = load()
        let candidates: [BoundaryFeature]

        switch level {
        case .country:
            candidates = data.provinces
        case .province:
            candidates = data.provinces.filter { Self.matches($0.name, name) }
        case .city:
            candidates = data.cities.filter { Self.matches($0.name, name) }
        case .district:
            // 优先按区县边界点亮；同名区县用所在城市消歧。
            let matched = data.districts.filter { Self.matches($0.name, name) }
            if let city = cityName, matched.count > 1 {
                let narrowed = matched.filter { feature in
                    guard let featureCity = feature.city else { return false }
                    return Self.matches(featureCity, city) || featureCity.contains(city)
                }
                candidates = narrowed.isEmpty ? matched : narrowed
            } else {
                candidates = matched
            }
        }

        return candidates.flatMap { feature in
            feature.rings.compactMap { ring in
                guard ring.count >= 3 else { return nil }
                let coordinates = ring.compactMap { pair -> CLLocationCoordinate2D? in
                    guard pair.count >= 2 else { return nil }
                    return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
                }
                return coordinates.count >= 3 ? coordinates : nil
            }
        }
    }

    /// 按 GCJ-02 坐标反查所属省级行政区名称（点在多边形内判定）。
    /// 直辖市/特别行政区优先匹配，避免坐标被外围省份的外环误判。
    func provinceName(containing coordinate: CLLocationCoordinate2D) -> String? {
        let data = load()
        let priority = ["北京市", "天津市", "上海市", "重庆市",
                        "香港特别行政区", "澳门特别行政区"]
        let ordered = data.provinces.sorted { a, b in
            let ai = priority.firstIndex { Self.matches(a.name, $0) } ?? priority.count
            let bi = priority.firstIndex { Self.matches(b.name, $0) } ?? priority.count
            return ai < bi
        }
        for feature in ordered {
            for ring in feature.rings {
                guard ring.count >= 3 else { continue }
                let points = ring.compactMap { pair -> CLLocationCoordinate2D? in
                    guard pair.count >= 2 else { return nil }
                    return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
                }
                guard points.count >= 3, Self.contains(points, coordinate) else { continue }
                return feature.name
            }
        }
        return nil
    }

    /// 射线法：判断点是否在多边形环内（x=经度, y=纬度）
    private static func contains(_ ring: [CLLocationCoordinate2D],
                                 _ point: CLLocationCoordinate2D) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let xi = ring[i].longitude, yi = ring[i].latitude
            let xj = ring[j].longitude, yj = ring[j].latitude
            if (yi > point.latitude) != (yj > point.latitude),
               point.longitude < (xj - xi) * (point.latitude - yi) / (yj - yi) + xi {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    private func load() -> BoundaryData {
        if let cached { return cached }

        guard let url = Bundle.main.url(forResource: "Boundaries", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            let empty = BoundaryData(provinces: [], cities: [], districts: [])
            cached = empty
            return empty
        }
        do {
            let decoded = try JSONDecoder().decode(BoundaryData.self, from: data)
            cached = decoded
            return decoded
        } catch {
            // 解码失败时打印具体原因，避免版图静默不亮无从排查
            print("[BoundaryService] 边界数据解码失败: \(error)")
            let empty = BoundaryData(provinces: [], cities: [], districts: [])
            cached = empty
            return empty
        }

        cached = decoded
        return decoded
    }

    private static func matches(_ candidate: String, _ name: String) -> Bool {
        if candidate == name { return true }
        let a = normalize(candidate)
        let b = normalize(name)
        return !a.isEmpty && a == b
    }

    /// 去掉行政后缀后比较，兼容「广东省 / 广东」「北京市 / 北京」
    private static func normalize(_ text: String) -> String {
        var result = text
        for suffix in ["特别行政区", "维吾尔自治区", "壮族自治区", "回族自治区",
                       "自治区", "省", "市"] {
            result = result.replacingOccurrences(of: suffix, with: "")
        }
        return result
    }
}
