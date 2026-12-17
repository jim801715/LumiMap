//
//  PlaybackOverlayView.swift
//  LumiMap
//
//  足迹回放浮层（FR-12）：像视频一样的播放控制卡片。
//  汇聚点镜头展示一张代表照片 + 区域名时间；轨迹镜头展示跳转提示。
//  控制条：播放/暂停、停止、倍速、进度。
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
        // 关键：不要按 canPlay 禁用胶囊。canPlay 依赖 stepCount，而 stepCount 只有点击播放后
        // 执行 prepare() 才会 > 0；一旦禁用就成了「永远点不了」的死锁。
        // 保持任何时候都可点击，由 startPlayback() 判断是否真的有可回放数据并给出提示。
        .accessibilityLabel(controller.isActive ? "停止回放" : "播放足迹回放")
    }
}

/// 回放浮层：照片/跳转画面 + 底部控制条
struct PlaybackOverlayView: View {
    @ObservedObject var controller: PlaybackController
    let onPause: () -> Void
    let onStop: () -> Void
    let onSpeed: (Double) -> Void

    var body: some View {
        VStack {
            Spacer()
            if controller.isActive {
                card
                    .padding(.horizontal, 20)
                    .padding(.bottom, 96)   // 让开底部统计栏
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: controller.isActive)
    }

    private var card: some View {
        VStack(spacing: 12) {
            // 画面区：汇聚点显示照片，轨迹段显示跳转动画提示
            ZStack {
                if let image = controller.photo {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                        .clipped()
                        .cornerRadius(12)
                } else {
                    transitScene
                        .frame(height: 220)
                }

                // 顶部序号 + 时间说明
                VStack {
                    HStack {
                        Text("\(controller.stepIndex + 1) / \(controller.stepCount)")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                        Spacer()
                    }
                    Spacer()
                    if !controller.caption.isEmpty {
                        Text(controller.caption)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 8)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(10)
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
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(CapsulePalette.tint.opacity(0.25), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }

    /// 轨迹段镜头：光点沿弧线从左跳到右
    private var transitScene: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(CapsulePalette.tint.opacity(0.08))
            Path { path in
                let w: CGFloat = 260, h: CGFloat = 90
                path.move(to: CGPoint(x: (390 - w) / 2, y: 150))
                path.addCurve(to: CGPoint(x: (390 + w) / 2, y: 150),
                              control1: CGPoint(x: 150, y: 150 - h),
                              control2: CGPoint(x: 240, y: 150 - h))
            }
            .stroke(CapsulePalette.tint.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
        }
        .overlay(
            Image(systemName: "paperplane.fill")
                .font(.title2)
                .foregroundStyle(CapsulePalette.tint)
                .offset(x: -130 + 260 * CGFloat(controller.progress),
                        y: -40 * sin(CGFloat(controller.progress) * .pi))
        )
    }

    private func nextSpeed() -> Double {
        switch controller.speed {
        case 0.5: return 1.0
        case 1.0: return 2.0
        default: return 0.5
        }
    }
}
