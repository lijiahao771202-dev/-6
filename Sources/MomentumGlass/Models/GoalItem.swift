import Foundation
import SwiftUI

enum GoalTheme: String, Codable, CaseIterable, Identifiable {
    case glacier    // 冰川青蓝
    case emerald    // 翡翠青绿
    case amber      // 琥珀暖金
    case aurora     // 极光紫粉
    case coral      // 珊瑚橘红
    case rose       // 玫瑰莓粉

    var id: String { rawValue }

    /// 高区分度自动分配顺序（相邻色相拉开 ≥ 55°，避免同组视觉撞色）
    static let smartOrder: [GoalTheme] = [.glacier, .emerald, .coral, .aurora, .amber, .rose]

    var displayName: String {
        switch self {
        case .glacier: return "冰川蓝"
        case .emerald: return "翡翠绿"
        case .amber:   return "琥珀金"
        case .aurora:  return "极光紫"
        case .coral:   return "珊瑚橙"
        case .rose:    return "玫瑰粉"
        }
    }

    var primaryColor: Color {
        switch self {
        case .glacier: return Color(red: 0.16, green: 0.68, blue: 0.96)
        case .emerald: return Color(red: 0.10, green: 0.78, blue: 0.56)
        case .amber:   return Color(red: 0.96, green: 0.66, blue: 0.14)
        case .aurora:  return Color(red: 0.62, green: 0.40, blue: 0.96)
        case .coral:   return Color(red: 0.98, green: 0.39, blue: 0.42)
        case .rose:    return Color(red: 0.94, green: 0.32, blue: 0.66)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .glacier: return Color(red: 0.36, green: 0.88, blue: 1.00)
        case .emerald: return Color(red: 0.38, green: 0.93, blue: 0.74)
        case .amber:   return Color(red: 1.00, green: 0.84, blue: 0.36)
        case .aurora:  return Color(red: 0.89, green: 0.50, blue: 0.98)
        case .coral:   return Color(red: 1.00, green: 0.62, blue: 0.40)
        case .rose:    return Color(red: 1.00, green: 0.56, blue: 0.80)
        }
    }

    /// 液态玻璃自适应可读文字色：浅色背景自动加深为高对比墨色，暗色背景提亮通透
    func readableAccent(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return secondaryColor
        }
        switch self {
        case .glacier: return Color(red: 0.03, green: 0.44, blue: 0.76)
        case .emerald: return Color(red: 0.03, green: 0.52, blue: 0.34)
        case .amber:   return Color(red: 0.72, green: 0.42, blue: 0.02)
        case .aurora:  return Color(red: 0.43, green: 0.22, blue: 0.78)
        case .coral:   return Color(red: 0.78, green: 0.20, blue: 0.22)
        case .rose:    return Color(red: 0.74, green: 0.14, blue: 0.46)
        }
    }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [primaryColor, secondaryColor],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

/// 目标的记录方式
enum GoalInputMode: String, Codable, CaseIterable, Identifiable {
    case quickStep      // 快捷步长按钮（如 +1 / +20，一点即加）
    case accumulate     // 自由累加模式（每次输入任意本次增量，不断累积）

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quickStep: return "快捷步长"
        case .accumulate: return "自由累计"
        }
    }
}

/// 上位大目标（例如：英语）
struct GoalGroup: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var icon: String
    var theme: GoalTheme
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        icon: String = "folder.fill",
        theme: GoalTheme = .glacier,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.theme = theme
        self.createdAt = createdAt
    }
}

struct CheckInLog: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let delta: Int

    init(id: UUID = UUID(), timestamp: Date = Date(), delta: Int) {
        self.id = id
        self.timestamp = timestamp
        self.delta = delta
    }
}

