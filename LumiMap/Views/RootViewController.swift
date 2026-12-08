//
//  RootViewController.swift
//  LumiMap
//
//  纯 UIKit 根视图控制器：直接管理 QMapView（地图、标注、轨迹、点击）。
//  控制层（标题栏、时间筛选、统计栏、加载遮罩、弹窗）用 UIHostingController 覆盖其上，
//  但那部分 SwiftUI 视图树里没有任何 Representable，因此不会触发 iOS 18 的 PlatformViewHost 崩溃。
//

import UIKit
import SwiftUI
import CoreLocation
import QMapKit
import Combine

final class RootViewController: UIViewController {

    // MARK: - 属性
    private let mapView = QMapView(frame: .zero)
    private let viewModel = MapViewModel()
    private var overlayContainer: OverlayContainerView?
    private var overlayHosting: UIHostingController<OverlayRootView>?
    private var cancellables = Set<AnyCancellable>()
    private var clusterLookup: [String: CityCluster] = [:]
    private var currentClusters: [CityCluster] = []
    private var currentSegments: [[CLLocationCoordinate2D]] = []

    // MARK: - 生命周期
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        setupMapView()
        setupOverlay()
        bindViewModel()

        Task { @MainActor in
            await viewModel.loadSpots()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        mapView.frame = view.bounds
        overlayContainer?.frame = view.bounds
        overlayHosting?.view.frame = view.bounds
    }

    // MARK: - 地图
    private func setupMapView() {
        mapView.frame = view.bounds
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.delegate = self
        mapView.zoomLevel = 10
        mapView.showsUserLocation = false      // 保护隐私：不显示用户实时位置
        // 先关闭离线开关：未下载离线包时开启可能让 SDK 进入只走离线的状态，
        // 导致在线底图不加载（底图空白）。诊断版确保在线底图优先，验证通过后再评估离线功能。
        mapView.isOfflineMapEnable = false
        view.addSubview(mapView)
    }

    // MARK: - SwiftUI 覆盖层（无 Representable）
    private func setupOverlay() {
        let overlay = OverlayRootView(
            viewModel: viewModel,
            onOpenOfflineMap: { [weak self] in
                self?.presentOfflineMap()
            }
        )
        let hosting = UIHostingController(rootView: overlay)
        hosting.view.backgroundColor = .clear
        hosting.view.isOpaque = false
        hosting.view.frame = view.bounds
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        // 用自定义容器包住 hosting view：只有顶部控制区接收点击，
        // 其余区域把命中测试穿透给底下的 QMapView（地图拖动、点聚合点）。
        let container = OverlayContainerView(frame: view.bounds)
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = true
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(hosting.view)

        addChild(hosting)
        view.addSubview(container)
        hosting.didMove(toParent: self)
        overlayContainer = container
        overlayHosting = hosting
    }

    // MARK: - 数据绑定
    private func bindViewModel() {
        // 聚合点 / 轨迹 / 中心：任一变化都重绘地图
        viewModel.$allSpots
            .combineLatest(viewModel.$timeFilter)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                self?.renderMap()
            }
            .store(in: &cancellables)

        // 选中城市 → 弹出照片墙
        viewModel.$selectedCluster
            .receive(on: DispatchQueue.main)
            .sink { [weak self] cluster in
                guard let self, let cluster else { return }
                self.presentCityPhotos(cluster)
            }
            .store(in: &cancellables)
    }

    private func renderMap() {
        let clusters = viewModel.clusters
        let segments = viewModel.trackSegments()
        currentClusters = clusters
        currentSegments = segments
        clusterLookup = Dictionary(uniqueKeysWithValues: clusters.map { ($0.id, $0) })

        if let annotations = mapView.annotations {
            mapView.removeAnnotations(annotations)
        }
        if let overlays = mapView.overlays as? [QOverlay] {
            mapView.removeOverlays(overlays)
        }

        // 轨迹（FR-03）
        for segment in segments where segment.count >= 2 {
            var coordinates = segment
            let polyline = QPolyline(coordinates: &coordinates, count: UInt(coordinates.count))
            mapView.add(polyline)
        }

        // 城市聚合点（FR-02 / FR-05）
        for cluster in clusters {
            let annotation = QPointAnnotation()
            annotation.coordinate = cluster.coordinate
            annotation.title = cluster.name
            annotation.subtitle = "\(cluster.count) 张照片"
            mapView.addAnnotation(annotation)
        }

        // 视野中心
        if let center = viewModel.mapCenter {
            mapView.setCenter(center, animated: true)
        }
    }

    // MARK: - 弹窗
    private func presentCityPhotos(_ cluster: CityCluster) {
        let photosView = CityPhotosView(cluster: cluster) { [weak self] in
            self?.dismiss(animated: true)
        }
        let hosting = UIHostingController(rootView: photosView)
        hosting.modalPresentationStyle = .pageSheet
        present(hosting, animated: true) { [weak self] in
            self?.viewModel.selectedCluster = nil
        }
    }

    private func presentOfflineMap() {
        let hosting = UIHostingController(rootView: OfflineMapView())
        hosting.modalPresentationStyle = .pageSheet
        present(hosting, animated: true)
    }
}

// MARK: - QMapViewDelegate
extension RootViewController: QMapViewDelegate {

    /// 自定义聚合标记样式：带数量的圆形标记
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

    /// 点击聚合点 → 展开城市照片
    func mapView(_ mapView: QMapView, didSelect view: QAnnotationView) {
        guard let annotation = view.annotation,
              let title = annotation.title?(),
              let cluster = clusterLookup[title] else { return }
        viewModel.selectCluster(cluster)
    }

    // MARK: - 地图诊断回调（排查底图空白）
    func mapViewAuthenticationDidComplete(_ mapView: QMapView) {
        Task { @MainActor in viewModel.mapDiagnostic = "鉴权成功" }
    }
    func mapView(_ mapView: QMapView, authenticationDidFailWithError error: Error) {
        Task { @MainActor in viewModel.mapDiagnostic = "鉴权失败: \(error.localizedDescription)" }
    }
    func mapViewInitComplete(_ mapView: QMapView) {
        Task { @MainActor in viewModel.mapDiagnostic = "初始化完成，等待渲染" }
    }
    func mapViewFirstRenderDidComplete(_ mapView: QMapView) {
        Task { @MainActor in viewModel.mapDiagnostic = "地图已渲染" }
    }
    func mapViewDidFailLoadingMap(_ mapView: QMapView, withError error: Error) {
        Task { @MainActor in viewModel.mapDiagnostic = "底图加载失败: \(error.localizedDescription)" }
    }
}

/// 覆盖层容器：裁剪命中测试区域，让地图区域的手势穿透到底下的 QMapView。
/// 顶部控制区（标题栏 + 时间筛选，含月份行）正常接收点击。
private final class OverlayContainerView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event) else { return nil }

        // 顶部控制区：状态栏以下约 245pt（标题栏 + 年份/月份/自定义筛选，含选中年份时的月份行）
        let safeTop = window?.safeAreaInsets.top ?? 0
        if point.y <= safeTop + 245 {
            return super.hitTest(point, with: event)
        }

        // 底部统计栏区域：只占中间一小块胶囊，交给 SwiftUI 的 statsBar（本身不拦截点击也无所谓）
        // 其余地图区域：返回 nil，让事件穿透给地图。
        return nil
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
