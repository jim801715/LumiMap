//
//  ClusterLevelView.swift
//  LumiMap
//
//  聚合级别图标下拉框（FR-02）：国家 / 省 / 市 / 区，默认「省」。
//  纯图标按钮样式（只有一个图标，无箭头、无文字），与时间、隐藏下拉框排成一行。
//  每个图标各自带一个独立的半透明圆形悬浮背景，不共用整排灰色卡片。
//  配色与地图点亮版图一致：橙色图标，菜单文字同为橙色。
//

import SwiftUI

/// 图标配色与字号：与地图点亮版图（UIColor.systemOrange）保持一致
enum CapsulePalette {
    static let tint = Color.orange              // 图标 / 菜单文字 / 圆形描边
    static let menuFont = Font.system(size: 11) // 下拉菜单选项字号（比 footnote 再小）
    static let circleSize: CGFloat = 42         // 每个悬浮圆圈的直径
}

/// 单个橙色图标按钮：自带独立的半透明圆形背景，无箭头、无文字。
/// 三个控制下拉框共用此样式，但各自成圆、互不相连。
/// 下拉菜单内的文字由 .tint 统一着色为橙色，与图标匹配。
struct IconCapsuleMenu<MenuContent: View>: View {
    let systemImage: String
    let accessibilityLabel: String
    let menuContent: MenuContent

    init(systemImage: String, accessibilityLabel: String,
         @ViewBuilder menuContent: () -> MenuContent) {
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
        self.menuContent = menuContent()
    }

    var body: some View {
        Menu {
            menuContent
                .font(CapsulePalette.menuFont)   // 菜单选项统一 11pt，避免下拉菜单字体过大
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(CapsulePalette.tint)
                .frame(width: CapsulePalette.circleSize, height: CapsulePalette.circleSize)
                // 每个按钮独立的悬浮圆圈：毛玻璃底 + 极淡橙色晕染 + 橙色细描边
                .background(
                    ZStack {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(CapsulePalette.tint.opacity(0.12))
                    }
                )
                .overlay(
                    Circle().strokeBorder(CapsulePalette.tint.opacity(0.35), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .tint(CapsulePalette.tint)   // 下拉菜单选项文字 / 勾选标记均为橙色
        .accessibilityLabel(accessibilityLabel)
    }
}

struct ClusterLevelView: View {
    @Binding var level: ClusterLevel

    var body: some View {
        IconCapsuleMenu(systemImage: "square.grid.2x2",
                        accessibilityLabel: "聚合级别：\(level.rawValue)，点击选择") {
            ForEach(ClusterLevel.allCases) { item in
                Button {
                    level = item
                } label: {
                    if level == item {
                        Label(item.rawValue, systemImage: "checkmark").font(CapsulePalette.menuFont)
                    } else {
                        Text(item.rawValue).font(CapsulePalette.menuFont)
                    }
                }
                .foregroundStyle(CapsulePalette.tint)
            }
        }
    }
}
