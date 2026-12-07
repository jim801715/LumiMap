//
//  CoordinateConverter.swift
//  LumiMap
//
//  WGS-84 → GCJ-02 坐标转换（地图合规要求）
//  照片 EXIF 里的 GPS 是 WGS-84，国内地图底图（腾讯/高德/百度）使用 GCJ-02，
//  不转换会出现几百米的偏移。
//

import Foundation
import CoreLocation

enum CoordinateConverter {

    private static let a: Double = 6378245.0          // 克拉索夫斯基椭球长半轴
    private static let ee: Double = 0.00669342162296594323  // 椭球偏心率平方

    /// WGS-84 转 GCJ-02（火星坐标）
    static func wgs84ToGCJ02(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard !isOutOfChina(latitude: coordinate.latitude, longitude: coordinate.longitude) else {
            // 境外坐标不做转换，直接返回
            return coordinate
        }

        let dLat = transformLatitude(x: coordinate.longitude - 105.0,
                                     y: coordinate.latitude - 35.0)
        let dLon = transformLongitude(x: coordinate.longitude - 105.0,
                                      y: coordinate.latitude - 35.0)

        let radLat = coordinate.latitude / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)

        let latDelta = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        let lonDelta = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)

        return CLLocationCoordinate2D(latitude: coordinate.latitude + latDelta,
                                      longitude: coordinate.longitude + lonDelta)
    }

    /// 粗略判断是否在中国境外（境外无需转换）
    private static func isOutOfChina(latitude: Double, longitude: Double) -> Bool {
        longitude < 73.66 || longitude > 135.05 || latitude < 3.86 || latitude > 53.55
    }

    private static func transformLatitude(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y
        ret += 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLongitude(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y
        ret += 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}
