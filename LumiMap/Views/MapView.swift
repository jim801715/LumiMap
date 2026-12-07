//
//  MapView.swift
//  LumiMap
//
//  腾讯地图 QMapView 的 SwiftUI 封装
//  负责：地图打点、轨迹绘制、点击聚合点展开照片
//

import SwiftUI
import CoreLocation
import UIKit
import QMapKit

struct MapView: UIViewRepresentable {

    let clusters: [CityCluster]
    let trackSegments: [[CLLocationCoordinate2D]]
    let center: CLLocationCoordinate2D?
    let onClusterTap: (CityCluster) -> Void

    func makeUIView(context: Context) -> QMapView {
        let mapView = QMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.zoomLevel = 10
        mapView.showsUserLocation = false   // 不显示用户实时位置，保护隐私
        // 离线底图：SDK 4.3.5+ 支持，开启后优先使用已下载城市的本地底图
        // Swift 4.x 导入后属性名为 isOfflineMapEnable
        mapView.isOfflineMapEnable = true
        return mapView
    }

    func updateUIView(_ mapView: QMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onClusterTap = onClusterTap
        coordinator.clusterLookup = Dictionary(uniqueKeysWithValues: clusters.map { ($0.id, $0) })

        // 清除旧标注与覆盖物
        if let annotations = mapView.annotations {
            mapView.removeAnnotations(annotations)
        }
        // 显式标注类型，避免 SDK 将 overlays 导入为 [Any] 时的歧义
        if let overlays = mapView.overlays as? [QOverlay] {
            mapView.removeOverlays(overlays)
        }

        // 1) 绘制轨迹（FR-03）
        for segment in trackSegments where segment.count >= 2 {
            var coordinates = segment
            let polyline = QPolyline(coordinates: &coordinates, count: UInt(coordinates.count))
            mapView.add(polyline)
        }

        // 2) 添加城市聚合标注（FR-02 + FR-05）
        for cluster in clusters {
            let annotation = QPointAnnotation()
            annotation.coordinate = cluster.coordinate
            annotation.title = cluster.name
            annotation.subtitle = "\(cluster.count) 张照片"
            mapView.addAnnotation(annotation)
        }

        // 3) 移动视野到足迹中心
        if let center = center {
            mapView.setCenter(center, animated: true)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Coordinator（QMapViewDelegate）
    //
    // 说明：以下 delegate 方法签名基于 QMapKit 4.x。
    // 若你集成的 SDK 版本中签名不同（例如 viewForOverlay 的命名差异），
    // Xcode 会给出准确提示，按提示微调即可，逻辑无需改动。

    final class Coordinator: NSObject, QMapViewDelegate {

        var onClusterTap: ((CityCluster) -> Void)?
        var clusterLookup: [String: CityCluster] = [:]

        /// 自定义标注样式：带数量的圆形标记
        func mapView(_ mapView: QMapView, viewFor annotation: QAnnotation) -> QAnnotationView? {
            guard let point = annotation as? QPointAnnotation else { return nil }

            let identifier = "CityClusterPin"
            var view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
            if view == nil {
                view = QAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            }
            view?.annotation = annotation
            view?.canShowCallout = true

            // 用代码生成带数量的圆形图钉，无需图片资源
            // SDK 中 QAnnotation.title 是方法 - (NSString *)title，Swift 导入为 title()
            let pinTitle = point.title() ?? ""
            let count = clusterLookup[pinTitle]?.count ?? 0
            view?.image = ClusterPinRenderer.image(text: "\(count)")

            return view
        }

        /// 轨迹样式
        func mapView(_ mapView: QMapView, viewFor overlay: QOverlay) -> QOverlayView? {
            guard let polyline = overlay as? QPolyline else { return nil }
            let view = QPolylineView(polyline: polyline)
            view?.strokeColor = UIColor.systemBlue.withAlphaComponent(0.75)
            view?.lineWidth = 4
            return view
        }

        /// 点击聚合点 → 展开该城市照片
        func mapView(_ mapView: QMapView, didSelect view: QAnnotationView) {
            // QAnnotation.title 在 OC 中是方法 - (NSString *)title，Swift 导入为 title() -> String?
            // 先解包 annotation 得到非可选的 id<QAnnotation>，再调用方法
            guard let annotation = view.annotation else { return }
            // title 是可选的方法引用 (() -> String?)?，用 ? 解包后调用
            guard let title = annotation.title?(),
                  let cluster = clusterLookup[title] else { return }
            onClusterTap?(cluster)
        }
    }
}

/// 用 Core Graphics 生成聚合标记图片
private enum ClusterPinRenderer {
    static func image(text: String) -> UIImage {
        let size = CGSize(width: 44, height: 44)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.systemBlue.setFill()
            let rect = CGRect(origin: .zero, size: size)
            UIBezierPath(ovalIn: rect).fill()

            UIColor.white.setFill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 16, weight: .semibold),
                .foregroundColor: UIColor.white
            ]
            let str = NSString(string: text)
            let textSize = str.size(withAttributes: attributes)
            let textRect = CGRect(x: (size.width - textSize.width) / 2,
                                  y: (size.height - textSize.height) / 2,
                                  width: textSize.width,
                                  height: textSize.height)
            str.draw(in: textRect, withAttributes: attributes)
        }
    }
}