/// 3 套成长称号体系（经典大师 / 修仙境界 / 竞技段位）
enum TitleRankPack: String, Codable, CaseIterable, Identifiable {
    case master      // 经典大师系（默认）
    case cultivation // 修仙境界系
    case competitive // 竞技段位系

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .master: return "大师"
        case .cultivation: return "修仙"
        case .competitive: return "段位"
        }
    }

    var tiers: [String] {
        switch self {
        case .master:
            return ["启程", "学徒", "进阶", "熟手", "专家", "准大师", "大师"]
        case .cultivation:
            return ["凡人", "炼气", "筑基", "金丹", "元婴", "化神", "飞升"]
        case .competitive:
            return ["黑铁", "青铜", "白银", "黄金", "铂金", "钻石", "王者"]
        }
    }

    static let progressThresholds: [Double] = [0.0, 0.01, 0.15, 0.35, 0.60, 0.85, 1.0]
    static let unlimitedStageThresholds: [Int] = [0, 1, 5, 12, 25, 45, 75]

    func tierIndex(forProgress progress: Double) -> Int {
        let p = max(0.0, min(1.0, progress))
        var idx = 0
        for (i, th) in Self.progressThresholds.enumerated() where p >= th {
            idx = i
        }
        return idx
    }

    func tierIndex(forUnlimitedStages stages: Int) -> Int {
        var idx = 0
        for (i, th) in Self.unlimitedStageThresholds.enumerated() where stages >= th {
            idx = i
        }
        return idx
    }

    func tierIndex(for goal: GoalItem) -> Int {
        if goal.isUnlimited {
            return tierIndex(forUnlimitedStages: goal.completedStages)
        }
        return tierIndex(forProgress: goal.overallProgress)
    }

    func rankName(forProgress progress: Double) -> String {
        tiers[tierIndex(forProgress: progress)]
    }

    func rankName(for goal: GoalItem) -> String {
        tiers[tierIndex(for: goal)]
    }

    func nextRankHint(for goal: GoalItem) -> String? {
        if goal.isUnlimited {
            let idx = tierIndex(forUnlimitedStages: goal.completedStages)
            guard idx + 1 < tiers.count else { return "已登顶最高称号「\(tiers[idx])」" }
            let nextStages = Self.unlimitedStageThresholds[idx + 1]
            let leftStages = max(1, nextStages - goal.completedStages)
            return "再打通 \(leftStages) 个阶段晋升「\(tiers[idx + 1])」"
        } else {
            let idx = tierIndex(forProgress: goal.overallProgress)
            guard idx + 1 < tiers.count else { return "已加冕最高称号「\(tiers[idx])」" }
            let nextRatio = Self.progressThresholds[idx + 1]
            let neededTotal = Int(ceil(Double(goal.targetCount) * nextRatio))
            let left = max(1, neededTotal - goal.currentCount)
            return "再完成 \(left) \(goal.unit)晋升「\(tiers[idx + 1])」"
        }
    }
}

/// 提醒视觉样式
enum ReminderVisualStyle: String, Codable, CaseIterable, Identifiable {
    case dynamicIsland  // 顶部灵动岛横条（默认）
    case cornerCard     // 右下角浮光卡片
    case silentGlow     // 极静无弹窗微光

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dynamicIsland: return "灵动岛横条"
        case .cornerCard: return "右下角卡片"
        case .silentGlow: return "极静微光"
        }
    }
}

/// 提醒文案语气人格
enum ReminderPersona: String, Codable, CaseIterable, Identifiable {
    case gentle // 温柔陪伴
    case rpg    // 游戏悬赏
    case roast  // 轻度毒舌

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gentle: return "温柔"
        case .rpg: return "游戏"
        case .roast: return "毒舌"
        }
    }
}

/// 4 套纯代码合成高质感音效包
enum SoundPack: String, Codable, CaseIterable, Identifiable {
    case droplet    // 液态水滴五声音阶
    case mechanical // 清脆机械青轴
    case arcade     // 游戏金币连击
    case zen        // 疗愈木鱼/颂钵

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .droplet: return "液态水滴"
        case .mechanical: return "机械键盘"
        case .arcade: return "游戏金币"
        case .zen: return "疗愈颂钵"
        }
    }

    var iconName: String {
        switch self {
        case .droplet: return "drop.fill"
        case .mechanical: return "keyboard.fill"
        case .arcade: return "gamecontroller.fill"
        case .zen: return "bell.and.waves.left.and.right.fill"
        }
    }
}

