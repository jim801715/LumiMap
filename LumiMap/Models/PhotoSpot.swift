//
//  PhotoSpot.swift
//  LumiMap
//
//  照片足迹点数据模型
//

import Foundation
import CoreLocation
import Photos

/// 一张带 GPS 的照片在地图上的足迹点
struct PhotoSpot: Identifiable, Hashable {
    let id: String                    // PHAsset.localIdentifier
    let creationDate: Date            // 拍摄时间（EXIF DateTimeOriginal）
    let coordinateWGS84: CLLocationCoordinate2D  // 原始 GPS 坐标
    let coordinateGCJ02: CLLocationCoordinate2D  // 转换为国内地图坐标
    let area: AdministrativeArea?     // 反查得到的国家/省/市/区（可选）

    /// 兼容旧调用：城市名
    var city: String? { area?.city }

    /// 从 PHAsset 构建足迹点
    /// - Parameters:
    ///   - asset: 相册资产
    ///   - area: 反查得到的行政区信息，可后补
    init?(asset: PHAsset, area: AdministrativeArea? = nil) {
        guard let location = asset.location,
              let date = asset.creationDate else {
            // 无 GPS 或无拍摄时间的照片不进入地图
            return nil
        }
        self.id = asset.localIdentifier
        self.creationDate = date
        self.coordinateWGS84 = location.coordinate
        self.coordinateGCJ02 = CoordinateConverter.wgs84ToGCJ02(location.coordinate)
        self.area = area
    }

    /// 内部便捷初始化器（供地理编码服务回填行政区信息使用）
    init(assetId: String,
         creationDate: Date,
         coordinateWGS84: CLLocationCoordinate2D,
         coordinateGCJ02: CLLocationCoordinate2D,
         area: AdministrativeArea?) {
        self.id = assetId
        self.creationDate = creationDate
        self.coordinateWGS84 = coordinateWGS84
        self.coordinateGCJ02 = coordinateGCJ02
        self.area = area
    }

    // MARK: - Hashable
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: PhotoSpot, rhs: PhotoSpot) -> Bool {
        lhs.id == rhs.id
    }

    /// 用于显示的城市名：优先反查结果，否则显示经纬度
    var displayCity: String {
        if let city = area?.city, !city.isEmpty {
            return city
        }
        return String(format: "%.2f, %.2f",
                      coordinateWGS84.latitude,
                      coordinateWGS84.longitude)
    }
}
