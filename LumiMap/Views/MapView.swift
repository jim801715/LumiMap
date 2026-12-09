//
//  MapView.swift
//  LumiMap
//
//  腾讯地图 QMapView 的 SwiftUI 封装
//  负责：地图打点、轨迹绘制、点击聚合点展开照片
//
//  【崩溃修复 2026-12-07】
//  原实现为 UIViewRepresentable。真机 iOS 18.7.2 启动时必崩：
//    SwiftUI PlatformViewHost.updateNestedHosts -> tryCastToObjectiveCClass -> fatalError
//  这是 SwiftUI 构建 UIViewRepresentable 宿主时的框架缺陷（Apple 开发者论坛已有同类报告）。
//  改用 UIViewControllerRepresentable，绕开 PlatformViewHost 这条崩溃路径。
//

import SwiftUI
import CoreLocation
import UIKit
import QMapKit

struct MapView: UIViewControllerRepresentable {

    let clusters: [CityCluster]
    let trackSegments: [[CLLocationCoordinate2D]]
    let center: CLLocationCoordinate2D?
    let onClusterTap: (CityCluster) -> Void

    func makeUIViewController(context: Context) -> MapViewController {
        MapViewController(coordinator: context.coordinator)
    }

    func updateUIViewController(_ controller: MapViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.onClusterTap = onClusterTap
        coordinator.clusterLookup = Dictionary(uniqueKeysWithValues: clusters.map { ($0.id, $0) })
        controller.render(clusters: clusters, trackSegments: trackSegments, center: center)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // MARK: - Coordinator（QMapViewDelegate）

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

            let pinTitle = point.title() ?? ""
            let cluster = clusterLookup[pinTitle]
            let count = cluster?.count ?? 0
            let name = cluster?.name ?? pinTitle
            view?.image = ClusterPinRenderer.image(text: "\(count)", name: name)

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
            guard let annotation = view.annotation,
                  let title = annotation.title?(),
                  let cluster = clusterLookup[title] else { return }
            onClusterTap?(cluster)
        }
    }
}

// MARK: - 承载地图的 UIViewController
// 用 UIViewControllerRepresentable 走 PlatformViewControllerHost，
// 避开 UIViewRepresentable 的 PlatformViewHost 崩溃路径。
final class MapViewController: UIViewController {

    private let mapView = QMapView(frame: .zero)

    init(coordinator: MapView.Coordinator) {
        super.init(nibName: nil, bundle: nil)
        mapView.delegate = coordinator
        mapView.zoomLevel = 10
        mapView.showsUserLocation = false   // 不显示用户实时位置，保护隐私
        mapView.isOfflineMapEnable = true   // 离线底图优先
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = mapView
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 地图铺满可用区域（替代 SwiftUI 侧 ignoresSafeArea，规避 iOS 18 布局崩溃）
        mapView.frame = view.bounds
    }

    /// 数据更新：清旧标注 → 画轨迹 → 加城市聚合点 → 移动视野
    func render(clusters: [CityCluster],
                trackSegments: [[CLLocationCoordinate2D]],
                center: CLLocationCoordinate2D?) {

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