/// 具体可量化的目标（可归属某个上位大目标，也可独立存在）
struct GoalItem: Codable, Identifiable, Equatable {
    let id: UUID
    var parentGroupID: UUID?    // nil = 独立目标；非 nil = 归属某个上位大目标
    var title: String
    var unit: String
    var icon: String
    var currentCount: Int
    var targetCount: Int        // 目标总量（无限累计模式下仅作参考）
    var stageSize: Int          // 每多少算一个小阶段（默认 10）
    var stepSize: Int           // 快捷步长（默认 1，比如单词可设为 20）
    var dailyTarget: Int        // 今日小目标（0 = 不启用每日配额）
    var inputMode: GoalInputMode
    var isUnlimited: Bool       // true = 无上限纯累计模式（不断累积、无限升级）
    var isPinned: Bool          // true = 置顶排在最前
    var theme: GoalTheme
    var createdAt: Date
    var logs: [CheckInLog]

    init(
        id: UUID = UUID(),
        parentGroupID: UUID? = nil,
        title: String,
        unit: String = "次",
        icon: String = "sparkles",
        currentCount: Int = 0,
        targetCount: Int = 1000,
        stageSize: Int = 10,
        stepSize: Int = 1,
        dailyTarget: Int = 0,
        inputMode: GoalInputMode = .quickStep,
        isUnlimited: Bool = false,
        isPinned: Bool = false,
        theme: GoalTheme = .glacier,
        createdAt: Date = Date(),
        logs: [CheckInLog] = []
    ) {
        self.id = id
        self.parentGroupID = parentGroupID
        self.title = title
        self.unit = unit
        self.icon = icon
        self.currentCount = max(0, currentCount)
        self.targetCount = max(1, targetCount)
        self.stageSize = max(1, stageSize)
        self.stepSize = max(1, stepSize)
        self.dailyTarget = max(0, dailyTarget)
        self.inputMode = inputMode
        self.isUnlimited = isUnlimited
        self.isPinned = isPinned
        self.theme = theme
        self.createdAt = createdAt
        self.logs = logs
    }

    // 兼容旧版 state.json 解码
    enum CodingKeys: String, CodingKey {
        case id, parentGroupID, title, unit, icon, currentCount, targetCount
        case stageSize, stepSize, dailyTarget, inputMode, isUnlimited, isPinned, theme, createdAt, logs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        parentGroupID = try c.decodeIfPresent(UUID.self, forKey: .parentGroupID)
        title = try c.decode(String.self, forKey: .title)
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "次"
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "sparkles"
        currentCount = try c.decodeIfPresent(Int.self, forKey: .currentCount) ?? 0
        targetCount = max(1, try c.decodeIfPresent(Int.self, forKey: .targetCount) ?? 1000)
        stageSize = max(1, try c.decodeIfPresent(Int.self, forKey: .stageSize) ?? 10)
        stepSize = max(1, try c.decodeIfPresent(Int.self, forKey: .stepSize) ?? 1)
        dailyTarget = max(0, try c.decodeIfPresent(Int.self, forKey: .dailyTarget) ?? 0)
        inputMode = try c.decodeIfPresent(GoalInputMode.self, forKey: .inputMode) ?? .quickStep
        isUnlimited = try c.decodeIfPresent(Bool.self, forKey: .isUnlimited) ?? false
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        theme = try c.decodeIfPresent(GoalTheme.self, forKey: .theme) ?? .glacier
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        logs = try c.decodeIfPresent([CheckInLog].self, forKey: .logs) ?? []
    }

    var overallProgress: Double {
        if isUnlimited {
            return stageProgress
        }
        guard targetCount > 0 else { return 0 }
        return min(1.0, Double(currentCount) / Double(targetCount))
    }

