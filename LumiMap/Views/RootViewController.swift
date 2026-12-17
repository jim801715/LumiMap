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
import Photos
import QMapKit
import Combine

final class RootViewController: UIViewController {

    // MARK: - 属性
    private let mapView = QMapView(frame: .zero)
    private let viewModel = MapViewModel()
    private var overlayContainer: OverlayContainerView?
    private var overlayHosting: UIHostingController<OverlayRootView>?
    // 回放控制坞单独放在一个 UIHostingController 中，用 UIKit Auto Layout 固定到屏幕底部。
    // 它不参与 SwiftUI 浮层布局，所以全屏照片出现/消失时按钮位置绝对不动。
    private var playbackDockHosting: UIHostingController<PlaybackDockView>?
    private var cancellables = Set<AnyCancellable>()
    private var clusterLookup: [String: CityCluster] = [:]
    private var annotationClusterMap: [ObjectIdentifier: CityCluster] = [:] // 标注对象→汇聚点，避免 title 查表串省
    private var currentAnnotations: [QPointAnnotation] = [] // 强持有标注，保证对象地址稳定、映射不失效
    private var currentPolygons: [QPolygon] = []  // 强持有点亮版图，避免对象释放后地址复用导致点击串区
    private var currentClusters: [CityCluster] = []
    private var currentRegions: [(cluster: CityCluster, rings: [[CLLocationCoordinate2D]])] = [] // 版图→汇聚点，供点击坐标反查
    private var currentSegments: [[CLLocationCoordinate2D]] = []
    private var flowDots: [FlowDotAnnotation] = []                // 沿连线流动的发光点
    private var flowDisplayLink: CADisplayLink?                   // 驱动光点逐帧移动
    private var hasFittedInitialRegion = false                    // 进入 App 是否已自动适配过视野

    // MARK: - 足迹回放
    private let playbackController = PlaybackController()
    private var playbackSteps: [PlaybackStep] = []
    private var playbackIndex = 0
    private var playbackElapsed: TimeInterval = 0
    private var playbackLastTick = Date()
    private var playbackTimer: Timer?
    private var playbackTempAnnotations: [QPointAnnotation] = []  // 回放期间临时放的标签/跳转点
    private var playbackDot: FlowDotAnnotation?                   // 轨迹段镜头里从 A 跳到 B 的点
    private var playbackPhotoRequest: PHImageRequestID?           // 当前代表照片的加载请求
    private var playbackGeneration = 0                            // 防止异步照片回填到已切走的镜头
    // 回放改为「从空白地图逐步画足迹」：已画出的点/版图/线累积保留，切镜头时不清空
    private var playbackDrawnAnnotations: [QPointAnnotation] = []  // 已画出的汇聚点（累积）
    private var playbackDrawnPolygons: [QPolygon] = []             // 已点亮的版图（累积）
    private var playbackDrawnPolylines: [QPolyline] = []           // 已画出的轨迹线（累积）
    private var playbackGrowingPolyline: QPolyline?                // 正在逐帧「画」出的当前轨迹线
    private var playbackCurrentArc: [CLLocationCoordinate2D] = []  // 当前正在画的弧线采样点
    private var playbackGrowingPointCount = 0                      // 已画到弧线的第几个采样点（生长节流）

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
        playbackTimer?.invalidate()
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

