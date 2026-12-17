//
//  PlaybackOverlayView.swift
//  LumiMap
//
//  足迹回放浮层（FR-13）：底部紧凑控制条。
//  刻意不做大卡片——回放时地图本身必须可见：
//    - 汇聚点镜头：地图放大到该行政区版图，地图上显示汇聚点与「区域名 · 时间」标签
//    - 轨迹镜头：地图缩到两点范围，地图上显示起点/终点两个圆点，光点沿真实弧线跳
//  控制条只占屏幕底部一小条：小照片缩略图 + 序号/说明 + 进度 + 播放/倍速/停止。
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

/// 回放底部紧凑控制条：不遮挡地图，地图上的汇聚点/轨迹点始终可见
struct PlaybackOverlayView: View {
    @ObservedObject var controller: PlaybackController
    let onPause: () -> Void
    let onStop: () -> Void
    let onSpeed: (Double) -> Void

    var body: some View {
        VStack {
            Spacer()
            if controller.isActive {
                controlBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 96)   // 让开底部统计栏
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: controller.isActive)
    }

    private var controlBar: some View {
        VStack(spacing: 10) {
            // 顶部信息行：小照片缩略图（汇聚点镜头显示真实照片）+ 序号 + 说明
            HStack(spacing: 10) {
                if let image = controller.photo {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipped()
                        .cornerRadius(8)
                } else {
                    // 轨迹段镜头：地图上已在放真实弧线与光点，这里只放一个小图标提示
                    Image(systemName: "paperplane.fill")
                        .font(.title3)
                        .foregroundStyle(CapsulePalette.tint)
                        .frame(width: 48, height: 48)
                        .background(CapsulePalette.tint.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 8))
                }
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

            // 进度条
            ProgressView(value: Double(controller.stepIndex) + controller.progress,
                         total: Double(max(controller.stepCount, 1)))
                .progressViewStyle(.linear)
                .tint(CapsulePalette.tint)

            // 控制条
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
