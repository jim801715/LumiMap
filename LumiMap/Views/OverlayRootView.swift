//
//  OverlayRootView.swift
//  LumiMap
//
//  覆盖在地图之上的纯 SwiftUI 控制层。
//  视图树里没有任何 UIViewRepresentable / UIViewControllerRepresentable，
//  因此不会触发 iOS 18 上 SwiftUI PlatformViewHost 的框架层崩溃。
//  由 RootViewController 通过 UIHostingController 承载。
//

import SwiftUI

struct OverlayRootView: View {
    @ObservedObject var viewModel: MapViewModel
    let onOpenOfflineMap: () -> Void

    var body: some View {
        // 点击区域由 UIKit 层的 OverlayContainerView 裁剪：
        // 顶部控制区交给 SwiftUI 响应，其余区域穿透到底下的 QMapView。
        // 注意：不要在父层用 .allowsHitTesting(false)，它会禁用整棵子树的点击，
        // 即使子控件再设 .allowsHitTesting(true) 也不会生效。
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                titleBar
                TimeFilterView(filter: $viewModel.timeFilter, years: viewModel.availableYears)
                    .background(Color(.systemBackground).opacity(0.95))
                // 地图诊断状态（排查底图空白，正式版可移除）
                Text(viewModel.mapDiagnostic)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.systemBackground).opacity(0.9))
                Spacer()
                statsBar
            }

            if viewModel.isLoading {
                loadingOverlay
            }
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
        .alert("提示", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("知道了") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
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
                onOpenOfflineMap()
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
            Color.black.opacity(0.3)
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