    var percentageText: String {
        if isUnlimited {
            return "Lv.\(currentLevel)"
        }
        let pct = overallProgress * 100.0
        if pct == 0 || pct >= 100 {
            return String(format: "%.0f%%", pct)
        }
        return String(format: "%.1f%%", pct)
    }

    var currentLevel: Int {
        (currentCount / max(1, stageSize)) + 1
    }

    /// 已完整打通的阶段数（每完成 1 阶段永久沉淀一枚勋章：1=⭐，5=💎，25=👑）
    var completedStages: Int {
        currentCount / max(1, stageSize)
    }

    /// 将已完成阶段数转化为直观的段位勋章符号（如 2 阶段 = ⭐⭐，6 阶段 = 💎⭐）
    var stageTrophyBadges: [String] {
        var remaining = completedStages
        var result: [String] = []
        let crowns = min(3, remaining / 25)
        remaining -= crowns * 25
        let gems = min(4, remaining / 5)
        remaining -= gems * 5
        let stars = min(4, remaining)
        for _ in 0..<crowns { result.append("crown.fill") }
        for _ in 0..<gems { result.append("diamond.fill") }
        for _ in 0..<stars { result.append("star.fill") }
        return result
    }

    var stageCount: Int {
        if !isUnlimited && currentCount > 0 && currentCount >= targetCount {
            return stageSize
        }
        return currentCount % max(1, stageSize)
    }

    var stageProgress: Double {
        if !isUnlimited && currentCount >= targetCount { return 1.0 }
        return Double(stageCount) / Double(max(1, stageSize))
    }

    var remainingToNextStage: Int {
        if !isUnlimited && currentCount >= targetCount { return 0 }
        return max(1, stageSize) - stageCount
    }

    var todayCount: Int {
        let cal = Calendar.current
        let sum = logs
            .filter { cal.isDateInToday($0.timestamp) }
            .reduce(0) { $0 + $1.delta }
        return max(0, sum)
    }

    var isCompleted: Bool {
        !isUnlimited && currentCount >= targetCount
    }

    var isDailyTargetMet: Bool {
        dailyTarget > 0 && todayCount >= dailyTarget
    }

    /// 基于最近 7 天推进速度，动态推算预计通关日期（ETA）
    var estimatedCompletionText: String? {
        guard !isUnlimited, !isCompleted else { return nil }
        let cal = Calendar.current
        guard let sevenDaysAgo = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date())) else { return nil }
        let recentSum = logs
            .filter { $0.timestamp >= sevenDaysAgo }
            .reduce(0) { $0 + $1.delta }
        guard recentSum > 0 else { return nil }

        // 按活跃天数（至少 1 天，最多 7 天）计算日均速率
        let firstLogDate = logs.filter { $0.timestamp >= sevenDaysAgo }.map(\.timestamp).min() ?? Date()
        let spanDays = max(1, min(7, (cal.dateComponents([.day], from: cal.startOfDay(for: firstLogDate), to: cal.startOfDay(for: Date())).day ?? 0) + 1))
        let dailyRate = Double(recentSum) / Double(spanDays)
        guard dailyRate > 0.05 else { return nil }

        let remaining = Double(targetCount - currentCount)
        let daysLeft = Int(ceil(remaining / dailyRate))
        if daysLeft <= 0 { return "即将达成" }
        if daysLeft == 1 { return "预计明天达成" }
        if daysLeft <= 30 { return "约 \(daysLeft) 天后达成" }
        if let etaDate = cal.date(byAdding: .day, value: daysLeft, to: Date()) {
            let fmt = DateFormatter()
            fmt.dateFormat = "M月d日"
            return "预计 \(fmt.string(from: etaDate)) 达成"
        }
        return "约 \(daysLeft) 天后达成"
    }
}

/// 每次推进的随机稀有度判定（白 → 蓝 → 紫 → 金 → 彩）
enum DropRarity: String, Equatable {
    case common     // 普通（白/主题色）
    case rare       // 精良（蓝）
    case epic       // 史诗（紫）
    case legendary  // 传说（金）
    case mythic     // 神话（彩）

