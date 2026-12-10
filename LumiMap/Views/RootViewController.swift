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
    private var flowDots: [FlowDotAnnotation] = []                // 沿连线流动的发光点
    private var flowDisplayLink: CADisplayLink?                   // 驱动光点逐帧移动
    private var hasFittedInitialRegion = false                    // 进入 App 是否已自动适配过视野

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
        startFlowAnimation()
    }

    deinit {
        flowDisplayLink?.invalidate()
    }

    /// 用 CADisplayLink 每帧推进各连线上的光点：沿弧线路径插值，到终点后回到起点循环。
    /// 直接改 QPointAnnotation.coordinate 地图会实时刷新标注位置（腾讯 SDK 支持）。
    private func startFlowAnimation() {
        let link = CADisplayLink(target: self, selector: #selector(advanceFlowDots(_:)))
        if #available(iOS 15.0, *) { link.preferredFramesPerSecond = 30 }
        link.add(to: .main, forMode: .common)
        flowDisplayLink = link
    }

    @objc private func advanceFlowDots(_ link: CADisplayLink) {
        guard !flowDots.isEmpty else { return }
        let dt = link.duration * TimeInterval(link.frameInterval)
        for dot in flowDots {
            let path = dot.path
            guard path.count >= 2 else { continue }
            dot.progress += dt / dot.secondsPerLap
            if dot.progress >= 1 { dot.progress = fmod(dot.progress, 1) }
            // 在弧线采样点上按进度插值，保证光点走在曲线上而不是穿过弦的直线
            let scaled = dot.progress * Double(path.count - 1)
            let idx = Int(scaled)
            let frac = scaled - Double(idx)
            let a = path[idx]
            let b = path[min(idx + 1, path.count - 1)]
            dot.coordinate = CLLocationCoordinate2D(
                latitude: a.latitude + (b.latitude - a.latitude) * frac,
                longitude: a.longitude + (b.longitude - a.longitude) * frac
            )
        }
    }

    /// 生成两点间的弧形轨迹采样点（二次贝塞尔）：控制点垂直于弦并向外拱起，
    /// 形成「从一点跳到另一点」的立体跃迁感。拱起方向固定偏向北侧，观感一致。
    private static func arcPoints(from a: CLLocationCoordinate2D,
                                  to b: CLLocationCoordinate2D,
                                  samples: Int = 24) -> [CLLocationCoordinate2D] {
        let dx = b.longitude - a.longitude
        let dy = b.latitude - a.latitude
        let chord = sqrt(dx * dx + dy * dy)
        guard chord > 1e-8 else { return [a, b] }
        // 弧顶高度约为弦长的 22%，太高会像跨省大回环，太低看不出弧度
        let bend = chord * 0.22
        // 垂直向量并统一朝上（北）拱，避免相邻段上下乱跳
        var px = -dy / chord
        var py = dx / chord
        if py < 0 { px = -px; py = -py }
        let control = CLLocationCoordinate2D(
            latitude: (a.latitude + b.latitude) / 2 + py * bend,
            longitude: (a.longitude + b.longitude) / 2 + px * bend
        )
        var points: [CLLocationCoordinate2D] = []
        points.reserveCapacity(samples + 1)
        for i in 0...samples {
            let t = Double(i) / Double(samples)
            let u = 1 - t
            points.append(CLLocationCoordinate2D(
                latitude: u * u * a.latitude + 2 * u * t * control.latitude + t * t * b.latitude,
                longitude: u * u * a.longitude + 2 * u * t * control.longitude + t * t * b.longitude
            ))
        }
        return points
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
        // 地图方向固定：禁止旋转/倾斜，但保留单指拖动平移与双指缩放，方便查看不同区域。
        // 注意：SDK 的 BOOL 属性用自定义 getter（isRotateEnabled 等），
        // 必须检测 setter（setRotateEnabled:）而不是 getter，否则 responds 返回 NO 会静默跳过。
        Self.applyFixedGestures(on: mapView)
        mapView.showsUserLocation = false      // 保护隐私：不显示用户实时位置
        // 先关闭离线开关：未下载离线包时开启可能让 SDK 进入只走离线的状态，
        // 导致在线底图不加载（底图空白）。诊断版确保在线底图优先，验证通过后再评估离线功能。
        mapView.isOfflineMapEnable = false
        view.addSubview(mapView)
    }

    /// 锁定地图方向：禁止旋转/倾斜，保留平移与缩放。
    /// KVC 设置避免 Swift 桥接属性名差异导致编译失败。
    /// 关键：SDK 的 BOOL 属性 getter 是 isRotateEnabled 等，必须用 setter 名检测，
    /// 否则 responds(to:) 检查 getter 会失败、静默跳过导致设置不生效。
    private static func applyFixedGestures(on map: QMapView) {
        setGesture("scrollEnabled", enabled: true, on: map)     // 单指拖动平移
        setGesture("rotateEnabled", enabled: false, on: map)    // 禁止双指旋转
        setGesture("overlookingEnabled", enabled: false, on: map) // 禁止倾斜（2.5D）
        setGesture("zoomEnabled", enabled: true, on: map)       // 双指捏合缩放
        // 已发生过的旋转/倾斜归零，回到正北俯视
        if map.responds(to: NSSelectorFromString("setRotation:")) {
            map.setValue(0, forKey: "rotation")
        }
        if map.responds(to: NSSelectorFromString("setOverlooking:")) {
            map.setValue(0, forKey: "overlooking")
        }
    }

    private static func setGesture(_ key: String, enabled: Bool, on map: QMapView) {
        // KVC 走 setter（setRotateEnabled: 等），setter 名稳定存在；
        // 不能用 getter 名检测——SDK 声明的是 isRotateEnabled，responds 会返回 NO。
        let setterName = "set" + key.prefix(1).uppercased() + String(key.dropFirst()) + ":"
        guard map.responds(to: NSSelectorFromString(setterName)) else { return }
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
        flowDots.removeAll()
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

        // 轨迹（FR-04）：所有汇聚点按时间升序连成一条动线，只连汇聚点不按照片原始坐标。
        // 相邻两点之间画一条向上拱起的贝塞尔弧线（立体跳跃感），不画直线、不加光晕宽边；
        // 每段弧线上放一个发光点，沿弧线从 A 循环流动到 B，形成「点跳向下一站」的效果。
        for segment in segments where segment.count >= 2 {
            for i in 0..<(segment.count - 1) {
                let from = segment[i], to = segment[i + 1]
                let arc = Self.arcPoints(from: from, to: to)
                var coordinates = arc
                guard let polyline = QPolyline(coordinates: &coordinates,
                                               count: UInt(coordinates.count)) else { continue }
                mapView.add(polyline)

                let dot = FlowDotAnnotation()
                dot.path = arc
                // 距离越长，一圈用时越久，保证不同长度弧线上的光点速度观感一致
                let distance = CLLocation(latitude: from.latitude, longitude: from.longitude)
                    .distance(from: CLLocation(latitude: to.latitude, longitude: to.longitude))
                dot.secondsPerLap = max(2.0, min(8.0, distance / 30_000)) // 30 m/s 观感
                dot.progress = Double(i) / Double(segment.count)          // 错开起点，避免同步闪烁
                dot.coordinate = from
                flowDots.append(dot)
                mapView.addAnnotation(dot)
            }
        }

        // 聚合点（FR-02 / FR-03）
        for cluster in clusters {
            let annotation = QPointAnnotation()
            annotation.coordinate = cluster.coordinate
            annotation.title = cluster.name
            annotation.subtitle = "\(cluster.count) 张照片"
            mapView.addAnnotation(annotation)
        }

        // 进入 App 首次绘制全部汇聚点后，自动调整地图视野让所有点都落在屏幕内。
        // 只在首次有数据时执行一次，之后用户手动缩放/平移不再被打断。
        if !hasFittedInitialRegion, !clusters.isEmpty {
            hasFittedInitialRegion = true
            fitAllClustersInView(clusters)
        }
    }

    /// 计算覆盖全部汇聚点的最小视野并适配到屏幕，顶部控件区与底部统计栏额外留白，
    /// 避免点被浮层挡住。使用官方 setRegion:edgePadding:animated: 一次性适配外接矩形。
    private func fitAllClustersInView(_ clusters: [CityCluster]) {
        let coords = clusters.map { $0.coordinate }
        guard !coords.isEmpty else { return }

        let lats = coords.map { $0.latitude }
        let lons = coords.map { $0.longitude }
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                             longitude: (minLon + maxLon) / 2)

        // 顶部筛选卡 + 底部统计栏约占 300pt / 100pt，留出边距让标记不被遮挡
        let topPad = 320.0
        let bottomPad = 130.0
        let sidePad = 48.0
        let edge = UIEdgeInsets(top: topPad, left: sidePad, bottom: bottomPad, right: sidePad)

        // 用官方 region 接口一次性把外接矩形适配到可视区（含边距）。
        // 官方文档：QBoundingCoordinateRegionWithCoordinates + setRegion:edgePadding:animated:
        // 至少 0.08°（约 9km），避免只有一个汇聚点时贴得过近；再放大 1.25 倍留边距
        let latSpan = max((maxLat - minLat) * 1.25, 0.08)
        let lonSpan = max((maxLon - minLon) * 1.25, 0.08)
        let span = QCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: lonSpan)
        let region = QCoordinateRegion(center: center, span: span)
        mapView.setRegion(region, edgePadding: edge, animated: true)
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
        // 动线光点：沿弧线循环流动的发光点，不参与点击展开照片
        if annotation is FlowDotAnnotation {
            let identifier = "TrackFlowDot"
            var dotView = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
            if dotView == nil {
                dotView = QAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            }
            dotView?.annotation = annotation
            dotView?.image = FlowDotRenderer.image
            dotView?.canShowCallout = false
            return dotView
        }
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
        // 只保留中间一条细橙线，去掉两侧的光晕宽线
        view?.strokeColor = UIColor(red: 1.0, green: 0.55, blue: 0.15, alpha: 0.95)
        view?.lineWidth = 3.5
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
        // SDK 初始化可能覆盖手势属性，初始化完成后再锁一次，确保地图固定正北、禁止旋转倾斜
        Self.applyFixedGestures(on: mapView)
        Task { @MainActor in viewModel.mapDiagnostic = "初始化完成，等待渲染" }
    }
    func mapViewFirstRenderDidComplete(_ mapView: QMapView) {
        // 首帧渲染后再锁一次，防止 SDK 在渲染阶段重置手势开关
        Self.applyFixedGestures(on: mapView)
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

/// 动线光点标注：记录该光点所在弧线的采样点路径与动画进度，点击时不展开照片
private final class FlowDotAnnotation: QPointAnnotation {
    var path: [CLLocationCoordinate2D] = []   // 所在弧线的采样点，光点沿此路径插值流动
    var progress: Double = 0                  // 0→1，循环
    var secondsPerLap: TimeInterval = 3
}

/// 用 Core Graphics 生成带光晕的暖橙光点（在弧线上流动）
private enum FlowDotRenderer {
    static let image: UIImage = {
        let size = CGSize(width: 20, height: 20)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            // 外层柔光
            UIColor.systemOrange.withAlphaComponent(0.18).setFill()
            UIBezierPath(ovalIn: CGRect(x: 1, y: 1, width: 18, height: 18)).fill()
            UIColor.systemOrange.withAlphaComponent(0.35).setFill()
            UIBezierPath(ovalIn: CGRect(x: 4, y: 4, width: 12, height: 12)).fill()
            // 白色描边 + 橙色内核，保证在任意底图上都醒目
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 6, y: 6, width: 8, height: 8)).fill()
            UIColor.systemOrange.setFill()
            UIBezierPath(ovalIn: CGRect(x: 7.5, y: 7.5, width: 5, height: 5)).fill()
        }
    }()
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
