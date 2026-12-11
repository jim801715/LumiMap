//
//  TimeFilterView.swift
//  LumiMap
//
//  时间筛选栏（FR-05）：时间下拉框（全部/年份/自定义时间段）+ 隐藏下拉框（轨迹/区域名）
//  两个下拉框均为纯图标按钮（单个图标，无文字、无箭头），各自带独立悬浮圆圈，与聚合下拉框排成一行。
//

import SwiftUI

struct TimeFilterView: View {
    @Binding var filter: TimeFilter
    let years: [Int]
    @Binding var showTrack: Bool
    @Binding var showRegionNames: Bool

    @State private var showCustomRange = false
    @State private var startDate = Date()
    @State private var endDate = Date()

    var body: some View {
        HStack(spacing: 8) {
            // 时间下拉框：全部 / 逐个年份 / 自定义时间段
            IconCapsuleMenu(systemImage: "clock",
                            accessibilityLabel: "时间筛选：\(filter.shortLabel)，点击选择") {
                Button {
                    filter = .all
                } label: {
                    Label("全部时间", systemImage: filter.isAll ? "checkmark" : "")
                }
                .font(CapsulePalette.menuFont)
                .foregroundStyle(CapsulePalette.tint)
                ForEach(years, id: \.self) { year in
                    Button {
                        filter = .year(year)
                    } label: {
                        Label("\(year) 年", systemImage: filter.isYear(year) ? "checkmark" : "")
                    }
                    .font(CapsulePalette.menuFont)
                .foregroundStyle(CapsulePalette.tint)
                }
                Divider()
                Button {
                    startDate = filter.startDate ?? Date()
                    endDate = filter.endDate ?? Date()
                    showCustomRange = true
                } label: {
                    Label("自定义时间段…", systemImage: filter.isRange ? "checkmark" : "calendar.badge.clock")
                }
                .font(CapsulePalette.menuFont)
                .foregroundStyle(CapsulePalette.tint)
            }
            .sheet(isPresented: $showCustomRange) {
                customRangeSheet
            }

            // 隐藏下拉框：可分别隐藏轨迹与区域名标签
            IconCapsuleMenu(systemImage: "eye.slash",
                            accessibilityLabel: "隐藏选项，点击选择隐藏轨迹或区域名") {
                Button {
                    showTrack.toggle()
                } label: {
                    Label(showTrack ? "隐藏轨迹" : "显示轨迹",
                          systemImage: showTrack ? "eye.slash" : "eye")
                }
                .font(CapsulePalette.menuFont)
                .foregroundStyle(CapsulePalette.tint)
                Button {
                    showRegionNames.toggle()
                } label: {
                    Label(showRegionNames ? "隐藏区域名" : "显示区域名",
                          systemImage: showRegionNames ? "eye.slash" : "eye")
                }
                .font(CapsulePalette.menuFont)
                .foregroundStyle(CapsulePalette.tint)
            }
        }
    }

    private var customRangeSheet: some View {
        NavigationStack {
            Form {
                DatePicker("开始日期", selection: $startDate, displayedComponents: .date)
                DatePicker("结束日期", selection: $endDate, displayedComponents: .date)
            }
            .navigationTitle("选择时间段")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("确定") {
                        filter = .range(start: startDate, end: endDate)
                        showCustomRange = false
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showCustomRange = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
