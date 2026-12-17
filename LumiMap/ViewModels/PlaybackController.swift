//
//  PlaybackController.swift
//  LumiMap
//
//  足迹回放的界面状态（FR-12）。真正的镜头/定时器驱动在 RootViewController，
//  这里只保存 SwiftUI 浮层需要展示的状态，避免污染 MapViewModel。
//

import Foundation
import Combine
import UIKit

@MainActor
final class PlaybackController: ObservableObject {

    @Published var isActive = false          // 是否处于回放模式（浮层显示）
    @Published var isPaused = false          // 是否暂停
    @Published var stepIndex = 0             // 当前镜头序号（0-based）
    @Published var stepCount = 0             // 总镜头数
    @Published var speed: Double = 1.0       // 播放倍速：0.5 / 1 / 2
    @Published var progress: Double = 0      // 当前镜头内进度 0~1
    @Published var caption = ""              // 镜头说明：区域名 · 时间
    @Published var photo: UIImage?           // 全屏展示的照片
    @Published var isPhotoPhase = false      // 当前是否为「照片全屏」阶段
    @Published var photoDateText = ""        // 全屏照片上的拍摄时间

    var canPlay: Bool { stepCount > 0 }

    func prepare(count: Int) {
        stepCount = count
        stepIndex = 0
        progress = 0
        isPaused = false
        caption = ""
        photo = nil
        isPhotoPhase = false
        photoDateText = ""
        isActive = count > 0
    }

    func update(stepIndex: Int, progress: Double, caption: String) {
        self.stepIndex = stepIndex
        self.progress = progress
        self.caption = caption
    }

    func setPhoto(_ image: UIImage?) { photo = image }

    /// 进入/退出照片全屏阶段
    func setPhotoPhase(_ active: Bool, dateText: String = "") {
        isPhotoPhase = active
        photoDateText = dateText
    }

    func reset() {
        isActive = false
        isPaused = false
        stepIndex = 0
        stepCount = 0
        progress = 0
        caption = ""
        photo = nil
        isPhotoPhase = false
        photoDateText = ""
    }

    /// 格式化镜头时间：2024年3月
    static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy年M月"
        return formatter.string(from: date)
    }
}
