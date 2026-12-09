//
//  AdministrativeArea.swift
//  LumiMap
//
//  照片 GPS 逆地理编码得到的四级行政区信息（对应 FR-02）。
//  由系统 CLGeocoder 返回，仅在本机使用。
//

import Foundation

struct AdministrativeArea: Hashable {
    var country: String?
    var province: String?
    var city: String?
    var district: String?

    /// 取指定聚合级别下的行政区名称；缺失时向上一级回退
    func name(for level: ClusterLevel) -> String? {
        switch level {
        case .country:
            return country
        case .province:
            return province ?? country
        case .city:
            return city ?? province ?? country
        case .district:
            return district ?? city ?? province ?? country
        }
    }

    /// 照片详情展示用：省 / 市 / 区拼接，去重
    var summary: String {
        var parts: [String] = []
        for candidate in [province, city, district] {
            guard let value = candidate, !value.isEmpty else { continue }
            if parts.last != value { parts.append(value) }
        }
        return parts.joined(separator: " ")
    }
}