        // 用点击坐标反查点亮的版图，彻底避免 SDK 回传 overlay/annotation 对象身份错乱导致串区。
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleMapTap(_:)))
        tap.delegate = self
        mapView.addGestureRecognizer(tap)
    }

    /// 点击地图：优先由标注 didSelect 处理；这里只处理落在点亮版图内、但未命中标注的点击。
    @objc private func handleMapTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else { return }
        // 回放进行中：忽略手动点击，避免弹出照片墙打断镜头
        guard !playbackController.isActive else { return }
        let point = gesture.location(in: mapView)
        // 点在某个聚合标签附近时交给标注 didSelect 处理，避免坐标反查到重叠版图弹错区域
        for annotation in currentAnnotations {
            let annotationPoint = mapView.convert(annotation.coordinate, toPointTo: mapView)
            if hypot(annotationPoint.x - point.x, annotationPoint.y - point.y) <= 44 {
                return
            }
        }
        let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
        if let cluster = cluster(at: coordinate) {
            viewModel.selectCluster(cluster)
        }
    }

    /// 点在多边形内判定（射线法），命中任意一个版图环即返回该汇聚点。
    /// 后添加的版图优先判定，保证重叠时命中视觉上最上层的区域。
    private func cluster(at coordinate: CLLocationCoordinate2D) -> CityCluster? {
        for region in currentRegions.reversed() {
            for ring in region.rings where Self.contains(coordinate, in: ring) {
                return region.cluster
            }
        }
        return nil
    }

    private static func contains(_ point: CLLocationCoordinate2D,
                                 in ring: [CLLocationCoordinate2D]) -> Bool {
        guard ring.count >= 3 else { return false }
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let pi = ring[i], pj = ring[j]
            let intersect = ((pi.latitude > point.latitude) != (pj.latitude > point.latitude)) &&
                (point.longitude < (pj.longitude - pi.longitude) *
                    (point.latitude - pi.latitude) / (pj.latitude - pi.latitude) + pi.longitude)
            if intersect { inside.toggle() }
            j = i
        }
        return inside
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
            playback: playbackController,
            onOpenOfflineMap: { [weak self] in
                self?.presentOfflineMap()
            },
            onTogglePlayback: { [weak self] in
                self?.togglePlayback()
            },
            onPausePlayback: { [weak self] in
                self?.togglePlaybackPause()
            },
            onStopPlayback: { [weak self] in
                self?.stopPlayback()
            },
            onPlaybackSpeed: { [weak self] speed in
                self?.playbackController.speed = speed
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
        container.allowsBottomInteraction = { [weak self] in
            self?.playbackController.isActive ?? false
        }
        container.allowsFullscreenInteraction = { [weak self] in
            self?.playbackController.isPhotoPhase ?? false
        }
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(hosting.view)

        addChild(hosting)
        view.addSubview(container)
        hosting.didMove(toParent: self)
        overlayContainer = container
        overlayHosting = hosting

        // 回放控制坞：独立的 UIHostingController，Auto Layout 固定到安全区上方 96pt。
        // 关键：它不在 OverlayRootView 的 SwiftUI 视图树里，也不受全屏照片
        // ignoresSafeArea 的影响，因此画点/照片/轨迹三个阶段位置完全一致。
        let dock = PlaybackDockView(
            controller: playbackController,
            onPause: { [weak self] in self?.togglePlaybackPause() },
            onStop: { [weak self] in self?.stopPlayback() },
            onSpeed: { [weak self] speed in self?.playbackController.speed = speed }
        )
        let dockHosting = UIHostingController(rootView: dock)
        dockHosting.view.backgroundColor = .clear
        dockHosting.view.isOpaque = false
        dockHosting.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(dockHosting)
        view.addSubview(dockHosting.view)
        NSLayoutConstraint.activate([
            dockHosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            dockHosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            dockHosting.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                                                     constant: -96)
        ])
        dockHosting.didMove(toParent: self)
        dockHosting.view.isUserInteractionEnabled = false
        playbackDockHosting = dockHosting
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

        // 区域名显示开关单独订阅（combineLatest 最多支持 4 个 publisher）
        viewModel.$showRegionNames
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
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

        // 回放只在激活时让控制坞接收点击，其余时间完全穿透给地图
        playbackController.$isActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in
                self?.playbackDockHosting?.view.isUserInteractionEnabled = active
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
        currentPolygons.removeAll()
        currentRegions.removeAll()
        annotationClusterMap.removeAll()
        currentAnnotations.removeAll()
        // 点亮行政区版图（FR-11）：按当前聚合级别填充对应行政区的真实边界
        for cluster in clusters {
            let area = cluster.spots.first?.area
            var rings = BoundaryService.shared.rings(for: cluster.level,
                                                     name: cluster.name,
                                                     cityName: area?.city)
            // 边界缺失时逐级降级，保证直辖市/特别行政区也能点亮：
            // 本级 → 省级(按汇聚点名，可命中香港/北京等无市级数据的行政区)
            //      → 市级(按所在城市) → 省级(按所在省)
            if rings.isEmpty {
                rings = BoundaryService.shared.rings(for: .province, name: cluster.name)
            }
            if rings.isEmpty, let city = area?.city {
                rings = BoundaryService.shared.rings(for: .city, name: city)
            }
            if rings.isEmpty, let province = area?.province {
                rings = BoundaryService.shared.rings(for: .province, name: province)
            }
            // 记录版图归属，供点击坐标反查（不依赖 SDK 回传的对象身份）
            currentRegions.append((cluster: cluster, rings: rings))
            for ring in rings {
                var coordinates = ring
                guard let polygon = QPolygon(coordinates: &coordinates,
                                             count: UInt(coordinates.count)) else { continue }
                // 把汇聚点名字绑到版图的 userData（SDK 提供的自定义数据位），
                // 点击时按名字取汇聚点——不依赖对象地址，避免跨区串到同一个省。
                polygon.userData = cluster.name
                currentPolygons.append(polygon)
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

        // 聚合点（FR-02 / FR-03）：用户隐藏区域名时不添加名字标签，版图仍点亮、仍可点版图看照片
        if viewModel.showRegionNames {
            for cluster in clusters {
                let annotation = QPointAnnotation()
                annotation.coordinate = cluster.coordinate
                annotation.title = cluster.name
                annotation.subtitle = "\(cluster.count) 张照片"
                annotationClusterMap[ObjectIdentifier(annotation)] = cluster
                currentAnnotations.append(annotation)
                mapView.addAnnotation(annotation)
            }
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

    // MARK: - 足迹回放（FR-12）

    /// 计算回放时用于放大的版图坐标：沿用 renderMap 的降级顺序（本级→省级→市级→省级）
    private func playbackRings(for cluster: CityCluster) -> [[CLLocationCoordinate2D]] {
        let area = cluster.spots.first?.area
        var rings = BoundaryService.shared.rings(for: cluster.level,
                                                 name: cluster.name,
                                                 cityName: area?.city)
        if rings.isEmpty { rings = BoundaryService.shared.rings(for: .province, name: cluster.name) }
        if rings.isEmpty, let city = area?.city {
            rings = BoundaryService.shared.rings(for: .city, name: city)
        }
        if rings.isEmpty, let province = area?.province {
            rings = BoundaryService.shared.rings(for: .province, name: province)
        }
        return rings
    }

    /// 胶囊点击：未播放则开始，播放中则停止
    private func togglePlayback() {
        if playbackController.isActive {
            stopPlayback()
        } else {
            startPlayback()
        }
    }

    private func startPlayback() {
        let steps = PlaybackPlanBuilder.build(clusters: currentClusters,
                                              ringsFor: self.playbackRings(for:))
        guard !steps.isEmpty else {
            viewModel.errorMessage = "当前没有可回放的足迹点。"
            return
        }
        // 回放从「空白地图」开始：移除已画好的全部点、线、版图，随后按时间逐个画出
        clearMapForDrawing()
        playbackSteps = steps
        playbackIndex = 0
        playbackElapsed = 0
        playbackGeneration += 1
        playbackController.prepare(count: steps.count)
        enterPlaybackStep(at: 0)

        playbackLastTick = Date()
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.tickPlayback()
        }
    }

    /// 回放开始：把地图上已渲染的标注、轨迹线、点亮版图全部移除，得到一张空白地图。
    /// 只从地图移除视觉元素，currentClusters/currentSegments 等数据保留，结束时可完整恢复。
    private func clearMapForDrawing() {
        if let annotations = mapView.annotations { mapView.removeAnnotations(annotations) }
        if let overlays = mapView.overlays as? [QOverlay] { mapView.removeOverlays(overlays) }
        flowDots.removeAll()
        playbackDrawnAnnotations.removeAll()
        playbackDrawnPolygons.removeAll()
        playbackDrawnPolylines.removeAll()
        playbackTempAnnotations.removeAll()
        playbackGrowingPolyline = nil
        playbackCurrentArc = []
        playbackGrowingPointCount = 0
        playbackDot = nil
    }

    /// 累积画出一个汇聚点（橙色名字胶囊点）+ 点亮其行政区版图
    private func drawPlaybackPoint(_ stop: PlaybackStop) {
        // 版图点亮：与 renderMap 一致的橙色填充，随点一起出现
        for ring in playbackRings(for: stop.cluster) {
            var coordinates = ring
            guard let polygon = QPolygon(coordinates: &coordinates,
                                         count: UInt(coordinates.count)) else { continue }
            mapView.add(polygon)
            playbackDrawnPolygons.append(polygon)
        }
        // 汇聚点标注（复用普通点样式：名字胶囊 + 照片数），累积保留
        let annotation = QPointAnnotation()
        annotation.coordinate = stop.cluster.coordinate
        annotation.title = stop.cluster.name
        annotation.subtitle = "\(stop.photoCount) 张照片"
        mapView.addAnnotation(annotation)
        playbackDrawnAnnotations.append(annotation)
    }

    /// 暂停/继续：暂停时停掉定时器（保留当前镜头进度），继续时重置计时基准
    private func togglePlaybackPause() {
        guard playbackController.isActive else { return }
        playbackController.isPaused.toggle()
        if playbackController.isPaused {
            playbackTimer?.invalidate()
            playbackTimer = nil
        } else {
            playbackLastTick = Date()
            playbackTimer?.invalidate()
            playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                self?.tickPlayback()
            }
        }
    }

    private func stopPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        playbackGeneration += 1
        if let request = playbackPhotoRequest {
            PHImageManager.default().cancelImageRequest(request)
            playbackPhotoRequest = nil
        }
        clearPlaybackAnnotations()
        // 移除尚未固化的生长线（中途停止时）
        if let growing = playbackGrowingPolyline {
            mapView.removeOverlays([growing])
            playbackGrowingPolyline = nil
        }
        playbackGrowingPointCount = 0
        // 回放开始时清空了地图，结束后重新渲染出完整的点、轨迹与版图
        renderMap()
        playbackController.reset()
        // 回放结束恢复到全部汇聚点的总览视野
        if !currentClusters.isEmpty {
            fitAllClustersInView(currentClusters)
        }
    }

    /// 每个镜头进入时的一次性布置：镜头范围、标签、照片/跳转点
    private func enterPlaybackStep(at index: Int) {
        guard index < playbackSteps.count else { return }
        clearPlaybackAnnotations()
        playbackElapsed = 0
        let step = playbackSteps[index]
        switch step {
        case .point(let stop):
            // 【先画一个点】累积画出汇聚点标注并点亮其版图，切镜头时保留
            playbackController.setPhotoPhase(false)
            playbackController.setPhoto(nil)
            drawPlaybackPoint(stop)
            // 放大到容下该汇聚点（版图外接矩形）；底部只留紧凑控制条的高度，让版图与点居中可见
            fitCoordinates(stop.frameCoordinates, minimumSpan: 0.02,
                           edge: UIEdgeInsets(top: 150, left: 40, bottom: 220, right: 40))
            // 时间标签：只显示拍摄时间，浮在累积点胶囊的上方，避免重叠
            let label = PlaybackLabelAnnotation()
            label.coordinate = stop.cluster.coordinate
            label.title = PlaybackController.timeText(stop.date)
            playbackTempAnnotations.append(label)
            mapView.addAnnotation(label)
            playbackController.update(stepIndex: index, progress: 0,
                                      caption: "\(stop.name) · \(PlaybackController.timeText(stop.date)) · \(stop.photoCount)张")

        case .photo(let stop):
            // 【照片全屏】铺满屏展示该汇聚点时间最早的一张照片
            let generation = playbackGeneration
            playbackController.setPhoto(nil)
            playbackController.setPhotoPhase(true,
                                              dateText: "\(stop.name) · \(PlaybackController.timeText(stop.date))")
            if let spot = stop.representativePhoto {
                playbackPhotoRequest = PhotoLibraryService.shared.requestThumbnail(
                    for: spot.id,
                    targetSize: CGSize(width: 1400, height: 1400)
                ) { [weak self] image in
                    guard let self, generation == self.playbackGeneration else { return }
                    Task { @MainActor in self.playbackController.setPhoto(image) }
                }
            }
            playbackController.update(stepIndex: index, progress: 0,
                                      caption: "\(stop.name) · \(PlaybackController.timeText(stop.date))")

        case .transit(let from, let to):
            // 【再画一根线】缩小到容下这段轨迹，随后由 tick 逐帧把弧线画出来
            playbackController.setPhotoPhase(false)
            playbackController.setPhoto(nil)
            let arc = RootViewController.arcPoints(from: from.cluster.coordinate,
                                                   to: to.cluster.coordinate)
            fitCoordinates(arc, minimumSpan: 0.04,
                           edge: UIEdgeInsets(top: 150, left: 40, bottom: 220, right: 40))

            // 轨迹镜头：在地图上明确标出起点与终点两个圆点（之前只有一个流动光点，
            // 两端汇聚点标注又可能不在镜头内，用户看不到「两个点」）。
            let start = PlaybackEndpointAnnotation()
            start.coordinate = from.cluster.coordinate
            let end = PlaybackEndpointAnnotation()
            end.coordinate = to.cluster.coordinate
            playbackTempAnnotations.append(start)
            playbackTempAnnotations.append(end)
            mapView.addAnnotation(start)
            mapView.addAnnotation(end)

            // 流动光点跟着线走：始终位于当前已画出线段的末端
            let dot = FlowDotAnnotation()
            dot.path = arc
            dot.progress = 0
            dot.secondsPerLap = 1   // 播放时由 tick 直接按镜头进度推进，不用循环动画
            dot.coordinate = from.cluster.coordinate
            playbackDot = dot
            playbackTempAnnotations.append(dot)
            mapView.addAnnotation(dot)

            // 从空线开始，随 playhead 逐段画出这条弧线
            playbackCurrentArc = arc
            playbackGrowingPointCount = 0
            if let old = playbackGrowingPolyline {
                mapView.removeOverlays([old])
                playbackGrowingPolyline = nil
            }
            playbackController.update(stepIndex: index, progress: 0,
                                      caption: "\(from.name) → \(to.name)")
        }
    }

    /// 按播放进度把当前弧线逐段画出来：只保留从起点到当前位置的一段线，
    /// 每跨过一个采样点才重建一次 overlay（节流），光点停在线的末端。
    private func drawGrowingLine(progress: Double) {
        let arc = playbackCurrentArc
        guard arc.count >= 2 else { return }
        // 画到 [2, arc.count] 个点；progress=0 时至少画出起点到第一个采样点的一小段
        let targetCount = max(2, Int((Double(arc.count - 1) * progress).rounded(.up)) + 1)
        let clamped = min(targetCount, arc.count)
        guard clamped != playbackGrowingPointCount else { return }

        if let old = playbackGrowingPolyline {
            mapView.removeOverlays([old])
            playbackGrowingPolyline = nil
        }
        var coords = Array(arc.prefix(clamped))
        guard let line = QPolyline(coordinates: &coords, count: UInt(coords.count)) else { return }
        mapView.add(line)
        playbackGrowingPolyline = line
        playbackGrowingPointCount = clamped
    }

    /// transit 段结束时，把生长线固化到累积集合，避免被下一次 clearPlaybackAnnotations 误移除
    private func commitGrowingLine() {
        if let line = playbackGrowingPolyline {
            playbackDrawnPolylines.append(line)
            playbackGrowingPolyline = nil
        }
        playbackGrowingPointCount = 0
    }

    /// 定时器每帧推进：更新进度、轨迹点位置，到时长末尾切到下一镜头
    private func tickPlayback() {
        guard playbackController.isActive, !playbackController.isPaused else { return }
        guard playbackIndex < playbackSteps.count else { return }
        let now = Date()
        let dt = now.timeIntervalSince(playbackLastTick)
        playbackLastTick = now
        playbackElapsed += dt * playbackController.speed

        let step = playbackSteps[playbackIndex]
        let duration = step.duration
        let progress = min(playbackElapsed / duration, 1)

        if case .transit = step {
            // 线随播放进度逐段画出，光点停在当前线段的末端
            drawGrowingLine(progress: progress)
            if let dot = playbackDot {
                dot.progress = progress
                let path = dot.path
                if path.count >= 2 {
                    let scaled = progress * Double(path.count - 1)
                    let i = Int(scaled)
                    let frac = scaled - Double(i)
                    let a = path[i]
                    let b = path[min(i + 1, path.count - 1)]
                    dot.coordinate = CLLocationCoordinate2D(
                        latitude: a.latitude + (b.latitude - a.latitude) * frac,
                        longitude: a.longitude + (b.longitude - a.longitude) * frac
                    )
                }
            }
        }
        playbackController.update(stepIndex: playbackIndex, progress: progress,
                                  caption: playbackController.caption)

        if progress >= 1 {
            // 这段轨迹已画完，固化到累积集合，后续镜头切换保留
            if case .transit = step { commitGrowingLine() }
            let next = playbackIndex + 1
            if next < playbackSteps.count {
                enterPlaybackStep(at: next)
                playbackIndex = next
            } else {
                stopPlayback()
            }
        }
    }

    /// 清理回放期间临时添加的标注（标签、跳转点）
    private func clearPlaybackAnnotations() {
        let extras = playbackTempAnnotations.filter { $0 !== playbackDot }
        if let dot = playbackDot {
            mapView.removeAnnotation(dot)
            playbackDot = nil
        }
        if !extras.isEmpty { mapView.removeAnnotations(extras) }
        playbackTempAnnotations.removeAll()
    }

    /// 把一组坐标的外接矩形适配到可视区（回放镜头用）
    private func fitCoordinates(_ coordinates: [CLLocationCoordinate2D],
                                minimumSpan: Double,
                                edge: UIEdgeInsets) {
        let valid = coordinates.filter {
            CLLocationCoordinate2DIsValid($0) &&
            abs($0.latitude) <= 90 && abs($0.longitude) <= 180
        }
        guard !valid.isEmpty else { return }
        let lats = valid.map(\.latitude), lons = valid.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                             longitude: (minLon + maxLon) / 2)
        let latSpan = max((maxLat - minLat) * 1.4, minimumSpan)
        let lonSpan = max((maxLon - minLon) * 1.4, minimumSpan)
        let region = QCoordinateRegion(center: center,
                                       span: QCoordinateSpan(latitudeDelta: latSpan,
                                                             longitudeDelta: lonSpan))
        mapView.setRegion(region, edgePadding: edge, animated: true)
    }

    // MARK: - 弹窗
    private func presentCityPhotos(_ cluster: CityCluster) {
        // 点击标注时手势与标注回调可能同时命中，防止重复弹出照片墙
        guard presentedViewController == nil else { return }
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

    /// 自定义聚合标记样式：一个胶囊标签同时显示「行政区名字 + 照片数」，点击展开照片
    func mapView(_ mapView: QMapView, viewFor annotation: QAnnotation) -> QAnnotationView? {
        // 回放标签：区域名 + 时间，独立的橙色胶囊样式
        if let label = annotation as? PlaybackLabelAnnotation {
            let identifier = "PlaybackLabel"
            var view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
            if view == nil {
                view = QAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            }
            view?.annotation = annotation
            view?.canShowCallout = false
            // 时间胶囊上移，浮在累积汇聚点胶囊的上方，避免两者重叠
            view?.centerOffset = CGPoint(x: 0, y: -24)
            view?.image = PlaybackLabelRenderer.image(text: label.title() ?? "")
            return view
        }
        // 轨迹镜头起终点：地图上醒目的橙色圆点，不参与点击展开照片
        if annotation is PlaybackEndpointAnnotation {
            let identifier = "PlaybackEndpoint"
            var view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
            if view == nil {
                view = QAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            }
            view?.annotation = annotation
            view?.canShowCallout = false
            view?.image = PlaybackEndpointRenderer.image
            return view
        }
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
        // 保留 callout 以确保didSelect 点击链路稳定；标签自身已显示名字与照片数
        view?.canShowCallout = true
        view?.centerOffset = .zero

        let pinTitle = point.title() ?? ""
        let cluster = clusterLookup[pinTitle]
        let count = cluster?.count ?? 0
        // 名字取当前聚合级别对应的行政区名；与点亮版图一致，区级用所在城市
        let name = cluster?.name ?? pinTitle
        // 去掉小旗：区域名在前、照片数在后，放在同一个胶囊标签里
        view?.image = ClusterLabelRenderer.image(name: name, count: count)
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

    /// 点击聚合点 → 展开城市照片。
    /// 用 annotation 对象地址直连汇聚点，不用 title 字符串查表（复用时 title 会错位串省）。
    func mapView(_ mapView: QMapView, didSelect view: QAnnotationView) {
        guard let annotation = view.annotation else { return }
        if let cluster = annotationClusterMap[ObjectIdentifier(annotation)] {
            viewModel.selectCluster(cluster)
        }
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

// MARK: - UIGestureRecognizerDelegate
extension RootViewController: UIGestureRecognizerDelegate {
    // 让点击手势与地图自带的平移/缩放/标注点击手势共存，不吞掉 SDK 事件
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
}

/// 覆盖层容器：裁剪命中测试区域，让地图区域的手势穿透到底下的 QMapView。
/// 顶部控制区（标题栏 + 一行三个图标下拉框）正常接收点击。
private final class OverlayContainerView: UIView {
    /// 回放进行中时放行底部控制卡片的点击；其余时间底部区域穿透给地图
    var allowsBottomInteraction: (() -> Bool)?
    /// 照片全屏阶段：整个屏幕交给 SwiftUI 全屏视图处理（点击暂停、控制按钮）
    var allowsFullscreenInteraction: (() -> Bool)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event) else { return nil }

        // 照片全屏阶段：整屏接收点击
        if allowsFullscreenInteraction?() == true {
            return super.hitTest(point, with: event)
        }

        // 顶部控制区：状态栏以下约 110pt（标题栏 + 一排三个图标下拉框 + 回放胶囊）
        let safeTop = window?.safeAreaInsets.top ?? 0
        if point.y <= safeTop + 110 {
            return super.hitTest(point, with: event)
        }

        // 回放进行中：底部回放卡片（约 420pt 高）需要接收暂停/停止/倍速点击
        if allowsBottomInteraction?() == true,
           point.y >= bounds.height - 440 {
            return super.hitTest(point, with: event)
        }

        // 其余地图区域：返回 nil，让事件穿透给地图。
        return nil
    }
}

/// 回放标签标注：显示「区域名 · 时间」，点击不展开照片
private final class PlaybackLabelAnnotation: QPointAnnotation {}

/// 轨迹镜头起点/终点标注：地图上醒目的橙色圆点，点击不展开照片
private final class PlaybackEndpointAnnotation: QPointAnnotation {}

/// 动线光点标注：记录该光点所在弧线的采样点路径与动画进度，点击时不展开照片
private final class FlowDotAnnotation: QPointAnnotation {
    var path: [CLLocationCoordinate2D] = []   // 所在弧线的采样点，光点沿此路径插值流动
    var progress: Double = 0                  // 0→1，循环
    var secondsPerLap: TimeInterval = 3
}

/// 用 Core Graphics 生成轨迹镜头起终点的大橙色圆点（白边 + 橙色实心 + 内圈）
private enum PlaybackEndpointRenderer {
    static let image: UIImage = {
        let size = CGSize(width: 30, height: 30)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            UIColor.systemOrange.withAlphaComponent(0.22).setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 30, height: 30)).fill()
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 3, y: 3, width: 24, height: 24)).fill()
            UIColor.systemOrange.setFill()
            UIBezierPath(ovalIn: CGRect(x: 5, y: 5, width: 20, height: 20)).fill()
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 11, y: 11, width: 8, height: 8)).fill()
        }
    }()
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

