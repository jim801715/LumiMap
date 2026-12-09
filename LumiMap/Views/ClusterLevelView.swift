//
//  ClusterLevelView.swift
//  LumiMap
//
//  聚合级别切换栏（FR-02）：国家 / 省 / 市 / 区，默认「市」。
//

import SwiftUI

struct ClusterLevelView: View {
    @Binding var level: ClusterLevel

    var body: some View {
        HStack(spacing: 6) {
            Text("聚合")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ForEach(ClusterLevel.allCases) { item in
                Button {
                    level = item
                } label: {
                    Text(item.rawValue)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(level == item
                                    ? Color.orange.opacity(0.75)
                                    : Color(.tertiarySystemFill).opacity(0.5))
                        .foregroundStyle(level == item ? .white : .primary)
                        .cornerRadius(12)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("聚合级别：\(item.rawValue)")
            }
        }
        .padding(.horizontal, 16)
    }
}
