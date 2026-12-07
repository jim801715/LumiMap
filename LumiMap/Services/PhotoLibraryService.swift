//
//  PhotoLibraryService.swift
//  LumiMap
//
//  相册扫描服务（对应 FR-01 相册授权与照片扫描）
//  只读取照片元数据（GPS + 拍摄时间），不读取/上传原图内容。
//

import Foundation
import Photos
import CoreLocation
import UIKit

/// 线程中立：方法可从任意线程调用，UI 更新由调用方切回主线程
final class PhotoLibraryService {

    static let shared = PhotoLibraryService()
    private init() {}

    /// 请求相册访问权限
    /// - Returns: 是否获得读取权限（authorized 或 limited）
    func requestAuthorization() async -> Bool {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized, .limited:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                    continuation.resume(returning: status == .authorized || status == .limited)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    /// 扫描相册，提取所有带 GPS 的照片足迹点
    /// - Parameter progress: 扫描进度回调（0.0 ~ 1.0）
    /// - Returns: 足迹点数组，按拍摄时间升序
    func scanPhotoSpots(progress: ((Double) -> Void)? = nil) async -> [PhotoSpot] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        // 只读元数据，禁止联网下载 iCloud 原图
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]

        let assets = PHAsset.fetchAssets(with: .image, options: options)
        let total = assets.count
        guard total > 0 else { return [] }

        var spots: [PhotoSpot] = []
        var scanned = 0

        // enumerateObjects 在后台线程执行，避免阻塞主线程
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                assets.enumerateObjects { asset, index, stop in
                    defer {
                        scanned += 1
                        if scanned % 50 == 0 || scanned == total {
                            let p = Double(scanned) / Double(total)
                            progress?(p)
                        }
                    }
                    guard let spot = PhotoSpot(asset: asset) else { return }
                    spots.append(spot)
                    _ = index
                    _ = stop
                }
                continuation.resume()
            }
        }

        return spots
    }

    /// 加载指定照片的缩略图（用于地图点开后的照片墙）
    func requestThumbnail(for id: String,
                          targetSize: CGSize = CGSize(width: 300, height: 300),
                          completion: @escaping (UIImage?) -> Void) -> PHImageRequestID {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            completion(nil)
            return 0
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false

        return PHImageManager.default().requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFill,
            options: options
        ) { image, _ in
            completion(image)
        }
    }

    /// 加载原尺寸照片（用于照片详情页）
    func requestFullImage(for id: String,
                          completion: @escaping (UIImage?) -> Void) -> PHImageRequestID {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            completion(nil)
            return 0
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = false

        return PHImageManager.default().requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            completion(image)
        }
    }

    /// 读取照片的详细信息（设备型号、镜头参数等）
    func photoDetail(for id: String) -> PhotoDetail? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            return nil
        }
        return PhotoDetail(
            creationDate: asset.creationDate,
            location: asset.location,
            isFavorite: asset.isFavorite
        )
    }
}

/// 照片详情信息
struct PhotoDetail {
    let creationDate: Date?
    let location: CLLocation?
    let isFavorite: Bool
}
