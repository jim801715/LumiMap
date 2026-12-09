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
        // 固定地图：只允许双指捏合缩放，禁止平移/旋转/倾斜，避免误触导致地图歪斜。
        // 用 KVC + responds 检查，兼容不同 SDK 版本对 BOOL 属性的 Swift 桥接差异。
        Self.setGesture("scrollEnabled", enabled: false, on: mapView)
        Self.setGesture("rotateEnabled", enabled: false, on: mapView)
        Self.setGesture("overlookingEnabled", enabled: false, on: mapView)
        Self.setGesture("zoomEnabled", enabled: true, on: mapView)
        mapView.showsUserLocation = false      // 保护隐私：不显示用户实时位置
        // 先关闭离线开关：未下载离线包时开启可能让 SDK 进入只走离线的状态，
        // 导致在线底图不加载（底图空白）。诊断版确保在线底图优先，验证通过后再评估离线功能。
        mapView.isOfflineMapEnable = false
        view.addSubview(mapView)
    }

    /// 通过 KVC 设置地图手势开关，避免不同 SDK 版本 BOOL 属性桥接名差异导致编译失败
    private static func setGesture(_ key: String, enabled: Bool, on map: QMapView) {
        guard map.responds(to: NSSelectorFromString(key)) else { return }
        map.setValue(enabled, forKey: key)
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
        // 聚合点 / 轨迹 / 中心：照片、时间筛选、聚合级别任一变化都重绘地图
        viewModel.$allSpots
            .combineLatest(viewModel.$timeFilter, viewModel.$clusterLevel, viewModel.$showTrack)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _, _, _ in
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
        // annotation.title 用的是行政区名称，查找键必须与之保持一致
        clusterLookup = Dictionary(uniqueKeysWithValues: clusters.map { ($0.name, $0) })

        if let annotations = mapView.annotations {
            mapView.removeAnnotations(annotations)
        }
        if let overlays = mapView.overlays as? [QOverlay] {
            mapView.removeOverlays(overlays)
        }
        // 点亮行政区版图（FR-11）：按当前聚合级别填充对应行政区的真实边界
        for cluster in clusters {
            let area = cluster.spots.first?.area
            var rings = BoundaryService.shared.rings(for: cluster.level,
                                                     name: cluster.name,
                                                     cityName: area?.city)
            // 区级边界缺失时逐级降级：所在市 → 所在省，保证总有版图可点亮
            if cluster.level == .district && rings.isEmpty {
                if let city = area?.city {
                    rings = BoundaryService.shared.rings(for: .city, name: city)
                }
                if rings.isEmpty, let province = area?.province {
                    rings = BoundaryService.shared.rings(for: .province, name: province)
                }
            }
            for ring in rings {
                var coordinates = ring
                guard let polygon = QPolygon(coordinates: &coordinates,
                                             count: UInt(coordinates.count)) else { continue }
                mapView.add(polygon)
            }
        }

        // 轨迹（FR-04）：只连接聚合点，不按照片原始坐标
        for segment in segments where segment.count >= 2 {
            var coordinates = segment
            let polyline = QPolyline(coordinates: &coordinates, count: UInt(coordinates.count))
            mapView.add(polyline)
        }

        // 聚合点（FR-02 / FR-03）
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

    /// 自定义聚合标记样式：小旗上直接写数字，下方显示行政区名字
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
        // 名字取当前聚合级别对应的行政区名；与点亮版图一致，区级用所在城市
        let name = cluster?.name ?? pinTitle
        view?.image = ClusterPinRenderer.image(text: "\(count)", name: name)
        return view
    }

    /// 点亮版图（面）与轨迹（线）的样式
    func mapView(_ mapView: QMapView, viewFor overlay: QOverlay) -> QOverlayView? {
        if let polygon = overlay as? QPolygon {
            guard let view = QPolygonView(polygon: polygon) else { return nil }
            view.fillColor = UIColor.systemOrange.withAlphaComponent(0.28)
            view.strokeColor = UIColor.systemOrange.withAlphaComponent(0.85)
            view.lineWidth = 2
            return view
        }
        guard let polyline = overlay as? QPolyline else { return nil }
        let view = QPolylineView(polyline: polyline)
        view?.strokeColor = UIColor.systemBlue.withAlphaComponent(0.85)
        view?.lineWidth = 5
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

        // 顶部控制区：状态栏以下约 295pt（标题栏 + 聚合级别 + 年份/月份/自定义筛选）
        let safeTop = window?.safeAreaInsets.top ?? 0
        if point.y <= safeTop + 295 {
            return super.hitTest(point, with: event)
        }

        // 底部统计栏区域：只占中间一小块胶囊，交给 SwiftUI 的 statsBar（本身不拦截点击也无所谓）
        // 其余地图区域：返回 nil，让事件穿透给地图。
        return nil
    }
}

