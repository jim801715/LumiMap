//
//  GeocodingService.swift
//  LumiMap
//
//  逆地理编码：把照片 GPS 坐标转成国家/省/市/区四级行政区（对应 FR-02）。
//  使用系统 CLGeocoder，只上传坐标、不上传照片内容。
//  注意：CLGeocoder 有频率限制，需串行 + 缓存。
//

import Foundation
import CoreLocation

@MainActor
final class GeocodingService {

    static let shared = GeocodingService()

    /// 行政区缓存（坐标字符串 → 四级行政区）
    private var cache: [String: AdministrativeArea] = [:]
    private let geocoder = CLGeocoder()

    /// 批量反查行政区（串行，避免触发频率限制）
    /// - Parameter spots: 需要反查的足迹点
    func resolveAreas(for spots: [PhotoSpot]) async -> [PhotoSpot] {
        var result: [PhotoSpot] = []

        for spot in spots {
            let key = cacheKey(for: spot)
            let area: AdministrativeArea?
            if let cached = cache[key] {
                area = cached
            } else {
                let resolved = await reverseGeocode(spot.coordinateWGS84)
                let completed = fillMissingProvince(resolved, for: spot)
                cache[key] = completed
                area = completed
            }

            result.append(spotWithArea(spot, area: area))

            // CLGeocoder 频率限制：每个请求间隔约 0.1 秒
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        return result
    }

    /// 兼容旧调用：只反查城市名
    func resolveCities(for spots: [PhotoSpot]) async -> [PhotoSpot] {
        await resolveAreas(for: spots)
    }

    /// 单个坐标反查
    private func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async -> AdministrativeArea? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return await withCheckedContinuation { continuation in
            geocoder.reverseGeocodeLocation(location) { placemarks, _ in
                guard let place = placemarks?.first else {
                    continuation.resume(returning: nil)
                    return
                }

                let clean: (String?) -> String? = { value in
                    guard let value, !value.isEmpty else { return nil }
                    return value
                }

                let country = clean(place.country)
                let province = clean(place.administrativeArea)
                // 直辖市：locality 与 administrativeArea 相同，均可用
                let city = clean(place.locality)
                    ?? clean(place.subAdministrativeArea)
                    ?? province
                var district = clean(place.subLocality) ?? clean(place.subAdministrativeArea)
                if district == city { district = nil }

                continuation.resume(returning: AdministrativeArea(
                    country: country,
                    province: province,
                    city: city,
                    district: district
                ))
            }
        }
    }

    /// CLGeocoder 对直辖市（北京/上海/天津/重庆）常把 administrativeArea 留空，
    /// 导致 province 缺失、按省聚合时回退成「中国」且无法点亮版图。
    /// 这里用「城市名兜底 + 内置省界坐标反查」补全 province，避免再出现该问题。
    private func fillMissingProvince(_ area: AdministrativeArea?,
                                     for spot: PhotoSpot) -> AdministrativeArea? {
        guard var area else { return nil }
        let missing = area.province == nil || area.province?.isEmpty == true
        let isCountry = area.province == area.country   // 某些系统把「中国」误填成 administrativeArea
        guard missing || isCountry else { return area }

        var filled: String?
        if let city = area.city, Self.isMunicipality(city) {
            // 直辖市：市即省，直接用城市名作为省级名称
            filled = city
        } else {
            // 其余情况：用内置省级边界（GCJ-02）按坐标反查所属省份
            filled = BoundaryService.shared.provinceName(containing: spot.coordinateGCJ02)
        }
        if let filled { area.province = filled }
        return area
    }

    /// 四个直辖市（CLGeocoder 有时词义互换，两个方向都兼容）
    private static func isMunicipality(_ city: String) -> Bool {
        let municipalities = ["北京", "上海", "天津", "重庆"]
        return municipalities.contains { city.contains($0) || $0.contains(city) }
    }

    private func cacheKey(for spot: PhotoSpot) -> String {
        String(format: "%.2f,%.2f",
               spot.coordinateWGS84.latitude,
               spot.coordinateWGS84.longitude)
    }

    private func spotWithArea(_ spot: PhotoSpot, area: AdministrativeArea?) -> PhotoSpot {
        PhotoSpot(assetId: spot.id,
                  creationDate: spot.creationDate,
                  coordinateWGS84: spot.coordinateWGS84,
                  coordinateGCJ02: spot.coordinateGCJ02,
                  area: area)
    }
}