    var badgeText: String? {
        switch self {
        case .common: return nil
        case .rare: return "💙 精良"
        case .epic: return "💜 史诗"
        case .legendary: return "👑 传说出金"
        case .mythic: return "🌈 神话降临"
        }
    }

    var accentColor: Color {
        switch self {
        case .common: return .cyan
        case .rare: return Color(red: 0.20, green: 0.62, blue: 1.0)
        case .epic: return Color(red: 0.72, green: 0.36, blue: 1.0)
        case .legendary: return Color(red: 1.0, green: 0.78, blue: 0.14)
        case .mythic: return Color(red: 1.0, green: 0.42, blue: 0.78)
        }
    }
}

/// 6 种全屏 120fps 随机特效池
enum CelebrationVisualStyle: CaseIterable, Equatable {
    case confettiBurst  // 经典重力礼花
    case liquidBubbles  // 液态彩虹泡泡
    case energyBeam     // 能量充能射线
    case coinFountain   // 街机金币喷泉
    case meteorShower   // 液态流星雨（史诗+）
    case auroraSweep    // 极光光幕横扫（史诗+）
    case fireworkBloom  // 升空烟花绽放（传说/神话/升级）
}

enum CelebrationKind: Equatable {
    case increment(stepInStage: Int, stageSize: Int)
    case criticalHit(stepInStage: Int)              // 精良/史诗/传说/神话暴击
    case dailyGoalAchieved                          // 当日小目标达成！
    case stageClear(newLevel: Int)
    case rankPromoted(newRank: String)              // 境界称号晋升加冕！
    case majorMilestone(count: Int)
    case goalCompleted
}

struct CelebrationEvent: Identifiable, Equatable {
    let id = UUID()
    let goalID: UUID
    let parentGroupID: UUID?
    let goalTitle: String
    let delta: Int
    let newCount: Int
    let targetCount: Int
    let isUnlimited: Bool
    let theme: GoalTheme
    let kind: CelebrationKind
    let rarity: DropRarity
    let visualStyle: CelebrationVisualStyle
    let isFeverActive: Bool
    let message: String
}

