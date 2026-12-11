//
//  ClusterLevel.swift
//  LumiMap
//
//  照片聚合的行政级别（对应 FR-02）：国家 / 省 / 市 / 区，默认「省」。
//

import Foundation
import CoreLocation

enum ClusterLevel: String, CaseIterable, Identifiable {
    case country = "国家"
    case province = "省"
    case city = "市"
    case district = "区"

    var id: String { rawValue }

    /// 点亮光圈半径（米）：级别越高，覆盖范围越大
    var haloRadius: CLLocationDistance {
        switch self {
        case .country: return 300_000
        case .province: return 90_000
        case .city: return 30_000
        case .district: return 10_000
        }
    }

    /// 统计栏单位
    var unitLabel: String {
        switch self {
        case .country: return "个国家"
        case .province: return "个省"
        case .city: return "个市"
        case .district: return "个区"
        }
    }
}
