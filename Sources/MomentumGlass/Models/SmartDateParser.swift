import Foundation

/// 中文自然语言「智能日期与时间」解析器 + 优雅日期标签格式化
/// 支持：明天 / 后天 / 今晚 / 明早 / 周五 / 下周一 / 12月10日 / 12/10 / 30分钟后 / 2小时后 / 下午3点半 / 14:30 等
enum SmartDateParser {
    struct ParseResult {
        let cleanedTitle: String
        let date: Date
        let matchedText: String
    }

    static func parse(_ input: String, referenceDate now: Date = Date()) -> ParseResult? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let cal = Calendar.current
        var working = trimmed
        var matchedSpans: [String] = []

        // 1. 优先匹配相对倒计时：如「30分钟后」「2小时后」「15分后」
        if let rel = matchFirst(in: working, pattern: #"(\d{1,3})\s*(分钟|分|小时|个小时|时)(?:以后|之后|后)"#) {
            let num = Int(rel.groups[1]) ?? 0
            let unit = rel.groups[2]
            if num > 0 {
                let seconds: TimeInterval = unit.contains("分") ? TimeInterval(num * 60) : TimeInterval(num * 3600)
                let target = now.addingTimeInterval(seconds)
                let cleaned = cleanResidualTitle(removing: [rel.fullMatch], from: working)
                return ParseResult(
                    cleanedTitle: cleaned.isEmpty ? trimmed : cleaned,
                    date: target,
                    matchedText: rel.fullMatch
                )
            }
        }

        var targetDay: Date?
        var periodHint: String?

        // 2. 匹配明确月日：如「12月10日」「12月10号」「12/10」「12-10」
        if let md = matchFirst(in: working, pattern: #"(\d{1,2})\s*(?:月|/|-)\s*(\d{1,2})(?:\s*[日号])?"#) {
            if let month = Int(md.groups[1]), let day = Int(md.groups[2]),
               (1...12).contains(month), (1...31).contains(day) {
                var comps = cal.dateComponents([.year], from: now)
                comps.month = month
                comps.day = day
                if var candidate = cal.date(from: comps) {
                    // 如果今年这一天已经过去超过 1 天，自动顺延到明年
                    if cal.startOfDay(for: candidate) < cal.startOfDay(for: now) {
                        comps.year = (comps.year ?? 2026) + 1
                        candidate = cal.date(from: comps) ?? candidate
                    }
                    targetDay = cal.startOfDay(for: candidate)
                    matchedSpans.append(md.fullMatch)
                    working = working.replacingOccurrences(of: md.fullMatch, with: " ")
                }
            }
        }