/// 待办子任务（支持无限层级嵌套子任务 + 独立智能日期与提醒）
struct TodoSubtask: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    var completedAt: Date?
    var remindAt: Date?          // 指定时间触发提醒
    var smartRemindIdle: Bool    // 下次停手空档时智能触发提醒
    var lastRemindedAt: Date?
    var subtasks: [TodoSubtask]  // 嵌套子任务

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        completedAt: Date? = nil,
        remindAt: Date? = nil,
        smartRemindIdle: Bool = false,
        lastRemindedAt: Date? = nil,
        subtasks: [TodoSubtask] = []
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.completedAt = completedAt
        self.remindAt = remindAt
        self.smartRemindIdle = smartRemindIdle
        self.lastRemindedAt = lastRemindedAt
        self.subtasks = subtasks
    }

    enum CodingKeys: String, CodingKey {
        case id, title, isCompleted, completedAt, remindAt, smartRemindIdle, lastRemindedAt, subtasks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        remindAt = try c.decodeIfPresent(Date.self, forKey: .remindAt)
        smartRemindIdle = try c.decodeIfPresent(Bool.self, forKey: .smartRemindIdle) ?? false
        lastRemindedAt = try c.decodeIfPresent(Date.self, forKey: .lastRemindedAt)
        subtasks = try c.decodeIfPresent([TodoSubtask].self, forKey: .subtasks) ?? []
    }

    var hasChildren: Bool { !subtasks.isEmpty }

    var hasActiveReminder: Bool {
        !isCompleted && (remindAt != nil || smartRemindIdle)
    }

    var hasActiveReminderRecursive: Bool {
        if hasActiveReminder { return true }
        return subtasks.contains(where: \.hasActiveReminderRecursive)
    }

    /// 叶子可执行步骤总数（有子任务时统计其子叶，保证进度精准）
    var leafTotalCount: Int {
        guard !subtasks.isEmpty else { return 1 }
        return subtasks.reduce(0) { $0 + $1.leafTotalCount }
    }

    var leafCompletedCount: Int {
        guard !subtasks.isEmpty else { return isCompleted ? 1 : 0 }
        return subtasks.reduce(0) { $0 + $1.leafCompletedCount }
    }

    var leafRemainingCount: Int {
        max(0, leafTotalCount - leafCompletedCount)
    }

    var isOneChildAway: Bool {
        !isCompleted && leafTotalCount >= 2 && leafRemainingCount == 1
    }

    /// 包含自身及全部后代的节点行数（供独立窗口高度自适应）
    var totalNodeCount: Int {
        1 + subtasks.reduce(0) { $0 + $1.totalNodeCount }
    }

    func findSubtask(id targetID: UUID) -> TodoSubtask? {
        if id == targetID { return self }
        for child in subtasks {
            if let found = child.findSubtask(id: targetID) {
                return found
            }
        }
        return nil
    }

    func findParentTitle(of targetID: UUID, myParentTitle: String) -> String? {
        if id == targetID { return myParentTitle }
        for child in subtasks {
            if let found = child.findParentTitle(of: targetID, myParentTitle: title) {
                return found
            }
        }
        return nil
    }

    /// 向下钻取最深一层的下一个未完成可执行子任务及其直接上级名称
    func nextActionableLeaf(parentTitle: String) -> (subtask: TodoSubtask, parentTitle: String)? {
        guard !isCompleted else { return nil }
        if subtasks.isEmpty {
            return (self, parentTitle)
        }
        for child in subtasks where !child.isCompleted {
            if let found = child.nextActionableLeaf(parentTitle: title) {
                return found
            }
        }
        return (self, parentTitle)
    }

    /// 收集所有未完成子任务（含嵌套）及其直接上级名称
    func collectUnfinished(parentTitle: String, into result: inout [(subtask: TodoSubtask, parentTitle: String)]) {
        guard !isCompleted else { return }
        result.append((self, parentTitle))
        for child in subtasks {
            child.collectUnfinished(parentTitle: title, into: &result)
        }
    }
}

/// 待办专属分类（与长期量化大目标 GoalGroup 彻底分离，如：科研 / 工作 / 生活）
struct TodoCategory: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var theme: GoalTheme
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        theme: GoalTheme = .glacier,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.theme = theme
        self.createdAt = createdAt
    }
}

