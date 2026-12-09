//
//  TimeFilterView.swift
//  LumiMap
//
//  时间筛选栏（FR-05）：按年 / 按月 / 自定义时间段
//

import SwiftUI

struct TimeFilterView: View {
    @Binding var filter: TimeFilter
    let years: [Int]
    @Binding var showTrack: Bool

    @State private var showCustomRange = false
    @State private var startDate = Date()
    @State private var endDate = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 横向年份条
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "全部", isSelected: isAll) {
                        filter = .all
                    }
                    ForEach(years, id: \.self) { year in
                        filterChip(title: "\(year)", isSelected: isYear(year)) {
                            filter = .year(year)
                        }
                    }
                }
                .padding(.horizontal)
            }

            // 月份选择（选中某年时显示）
            if case .year(let selectedYear) = filter {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(1...12, id: \.self) { month in
                            Button {
                                filter = .month(year: selectedYear, month: month)
                            } label: {
                                Text("\(month)月")
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(isMonth(selectedYear, month)
                                                ? Color.blue.opacity(0.7)
                                                : Color(.tertiarySystemFill).opacity(0.5))
                                    .foregroundStyle(isMonth(selectedYear, month) ? .white : .primary)
                                    .cornerRadius(14)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }

            // 自定义时间段按钮 + 轨迹显示开关
            HStack {
                Button {
                    showCustomRange = true
                } label: {
                    Label("自定义时间段", systemImage: "calendar.badge.clock")
                        .font(.caption)
                }
                .sheet(isPresented: $showCustomRange) {
                    customRangeSheet
                }

                Spacer()

                Text(filter.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    showTrack.toggle()
                } label: {
                    Label(showTrack ? "隐藏轨迹" : "显示轨迹",
                          systemImage: showTrack ? "eye" : "eye.slash")
                        .font(.caption)
                        .foregroundStyle(showTrack ? .blue : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showTrack ? "隐藏轨迹" : "显示轨迹")
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isSelected ? Color.blue.opacity(0.7) : Color(.tertiarySystemFill).opacity(0.5))
                .foregroundStyle(isSelected ? .white : .primary)
                .cornerRadius(16)
        }
        .buttonStyle(.plain)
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

    private var isAll: Bool {
        if case .all = filter { return true }
        return false
    }

    private func isYear(_ year: Int) -> Bool {
        if case .year(let y) = filter { return y == year }
        if case .month(let y, _) = filter { return y == year }
        return false
    }

    private func isMonth(_ year: Int, _ month: Int) -> Bool {
        if case .month(let y, let m) = filter { return y == year && m == month }
        return false
    }
}