/// 用 Core Graphics 生成「数字直接写在旗面 + 行政区名字」聚合标记
private enum ClusterPinRenderer {
    static func image(text: String, name: String) -> UIImage {
        let nameFont = UIFont.systemFont(ofSize: 12, weight: .semibold)
        let nameNSString = NSString(string: name)
        let nameSize = nameNSString.size(withAttributes: [.font: nameFont])
        let labelW = max(nameSize.width + 16, 44)
        let flagW: CGFloat = 46
        let canvasW = max(labelW, flagW + 16) + 8
        let canvasH: CGFloat = 60
        let size = CGSize(width: canvasW, height: canvasH)
        let cx = canvasW / 2  // 锚点：旗杆底部大约落在地图坐标上

        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            // 轻微阴影提升在底图上的可读性
            UIColor.black.withAlphaComponent(0.25).setFill()
            UIBezierPath(ovalIn: CGRect(x: cx - 14, y: canvasH - 12, width: 28, height: 5)).fill()

            // 旗杆（白底描边 + 深色内杆）
            let pole = UIBezierPath()
            pole.move(to: CGPoint(x: cx, y: 6))
            pole.addLine(to: CGPoint(x: cx, y: 34))
            pole.lineWidth = 5
            pole.lineCapStyle = .round
            UIColor.white.withAlphaComponent(0.9).setStroke()
            pole.stroke()
            pole.lineWidth = 2.5
            UIColor.darkGray.setStroke()
            pole.stroke()

            // 橙色旗面（数字直接写在旗面上，无圆圈）
            UIColor.systemOrange.setFill()
            let flag = UIBezierPath()
            flag.move(to: CGPoint(x: cx, y: 6))
            flag.addLine(to: CGPoint(x: cx + flagW, y: 16))
            flag.addLine(to: CGPoint(x: cx, y: 28))
            flag.close()
            flag.fill()
            UIColor.white.withAlphaComponent(0.85).setStroke()
            flag.lineWidth = 1
            flag.stroke()

            // 数字
            let numAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let num = NSString(string: text)
            let numSize = num.size(withAttributes: numAttrs)
            num.draw(in: CGRect(x: cx + (flagW - numSize.width) / 2 - 2,
                                y: 16 - numSize.height / 2,
                                width: numSize.width,
                                height: numSize.height),
                     withAttributes: numAttrs)

            // 行政区名字胶囊（按当前聚合级别显示：国家/省/市/区）
            let labelRect = CGRect(x: cx - labelW / 2, y: 34, width: labelW, height: 19)
            UIColor.white.withAlphaComponent(0.94).setFill()
            UIBezierPath(roundedRect: labelRect, cornerRadius: 9.5).fill()
            UIColor.systemOrange.withAlphaComponent(0.9).setStroke()
            let border = UIBezierPath(roundedRect: labelRect, cornerRadius: 9.5)
            border.lineWidth = 1
            border.stroke()

            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: nameFont,
                .foregroundColor: UIColor.darkText
            ]
            nameNSString.draw(in: CGRect(x: labelRect.minX + 8,
                                         y: labelRect.minY + (labelRect.height - nameSize.height) / 2,
                                         width: nameSize.width,
                                         height: nameSize.height),
                              withAttributes: nameAttrs)
        }
    }
}
