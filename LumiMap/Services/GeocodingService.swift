//
//  GeocodingService.swift
//  LumiMap
//
//  逆地理编码：把照片 GPS 坐标转成城市名
//  使用系统 CLGeocoder，只上传坐标、不上传照片内容。
//  注意：CLGeocoder 有频率限制，需串行 + 缓存。
//

import Foundation
import CoreLocation

@MainActor
final class GeocodingService {

    static let shared = GeocodingService()

    /// 城市名缓存（坐标字符串 → 城市名）
    private var cache: [String: String] = [:]
    private let geocoder = CLGeocoder()

    /// 批量反查城市名（串行，避免触发频率限制）
    /// - Parameter spots: 需要反查的足迹点
    func resolveCities(for spots: [PhotoSpot]) async -> [PhotoSpot] {
        var result: [PhotoSpot] = []

        for spot in spots {
            if let cached = cache[cacheKey(for: spot)] {
                result.append(spotWithCity(spot, city: cached))
                continue
            }

            let city = await reverseGeocode(spot.coordinateWGS84)
            cache[cacheKey(for: spot)] = city
            result.append(spotWithCity(spot, city: city))

            // CLGeocoder 频率限制：每个请求间隔约 0.1 秒
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        return result
    }

    /// 单个坐标反查
    private func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return await withCheckedContinuation { continuation in
            geocoder.reverseGeocodeLocation(location) { placemarks, _ in
                let city = placemarks?.first?.locality
                    ?? placemarks?.first?.subAdministrativeArea
                    ?? placemarks?.first?.administrativeArea
                continuation.resume(returning: city)
            }
        }
    }

    private func cacheKey(for spot: PhotoSpot) -> String {
        String(format: "%.2f,%.2f",
               spot.coordinateWGS84.latitude,
               spot.coordinateWGS84.longitude)
    }

    private func spotWithCity(_ spot: PhotoSpot, city: String?) -> PhotoSpot {
        PhotoSpot(assetId: spot.id,
                  creationDate: spot.creationDate,
                  coordinateWGS84: spot.coordinateWGS84,
                  coordinateGCJ02: spot.coordinateGCJ02,
                  city: city)
    }
}
