//
//  PlaybackOverlayView.swift
//  LumiMap
//
//  足迹回放浮层（FR-13）。节奏为「画点 → 全屏照片 → 画轨迹」循环：
//    - 画点/轨迹镜头：只显示底部紧凑控制条，地图本身必须可见（汇聚点与轨迹起终点在地图上）。
//    - 全屏照片镜头：照片铺满整屏展示，像看视频里的一张照片；暂停/倍速/停止仍可用。
//

import SwiftUI

/// 第四个胶囊：足迹回放播放按钮，样式与其余三个悬浮圆圈一致
struct PlaybackCapsule: View {
    @ObservedObject var controller: PlaybackController
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            Image(systemName: controller.isActive ? "stop.fill" : "play.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(CapsulePalette.tint)
                .frame(width: CapsulePalette.circleSize, height: CapsulePalette.circleSize)
                .background(
                    ZStack {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(CapsulePalette.tint.opacity(controller.isActive ? 0.24 : 0.12))
                    }
                )
                .overlay(
                    Circle().strokeBorder(CapsulePalette.tint.opacity(0.35), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        // 不要按 canPlay 禁用：canPlay 依赖 stepCount，只有点击后 prepare() 才 > 0，
        // 禁用会变成「永远点不了」的死锁。由 startPlayback() 判断数据并提示。
        .accessibilityLabel(controller.isActive ? "停止回放" : "播放足迹回放")
    }
}

/// 回放浮层：只负责「照片阶段」的全屏画面。
/// 控制坞已经拆到 PlaybackDockView，由 RootViewController 用独立的
/// UIHostingController 以 Auto Layout 固定到屏幕底部，不参与本浮层的布局，
/// 因此全屏照片出现/消失不会改变控制坞坐标系，暂停按钮完全固定不动。
struct PlaybackOverlayView: View {
    @ObservedObject var controller: PlaybackController
    let onPause: () -> Void

    var body: some View {
        ZStack {
            if controller.isActive && controller.isPhotoPhase {
                fullscreenPhoto
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: controller.isPhotoPhase)
        .animation(.easeInOut(duration: 0.25), value: controller.isActive)
    }

    // MARK: - 全屏照片阶段

    private var fullscreenPhoto: some View {
        ZStack {
            // 黑色底（仅作兜底）
            Color.black.ignoresSafeArea()
            if let image = controller.photo {
                // 底层：同一张照片放大模糊铺满，填补完整显示留下的空白区域。
                // 放大 1.1 倍避免模糊后边缘露出黑底；压暗一点让上层原图更突出。
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: screenWidth, height: screenHeight)
                    .clipped()
                    .scaleEffect(1.1)
                    .blur(radius: 28)
                    .overlay(Color.black.opacity(0.3))
                    .ignoresSafeArea()

                // 上层：整张照片完整显示（scaleToFit）。
                // 横图不再被裁掉左右两侧，竖图本就接近满屏，模糊底几乎不可见。
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: screenWidth, height: screenHeight)
                    .ignoresSafeArea()
            } else {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.4)
            }

            // 点击照片区域：暂停 / 继续（控制坞层级更高，点击不穿透）
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: onPause)

            // 顶部信息（渐变遮罩，不拦截点击）。底部控制已移到共用 controlDock。
            VStack {
                VStack(spacing: 4) {
                    Text("\(controller.stepIndex + 1) / \(controller.stepCount)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Text(controller.photoDateText.isEmpty ? controller.caption : controller.photoDateText)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 56)
                .padding(.bottom, 18)
                .background(
                    LinearGradient(colors: [.black.opacity(0.55), .clear],
                                   startPoint: .top, endPoint: .bottom)
                )
                Spacer()
            }
            .allowsHitTesting(false)
        }
        .frame(width: screenWidth, height: screenHeight)
        .ignoresSafeArea()
    }

    private var screenWidth: CGFloat { UIScreen.main.bounds.width }
    private var screenHeight: CGFloat { UIScreen.main.bounds.height }
}

/// 回放控制坞：由 RootViewController 用独立 UIHostingController 固定到屏幕底部，
/// 不参与全屏照片浮层的布局。UIKit Auto Layout 的约束在照片阶段不会变化，
/// 所以暂停/倍速/停止按钮的位置绝对固定，不会有「上下跑」的视觉跳动。
struct PlaybackDockView: View {
    @ObservedObject var controller: PlaybackController
    let onPause: () -> Void
    let onStop: () -> Void
    let onSpeed: (Double) -> Void

    var body: some View {
        controlBar
            .opacity(controller.isActive ? 1 : 0)
            .allowsHitTesting(controller.isActive)
            .animation(.easeInOut(duration: 0.2), value: controller.isActive)
    }

    private var controlBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "paperplane.fill")
                    .font(.title3)
                    .foregroundStyle(CapsulePalette.tint)
                    .frame(width: 48, height: 48)
                    .background(CapsulePalette.tint.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(controller.stepIndex + 1) / \(controller.stepCount)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(controller.caption.isEmpty ? "足迹回放" : controller.caption)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                Spacer()
            }

            ProgressView(value: Double(controller.stepIndex) + controller.progress,
                         total: Double(max(controller.stepCount, 1)))
                .progressViewStyle(.linear)
                .tint(CapsulePalette.tint)

            HStack(spacing: 20) {
                Button {
                    onPause()
                } label: {
                    Image(systemName: controller.isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.title2)
                        .foregroundStyle(CapsulePalette.tint)
                }
                Button {
                    onSpeed(nextSpeed())
                } label: {
                    Text("\(controller.speed, specifier: "%.1f")×")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CapsulePalette.tint)
                        .frame(minWidth: 44)
                }
                Button("停止") { onStop() }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(CapsulePalette.tint.opacity(0.25), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }

    private func nextSpeed() -> Double {
        switch controller.speed {
        case 0.5: return 1.0
        case 1.0: return 2.0
        default: return 0.5
        }
    }
}
