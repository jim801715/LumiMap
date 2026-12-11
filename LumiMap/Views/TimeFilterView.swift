//
//  TimeFilterView.swift
//  LumiMap
//
//  时间筛选栏（FR-05）：时间下拉框（全部/年份/月份/自定义时间段）+ 隐藏下拉框（轨迹/区域名）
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
        HStack(spacing: 10) {
            // 时间下拉框：全部 / 逐个年份 / 自定义时间段
            Menu {
                Button {
                    filter = .all
                } label: {
                    Label("全部时间", systemImage: filter.isAll ? "checkmark" : "")
                }
                ForEach(years, id: \.self) { year in
                    Button {
                        filter = .year(year)
                    } label: {
                        Label("\(year) 年", systemImage: filter.isYear(year) ? "checkmark" : "")
                    }
                }
                Divider()
                Button {
                    startDate = filter.startDate ?? Date()
                    endDate = filter.endDate ?? Date()
                    showCustomRange = true
                } label: {
                    Label("自定义时间段…", systemImage: filter.isRange ? "checkmark" : "calendar.badge.clock")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    Text(filter.shortLabel)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.blue.opacity(0.18))
                .foregroundStyle(.primary)
                .cornerRadius(12)
            }
            .sheet(isPresented: $showCustomRange) {
                customRangeSheet
            }

            // 隐藏下拉框：可分别隐藏轨迹与区域名标签
            Menu {
                Button {
                    showTrack.toggle()
                } label: {
                    Label(showTrack ? "隐藏轨迹" : "显示轨迹",
                          systemImage: showTrack ? "eye.slash" : "eye")
                }
                Button {
                    showRegionNames.toggle()
                } label: {
                    Label(showRegionNames ? "隐藏区域名" : "显示区域名",
                          systemImage: showRegionNames ? "eye.slash" : "eye")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "eye.slash")
                    Text("隐藏")
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemFill).opacity(0.6))
                .foregroundStyle(.primary)
                .cornerRadius(12)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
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
