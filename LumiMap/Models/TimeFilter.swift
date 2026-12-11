//
//  TimeFilter.swift
//  LumiMap
//
//  时间筛选模型（对应 FR-05 按年/月/时间段筛选）
//

import Foundation

enum TimeFilter: Equatable {
    case all                                  // 全部时间
    case year(Int)                            // 按年
    case month(year: Int, month: Int)         // 按月
    case range(start: Date, end: Date)        // 自定义时间段

    var label: String {
        switch self {
        case .all:
            return "全部时间"
        case .year(let y):
            return "\(y) 年"
        case .month(let y, let m):
            return String(format: "%d 年 %02d 月", y, m)
        case .range(let s, let e):
            let f = DateFormatter()
            f.dateFormat = "yyyy/MM/dd"
            return "\(f.string(from: s)) - \(f.string(from: e))"
        }
    }

    /// 下拉框按钮上的简短文案
    var shortLabel: String {
        switch self {
        case .all: return "全部时间"
        case .year(let y): return "\(y) 年"
        case .month(let y, let m): return String(format: "%d/%02d", y, m)
        case .range(let s, let e):
            let f = DateFormatter()
            f.dateFormat = "MM/dd"
            return "\(f.string(from: s))-\(f.string(from: e))"
        }
    }

    var isAll: Bool { if case .all = self { return true }; return false }
    var isRange: Bool { if case .range = self { return true }; return false }

    var startDate: Date? {
        if case .range(let s, _) = self { return s }
        return nil
    }
    var endDate: Date? {
        if case .range(_, let e) = self { return e }
        return nil
    }

    func isYear(_ year: Int) -> Bool {
        if case .year(let y) = self { return y == year }
        return false
    }

    /// 判断一张照片是否落在筛选范围内
    func contains(_ date: Date) -> Bool {
        let cal = Calendar.current
        switch self {
        case .all:
            return true
        case .year(let y):
            return cal.component(.year, from: date) == y
        case .month(let y, let m):
            return cal.component(.year, from: date) == y
                && cal.component(.month, from: date) == m
        case .range(let s, let e):
            return date >= s && date <= e
        }
    }
}