        // 3. 匹配相对日期词（含时段缩写：今晚 / 明早 / 明晚 / 后天 / 大后天 / 今天 / 明天）
        if targetDay == nil {
            let dayRules: [(pattern: String, dayOffset: Int, period: String?)] = [
                (#"大后天"#, 3, nil),
                (#"后天"#, 2, nil),
                (#"明早|明天早上|明天上午"#, 1, "早上"),
                (#"明晚|明天晚上"#, 1, "晚上"),
                (#"明天下午|明下午"#, 1, "下午"),
                (#"明天中午|明中午"#, 1, "中午"),
                (#"明天"#, 1, nil),
                (#"今早|今天早上|今天上午"#, 0, "早上"),
                (#"今晚|今天晚上"#, 0, "晚上"),
                (#"今天下午|今下午"#, 0, "下午"),
                (#"今天中午|今中午"#, 0, "中午"),
                (#"今天"#, 0, nil)
            ]
            for rule in dayRules {
                if let m = matchFirst(in: working, pattern: rule.pattern) {
                    targetDay = cal.date(byAdding: .day, value: rule.dayOffset, to: cal.startOfDay(for: now))
                    periodHint = rule.period
                    matchedSpans.append(m.fullMatch)
                    working = working.replacingOccurrences(of: m.fullMatch, with: " ")
                    break
                }
            }
        }

        // 4. 匹配星期词：如「周五」「下周一」「这周六」「本周末」「周末」
        if targetDay == nil {
            if let weekend = matchFirst(in: working, pattern: #"(?:下周末|本周末|这周末|周末)"#) {
                let isNext = weekend.fullMatch.hasPrefix("下")
                targetDay = nextWeekday(7, from: now, forceNextWeek: isNext, calendar: cal) // Saturday
                matchedSpans.append(weekend.fullMatch)
                working = working.replacingOccurrences(of: weekend.fullMatch, with: " ")
            } else if let wd = matchFirst(in: working, pattern: #"(下下周|下周|下星期|本周|这周|这星期|周|星期)([一二三四五六日天])"#) {
                let prefix = wd.groups[1]
                let dayChar = wd.groups[2]
                if let weekdayNum = chineseWeekday(dayChar) {
                    let forceNextWeek = prefix.hasPrefix("下")
                    let extraWeeks = prefix == "下下周" ? 1 : 0
                    if var d = nextWeekday(weekdayNum, from: now, forceNextWeek: forceNextWeek, calendar: cal) {
                        if extraWeeks > 0 {
                            d = cal.date(byAdding: .day, value: 7 * extraWeeks, to: d) ?? d
                        }
                        targetDay = d
                        matchedSpans.append(wd.fullMatch)
                        working = working.replacingOccurrences(of: wd.fullMatch, with: " ")
                    }
                }
            }
        }

        // 5. 匹配具体时间：如「下午3点半」「晚上8点15分」「14:30」「9点」「早上8点」
        var explicitHour: Int?
        var explicitMinute: Int?

        if let periodOnly = matchFirst(in: working, pattern: #"(凌晨|早上|上午|中午|下午|傍晚|晚上)(?=\s*\d)"#) {
            periodHint = periodOnly.groups[1]
            matchedSpans.append(periodOnly.fullMatch)
            working = working.replacingOccurrences(of: periodOnly.fullMatch, with: " ")
        }

        if let clock = matchFirst(in: working, pattern: #"(\d{1,2})\s*[:：]\s*(\d{2})"#) {
            if let h = Int(clock.groups[1]), let m = Int(clock.groups[2]), (0...23).contains(h), (0...59).contains(m) {
                explicitHour = h
                explicitMinute = m
                matchedSpans.append(clock.fullMatch)
                working = working.replacingOccurrences(of: clock.fullMatch, with: " ")
            }
        } else if let cnClock = matchFirst(in: working, pattern: #"(\d{1,2})\s*点\s*(半|(\d{1,2})\s*分?)?"#) {
            if let h = Int(cnClock.groups[1]), (0...24).contains(h) {
                explicitHour = h == 24 ? 0 : h
                let minPart = cnClock.groups.count > 2 ? cnClock.groups[2] : ""
                if minPart == "半" {
                    explicitMinute = 30
                } else if cnClock.groups.count > 3, let m = Int(cnClock.groups[3]), (0...59).contains(m) {
                    explicitMinute = m
                } else {
                    explicitMinute = 0
                }
                matchedSpans.append(cnClock.fullMatch)
                working = working.replacingOccurrences(of: cnClock.fullMatch, with: " ")
            }
        }

        // 单独的时段词（如「下午 交作业」「晚上 看论文」）
        if periodHint == nil, let lonePeriod = matchFirst(in: working, pattern: #"(早上|上午|中午|下午|傍晚|晚上)"#) {
            periodHint = lonePeriod.groups[1]
            matchedSpans.append(lonePeriod.fullMatch)
            working = working.replacingOccurrences(of: lonePeriod.fullMatch, with: " ")
        }

        guard targetDay != nil || explicitHour != nil else {
            return nil
        }

        // 6. 组装最终 Date
        var hour: Int
        var minute: Int
        if var h = explicitHour {
            if let p = periodHint {
                if (p == "下午" || p == "傍晚" || p == "晚上") && h >= 1 && h <= 11 {
                    h += 12
                } else if p == "中午" && h >= 1 && h <= 10 {
                    h += 12
                }
            }
            hour = min(23, max(0, h))
            minute = explicitMinute ?? 0
        } else {
            switch periodHint {
            case "早上", "上午": hour = 9; minute = 0
            case "中午": hour = 12; minute = 0
            case "下午": hour = 15; minute = 0
            case "傍晚": hour = 18; minute = 0
            case "晚上": hour = 20; minute = 0
            default:
                if let td = targetDay, cal.isDate(td, inSameDayAs: now) {
                    // 今天未指定具体时刻：顺延到下一个整点（最晚 21:00）
                    let nextH = min(21, cal.component(.hour, from: now) + 1)
                    hour = nextH
                    minute = 0
                } else {
                    hour = 9
                    minute = 0
                }
            }
        }

        let baseDay = targetDay ?? cal.startOfDay(for: now)
        var finalComps = cal.dateComponents([.year, .month, .day], from: baseDay)
        finalComps.hour = hour
        finalComps.minute = minute
        finalComps.second = 0

        guard var resultDate = cal.date(from: finalComps) else { return nil }

        // 如果用户只写了时间（如「9点」）且今天该时间已过，自动滚到明天！
        if targetDay == nil && resultDate <= now {
            resultDate = cal.date(byAdding: .day, value: 1, to: resultDate) ?? resultDate
        }

        let cleaned = cleanResidualTitle(removing: matchedSpans, from: trimmed)
        return ParseResult(
            cleanedTitle: cleaned.isEmpty ? trimmed : cleaned,
            date: resultDate,
            matchedText: matchedSpans.joined(separator: " ")
        )
    }

    /// 优雅的人性化智能日期标签（供待办卡片、子任务行、灵动小胶囊共用）
    static func formatSmartTag(for date: Date, referenceDate now: Date = Date(), compact: Bool = false) -> String {
        let cal = Calendar.current
        let diffSec = date.timeIntervalSince(now)
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"
        let hm = timeFmt.string(from: date)

        if diffSec < -60 {
            if cal.isDateInToday(date) {
                return compact ? "已过 \(hm)" : "已过 \(hm)"
            }
            let md = DateFormatter()
            md.dateFormat = "M/d"
            return "已过 \(md.string(from: date))"
        }

        let mins = Int(ceil(diffSec / 60.0))
        if mins <= 1 {
            return "即将提醒"
        }
        if mins < 60 {
            return "\(mins)m后"
        }

        let todayStart = cal.startOfDay(for: now)
        let targetStart = cal.startOfDay(for: date)
        let dayDiff = cal.dateComponents([.day], from: todayStart, to: targetStart).day ?? 0

        switch dayDiff {
        case 0:
            return "今天 \(hm)"
        case 1:
            return compact ? "明 \(hm)" : "明天 \(hm)"
        case 2:
            return compact ? "后天 \(hm)" : "后天 \(hm)"
        case 3...6:
            let wd = shortWeekdayName(cal.component(.weekday, from: date))
            return compact ? "\(wd) \(hm)" : "\(wd) \(hm)"
        default:
            let md = DateFormatter()
            md.dateFormat = "M/d"
            return "\(md.string(from: date)) \(hm)"
        }
    }

    static func isOverdue(_ date: Date, referenceDate now: Date = Date()) -> Bool {
        date.timeIntervalSince(now) < -60
    }

    // MARK: - Helpers

    private struct RegexMatch {
        let fullMatch: String
        let groups: [String]
    }

    private static func matchFirst(in text: String, pattern: String) -> RegexMatch? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        var groups: [String] = []
        for idx in 0..<match.numberOfRanges {
            let r = match.range(at: idx)
            if r.location != NSNotFound, let swiftRange = Range(r, in: text) {
                groups.append(String(text[swiftRange]))
            } else {
                groups.append("")
            }
        }
        return RegexMatch(fullMatch: groups.first ?? "", groups: groups)
    }

    private static func chineseWeekday(_ ch: String) -> Int? {
        // Calendar.weekday: 1=Sun, 2=Mon, ..., 7=Sat
        switch ch {
        case "日", "天": return 1
        case "一": return 2
        case "二": return 3
        case "三": return 4
        case "四": return 5
        case "五": return 6
        case "六": return 7
        default: return nil
        }
    }

    private static func shortWeekdayName(_ weekday: Int) -> String {
        switch weekday {
        case 1: return "周日"
        case 2: return "周一"
        case 3: return "周二"
        case 4: return "周三"
        case 5: return "周四"
        case 6: return "周五"
        case 7: return "周六"
        default: return ""
        }
    }

    private static func nextWeekday(_ targetWeekday: Int, from now: Date, forceNextWeek: Bool, calendar cal: Calendar) -> Date? {
        let todayStart = cal.startOfDay(for: now)
        let currentWd = cal.component(.weekday, from: todayStart) // 1..7 (Sun=1)
        // 转为周一=1...周日=7，符合中文「本周/下周」习惯
        let curMon = currentWd == 1 ? 7 : currentWd - 1
        let tgtMon = targetWeekday == 1 ? 7 : targetWeekday - 1

        var delta = tgtMon - curMon
        if forceNextWeek {
            delta += 7
        } else if delta < 0 {
            delta += 7
        }
        return cal.date(byAdding: .day, value: delta, to: todayStart)
    }

    private static func cleanResidualTitle(removing spans: [String], from original: String) -> String {
        var s = original
        for span in spans where !span.isEmpty {
            s = s.replacingOccurrences(of: span, with: " ")
        }
        let trimChars = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,、；;：:的"))
        s = s.trimmingCharacters(in: trimChars)
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