/// 待办任务（桌面「待办」Tab，支持独立分类、快捷子任务与智能提醒）
struct TodoItem: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    var isPinned: Bool
    var theme: GoalTheme
    var categoryID: UUID?
    var linkedGroupID: UUID?
    var subtasks: [TodoSubtask]
    var remindAt: Date?
    var smartRemindIdle: Bool
    var lastRemindedAt: Date?
    var createdAt: Date
    var completedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        isPinned: Bool = false,
        theme: GoalTheme = .glacier,
        categoryID: UUID? = nil,
        linkedGroupID: UUID? = nil,
        subtasks: [TodoSubtask] = [],
        remindAt: Date? = nil,
        smartRemindIdle: Bool = false,
        lastRemindedAt: Date? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.isPinned = isPinned
        self.theme = theme
        self.categoryID = categoryID
        self.linkedGroupID = linkedGroupID
        self.subtasks = subtasks
        self.remindAt = remindAt
        self.smartRemindIdle = smartRemindIdle
        self.lastRemindedAt = lastRemindedAt
        self.createdAt = createdAt
        self.completedAt = completedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, isCompleted, isPinned, theme, categoryID, linkedGroupID
        case subtasks, remindAt, smartRemindIdle, lastRemindedAt, createdAt, completedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        theme = try c.decodeIfPresent(GoalTheme.self, forKey: .theme) ?? .glacier
        categoryID = try c.decodeIfPresent(UUID.self, forKey: .categoryID)
        linkedGroupID = try c.decodeIfPresent(UUID.self, forKey: .linkedGroupID)
        subtasks = try c.decodeIfPresent([TodoSubtask].self, forKey: .subtasks) ?? []
        remindAt = try c.decodeIfPresent(Date.self, forKey: .remindAt)
        smartRemindIdle = try c.decodeIfPresent(Bool.self, forKey: .smartRemindIdle) ?? false
        lastRemindedAt = try c.decodeIfPresent(Date.self, forKey: .lastRemindedAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
    }

    var hasSubtasks: Bool { !subtasks.isEmpty }
    var totalSubtaskLeafCount: Int { subtasks.reduce(0) { $0 + $1.leafTotalCount } }
    var completedSubtaskCount: Int { subtasks.reduce(0) { $0 + $1.leafCompletedCount } }
    var remainingSubtaskCount: Int { max(0, totalSubtaskLeafCount - completedSubtaskCount) }
    var totalVisibleSubtaskRows: Int { subtasks.reduce(0) { $0 + $1.totalNodeCount } }

    var nextUnfinishedSubtask: TodoSubtask? {
        nextActionableSubtaskWithParent?.subtask
    }

    var nextActionableSubtaskWithParent: (subtask: TodoSubtask, parentTitle: String)? {
        for sub in subtasks where !sub.isCompleted {
            if let found = sub.nextActionableLeaf(parentTitle: title) {
                return found
            }
        }
        return nil
    }

    func findSubtask(id targetID: UUID) -> TodoSubtask? {
        for sub in subtasks {
            if let found = sub.findSubtask(id: targetID) {
                return found
            }
        }
        return nil
    }

    func parentTitle(forSubtaskID targetID: UUID) -> String {
        for sub in subtasks {
            if let found = sub.findParentTitle(of: targetID, myParentTitle: title) {
                return found
            }
        }
        return title
    }

    func allUnfinishedSubtasks() -> [(subtask: TodoSubtask, parentTitle: String)] {
        var result: [(subtask: TodoSubtask, parentTitle: String)] = []
        for sub in subtasks {
            sub.collectUnfinished(parentTitle: title, into: &result)
        }
        return result
    }

    var subtaskProgress: Double {
        guard !subtasks.isEmpty else { return isCompleted ? 1.0 : 0.0 }
        return Double(completedSubtaskCount) / Double(max(1, totalSubtaskLeafCount))
    }

    var isOneSubtaskAway: Bool {
        !isCompleted && totalSubtaskLeafCount >= 2 && remainingSubtaskCount == 1
    }

    var hasActiveReminder: Bool {
        if isCompleted { return false }
        if remindAt != nil || smartRemindIdle { return true }
        return subtasks.contains(where: \.hasActiveReminderRecursive)
    }
}

/// 桌面小组件的 4 种展示视图模式
enum DesktopDisplayMode: String, Codable, CaseIterable, Identifiable {
    case focusGroup     // 聚焦一个上位大目标（含其全部子项，可切换其他大目标）
    case todos          // 今日待办（支持快捷添加子任务 + 智能提醒）
    case overview       // 总览全部上位大目标 + 独立目标
    case allExpanded    // 全部展开（所有大目标+子项+独立目标一览无余）

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .focusGroup: return "大目标"
        case .todos: return "待办"
        case .overview: return "总览"
        case .allExpanded: return "全部"
        }
    }

    var iconName: String {
        switch self {
        case .focusGroup: return "square.stack.3d.up"
        case .todos: return "checklist"
        case .overview: return "rectangle.grid.1x2"
        case .allExpanded: return "list.bullet.indent"
        }
    }
}

enum WidgetWindowLevelMode: String, Codable, CaseIterable {
    case desktop    // 贴合桌面壁纸上方
    case floating   // 悬浮置顶

    var displayName: String {
        switch self {
        case .desktop: return "贴合桌面"
        case .floating: return "悬浮置顶"
        }
    }
}
