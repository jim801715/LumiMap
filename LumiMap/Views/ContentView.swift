//
//  ContentView.swift
//  LumiMap
//
//  主界面：地图 + 时间筛选 + 城市聚合照片墙
//

import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = MapViewModel()
    @State private var showOfflineMap = false

    var body: some View {
        ZStack {
            // 地图层
            mapLayer

            // 顶部控制层
            VStack(spacing: 0) {
                titleBar
                TimeFilterView(filter: $viewModel.timeFilter, years: viewModel.availableYears)
                    .background(Color(.systemBackground).opacity(0.95))
                Spacer()
                statsBar
            }
            .disabled(viewModel.isLoading)

            // 加载遮罩
            if viewModel.isLoading {
                loadingOverlay
            }
        }
        .sheet(item: $viewModel.selectedCluster) { cluster in
            CityPhotosView(cluster: cluster) {
                viewModel.selectedCluster = nil
            }
        }
        .sheet(isPresented: $showOfflineMap) {
            OfflineMapView()
        }
        .alert("需要相册权限", isPresented: $viewModel.showPermissionAlert) {
            Button("去设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("拾光地图需要读取照片的拍摄地点与时间，请在系统设置中开启相册访问权限。照片不会上传。")
        }
        .alert("提示", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("知道了") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task {
            await viewModel.loadSpots()
        }
    }

    // MARK: - 子视图

    private var mapLayer: some View {
        MapView(
            clusters: viewModel.clusters,
            trackSegments: viewModel.trackSegments(),
            center: viewModel.mapCenter,
            onClusterTap: { cluster in
                viewModel.selectCluster(cluster)
            }
        )
        // 不从 SwiftUI 侧对 representable 加 ignoresSafeArea：
        // iOS 18 上该组合会触发 PlatformViewHost 布局崩溃（见 MapView.swift 注释）。
        // 地图铺满由 MapViewController 内部处理。
    }

    private var titleBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("拾光地图")
                    .font(.title2.bold())
                Text("照片记得，你走过的地方。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showOfflineMap = true
            } label: {
                Image(systemName: "square.and.arrow.down.on.sphere")
                    .font(.title3)
                    .foregroundStyle(.blue)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("离线地图")
        }
        .padding()
        .background(Color(.systemBackground).opacity(0.95))
    }

    private var statsBar: some View {
        HStack(spacing: 24) {
            statItem(value: viewModel.filteredSpots.count, label: "张照片")
            statItem(value: viewModel.clusters.count, label: "个城市")
            statItem(value: viewModel.trackSegments().count, label: "段轨迹")
        }
        .padding()
        .background(.regularMaterial, in: Capsule())
        .padding()
    }

    private func statItem(value: Int, label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.headline)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView(value: viewModel.progress)
                    .progressViewStyle(.linear)
                    .frame(width: 200)
                Text("正在整理你的足迹… \(Int(viewModel.progress * 100))%")
                    .font(.subheadline)
                    .foregroundStyle(.white)
            }
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

#Preview {
    ContentView()
}
