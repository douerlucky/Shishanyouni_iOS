//
//  Event.swift
//  shishanyouni
//  日程服务（数据结构已迁移至 Schedule/Personal/Models/EventModels.swift）

import Foundation
import SwiftUI

// MARK: - 日期格式化辅助

extension Event {
    func formattedDate() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年MM月dd日"
        return formatter.string(from: date)
    }

    func formattedTime() -> String? {
        guard let start = startTime else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        if let end = endTime {
            return "\(formatter.string(from: start)) - \(formatter.string(from: end))"
        } else {
            return formatter.string(from: start)
        }
    }

    // MARK: - 重复实例生成

    /// 展开日期区间内的事件实例。
    /// - Parameter completions: 可选的一次性完成状态快照；调用方批量展开时避免逐个实例读 UserDefaults。
    /// 旧实现从事件起始日逐次循环到区间末端：长期重复事件会空转数百次，每个实例还会解码完成状态和新建 DateFormatter。
    /// 现在先跳到第一个 ≥ startDate 的出现，再逐次展开。
    func instances(in dateRange: ClosedRange<Date>, completions: [String: Bool]? = nil) -> [Event] {
        var instances: [Event] = []
        guard let rule = repeatRule else {
            if dateRange.contains(date) { return [self] }
            return []
        }

        let startDate = dateRange.lowerBound
        let endDate = dateRange.upperBound

        guard let first = firstOccurrence(onOrAfter: startDate, rule: rule) else { return [] }
        var currentDate = first.date
        var instanceCount = first.index
        let completionLookup = completions ?? EventStore.shared.getAllCompletions()

        while currentDate <= endDate {
            var instance = self
            instance.date = currentDate
            instance.isCompleted = completionLookup[EventStore.completionKey(for: id, date: currentDate)] ?? false
            instances.append(instance)

            guard let nextDate = nextOccurrence(from: currentDate, rule: rule) else { break }

            switch rule.endCondition {
            case .never: break
            case .untilDate(let until): if nextDate > until { return instances }
            case .count(let count): instanceCount += 1; if instanceCount >= count { return instances }
            }

            currentDate = nextDate
        }

        return instances
    }

    /// 返回从事件起始日数起，第一个不早于 startDate 的出现及其序号（0 基）。
    private func firstOccurrence(onOrAfter startDate: Date, rule: RepeatRule) -> (date: Date, index: Int)? {
        guard date < startDate else { return (date, 0) }

        let calendar = Calendar.current
        let dayDiff = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: startDate)
        ).day ?? 0
        let stepDays: Int
        switch rule.frequency {
        case .daily, .custom: stepDays = max(1, rule.interval)
        case .weekly: stepDays = max(1, rule.interval) * 7
        case .biweekly: stepDays = max(1, rule.interval) * 14
        case .monthly: stepDays = 0
        }

        var index: Int
        if stepDays > 0 {
            index = max(0, dayDiff / stepDays)
        } else {
            let monthDiff = calendar.dateComponents([.month], from: date, to: startDate).month ?? 0
            index = max(0, monthDiff / max(1, rule.interval))
        }

        var current = date
        for _ in 0 ..< index {
            guard let next = nextOccurrence(from: current, rule: rule) else { return nil }
            current = next
        }
        while current < startDate {
            guard let next = nextOccurrence(from: current, rule: rule) else { return nil }
            current = next
            index += 1
        }

        if case let .untilDate(until) = rule.endCondition, current > until { return nil }
        if case let .count(count) = rule.endCondition, index >= count { return nil }
        return (current, index)
    }
    private func nextOccurrence(from date: Date, rule: RepeatRule) -> Date? {
        let calendar = Calendar.current
        switch rule.frequency {
        case .daily: return calendar.date(byAdding: .day, value: rule.interval, to: date)
        case .weekly: return calendar.date(byAdding: .day, value: 7 * rule.interval, to: date)
        case .biweekly: return calendar.date(byAdding: .day, value: 14 * rule.interval, to: date)
        case .monthly: return calendar.date(byAdding: .month, value: rule.interval, to: date)
        case .custom: return calendar.date(byAdding: .day, value: rule.interval, to: date)
        }
    }
}