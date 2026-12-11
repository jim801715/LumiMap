//
//  ClusterLevelView.swift
//  LumiMap
//
//  聚合级别图标下拉框（FR-02）：国家 / 省 / 市 / 区，默认「市」。
//  纯图标胶囊样式（图标 + 下拉箭头，无文字），与时间、隐藏下拉框排成一行。
//

import SwiftUI

/// 浅色半透明胶囊 + 单个图标 + 下拉箭头（无文字），三个控制下拉框共用此样式。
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
        } label: {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            .frame(width: 54, height: 30)
            .background(Color(.sRGB, red: 0.62, green: 0.66, blue: 0.55, opacity: 0.82))
            .clipShape(Capsule())
        }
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
                        Label(item.rawValue, systemImage: "checkmark")
                    } else {
                        Text(item.rawValue)
                    }
                }
            }
        }
    }
}