/// 用 Core Graphics 生成回放标签胶囊：橙底白字的「区域名 · 时间」
private enum PlaybackLabelRenderer {
    static func image(text: String) -> UIImage {
        let font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        let ns = NSString(string: text)
        let textSize = ns.size(withAttributes: [.font: font])
        let padX: CGFloat = 10
        let h: CGFloat = 26
        let w = textSize.width + padX * 2
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))
        return renderer.image { _ in
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            UIColor.systemOrange.withAlphaComponent(0.92).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: h / 2).fill()
            UIColor.white.setFill()
            ns.draw(at: CGPoint(x: padX, y: (h - textSize.height) / 2),
                    withAttributes: [.font: font, .foregroundColor: UIColor.white])
        }
    }
}

/// 用 Core Graphics 生成「行政区名字 + 照片数」单个胶囊标签（去掉小旗）。
/// 名字在前、照片数在后，点击整个标签即可展开照片墙。
private enum ClusterLabelRenderer {
    private static let pillH: CGFloat = 22

    static func image(name: String, count: Int) -> UIImage {
        let nameFont = UIFont.systemFont(ofSize: 11, weight: .semibold)
        let countFont = UIFont.systemFont(ofSize: 11, weight: .bold)
        let nameNSString = NSString(string: name)
        let countNSString = NSString(string: "\(count)张")
        let nameSize = nameNSString.size(withAttributes: [.font: nameFont])
        let countSize = countNSString.size(withAttributes: [.font: countFont])
        let padX: CGFloat = 9
        let gap: CGFloat = 5
        let canvasW = nameSize.width + gap + countSize.width + padX * 2
        let size = CGSize(width: canvasW, height: pillH)

        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            // 胶囊标签：半透明白底 + 橙色描边，地图底图可透出
            let pillRect = CGRect(x: 0, y: 0, width: canvasW, height: pillH)
            UIColor.white.withAlphaComponent(0.55).setFill()
            UIBezierPath(roundedRect: pillRect, cornerRadius: pillH / 2).fill()
            UIColor.systemOrange.withAlphaComponent(0.85).setStroke()
            let border = UIBezierPath(roundedRect: pillRect, cornerRadius: pillH / 2)
            border.lineWidth = 1
            border.stroke()

            // 名字（深色）在前
            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: nameFont, .foregroundColor: UIColor.darkText
            ]
            nameNSString.draw(at: CGPoint(x: padX, y: (pillH - nameSize.height) / 2),
                              withAttributes: nameAttrs)
            // 照片数（品牌橙）在后
            let countAttrs: [NSAttributedString.Key: Any] = [
                .font: countFont, .foregroundColor: UIColor.systemOrange
            ]
            countNSString.draw(at: CGPoint(x: padX + nameSize.width + gap,
                                           y: (pillH - countSize.height) / 2),
                               withAttributes: countAttrs)
        }
    }
}
