//
//  ClusterLevelView.swift
//  LumiMap
//
//  聚合级别下拉框（FR-02）：国家 / 省 / 市 / 区，默认「市」。
//  由原来的四个并列按钮改为单个下拉菜单，展开后选择级别。
//

import SwiftUI

struct ClusterLevelView: View {
    @Binding var level: ClusterLevel

    var body: some View {
        HStack(spacing: 6) {
            Menu {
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
            } label: {
                HStack(spacing: 5) {
                    Text("聚合")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                    Text(level.rawValue)
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.75))
                .foregroundStyle(.white)
                .cornerRadius(12)
            }
            .accessibilityLabel("聚合级别：\(level.rawValue)，点击展开选择")
        }
        .padding(.horizontal, 16)
    }
}