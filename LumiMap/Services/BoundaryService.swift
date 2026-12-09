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
    let rings: [[[Double]]]
}

struct BoundaryData: Decodable {
    let provinces: [BoundaryFeature]
    let cities: [BoundaryFeature]
}

@MainActor
final class BoundaryService {

    static let shared = BoundaryService()

    private var cached: BoundaryData?

    /// 按聚合级别和名称取边界环（坐标已转为 CLLocationCoordinate2D）
    func rings(for level: ClusterLevel, name: String) -> [[CLLocationCoordinate2D]] {
        let data = load()
        let candidates: [BoundaryFeature]

        switch level {
        case .country:
            candidates = data.provinces
        case .province:
            candidates = data.provinces.filter { Self.matches($0.name, name) }
        case .city, .district:
            // 区级别暂以所在城市版图点亮（内置数据精确到市级）
            candidates = data.cities.filter { Self.matches($0.name, name) }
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

    private func load() -> BoundaryData {
        if let cached { return cached }

        guard let url = Bundle.main.url(forResource: "Boundaries", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(BoundaryData.self, from: data) else {
            let empty = BoundaryData(provinces: [], cities: [])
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
