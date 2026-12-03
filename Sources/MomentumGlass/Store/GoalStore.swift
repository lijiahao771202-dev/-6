import AppKit
import Foundation
import SwiftUI

private struct PersistedState: Codable {
    var groups: [GoalGroup]?
    var goals: [GoalItem]
    var todos: [TodoItem]?
    var todoCategories: [TodoCategory]?
    var activeGroupID: UUID?
    var activeGoalID: UUID?
    var soundEnabled: Bool?
    var soundPack: SoundPack?
    var titleRankPack: TitleRankPack?
    var hapticsEnabled: Bool?
    var showDesktopWidget: Bool?
    var displayMode: DesktopDisplayMode?
    var windowLevelMode: WidgetWindowLevelMode?
    var isMiniPillMode: Bool?
    var reminderEnabled: Bool?
    var reminderHour: Int?
    var reminderMinute: Int?
    var reminderStyle: ReminderVisualStyle?
    var reminderPersona: ReminderPersona?
    var wakeUpReminderEnabled: Bool?
    var smartIdleWaitEnabled: Bool?
    var detachedGroupWindowIDs: [UUID]?
    var detachTodoWindow: Bool?
    var detachedTodoIDs: [UUID]?
    var detachedTodoCategoryIDs: [UUID]?
}

enum TodoCategoryFilter: Hashable {
    case all
    case category(UUID)
    case uncategorized
}

struct HeatmapDay: Identifiable {
    let id: Date
    let date: Date
    let count: Int
}

@MainActor
final class GoalStore: ObservableObject {
    @Published var groups: [GoalGroup] = [] {
        didSet { save() }
    }

    @Published var goals: [GoalItem] = [] {
        didSet { save() }
    }

    @Published var todos: [TodoItem] = [] {
        didSet { save() }
    }

    @Published var todoCategories: [TodoCategory] = [] {
        didSet { save() }
    }

    /// 折叠/展开「添加待办」速记框（默认隐藏，保持界面极简清爽）
    @Published var showTodoQuickAdd: Bool = false

    @Published var activeGroupID: UUID? {
        didSet {
            save()
            onDesktopWidgetLayoutChanged?()
        }
    }

    @Published var activeGoalID: UUID? {
        didSet { save() }
    }

    @Published var soundEnabled: Bool = true {
        didSet { save() }
    }

    @Published var soundPack: SoundPack = .droplet {
        didSet { save() }
    }

    @Published var titleRankPack: TitleRankPack = .master {
        didSet { save() }
    }

    @Published var hapticsEnabled: Bool = true {
        didSet { save() }
    }

    @Published var showDesktopWidget: Bool = true {
        didSet {
            save()
            onDesktopWidgetVisibilityChanged?(showDesktopWidget)
        }
    }

    @Published var displayMode: DesktopDisplayMode = .focusGroup {
        didSet {
            save()
            onDesktopWidgetLayoutChanged?()
        }
    }

    @Published var windowLevelMode: WidgetWindowLevelMode = .floating {
        didSet {
            save()
            onWindowLevelChanged?(windowLevelMode)
        }
    }

    @Published var isMiniPillMode: Bool = false {
        didSet {
            if !isMiniPillMode {
                isPillHoverExpanded = false
            }
            save()
        }
    }

    /// 灵动小胶囊模式下，鼠标悬停自动展开的临时状态（纯 SwiftUI 120Hz 弹簧形变，不触碰窗口尺寸）
    @Published var isPillHoverExpanded: Bool = false

    /// 卡片靠右还是靠左停靠（决定小胶囊在画布的右上角还是左上角对齐形变）
    @Published var widgetAlignRight: Bool = true

    var shouldRenderAsMiniPill: Bool {
        isMiniPillMode && !isPillHoverExpanded
    }

    @Published var reminderEnabled: Bool = true {
        didSet { save() }
    }

    @Published var reminderHour: Int = 20 {
        didSet { save() }
    }

    @Published var reminderMinute: Int = 30 {
        didSet { save() }
    }

    @Published var reminderStyle: ReminderVisualStyle = .dynamicIsland {
        didSet { save() }
    }

    @Published var reminderPersona: ReminderPersona = .gentle {
        didSet { save() }
    }

    @Published var wakeUpReminderEnabled: Bool = true {
        didSet { save() }
    }

    @Published var smartIdleWaitEnabled: Bool = true {
        didSet { save() }
    }

    // 运行期智能胶囊联动状态（不落盘）
    @Published var snoozeTargetDate: Date?
    @Published var snoozeWaitingForIdle: Bool = false
    @Published var snoozeGoalTitle: String?
    @Published var silentNudgeMessage: String?

    // 「先做 2 分钟」微启动倒计时状态（同时支持目标和待办/子任务）
    @Published var microSprintGoalID: UUID?
    @Published var microSprintTodoID: UUID?
    @Published var microSprintSubtaskID: UUID?
    @Published var microSprintGoalTitle: String?
    @Published var microSprintRemainingSeconds: Int = 0
    @Published var microSprintTotalSeconds: Int = 120
    private var microSprintTimer: Timer?
    var onMicroSprintFinished: ((GoalItem) -> Void)?
    var onTodoMicroSprintFinished: ((TodoItem, TodoSubtask?) -> Void)?
    var onTodoImmediateReminderRequested: ((TodoItem, TodoSubtask?) -> Void)?

    /// 独立弹出到桌面的上位大目标 ID 列表（每个大目标拥有独立的小组件/小胶囊/位置/大小）
    @Published var detachedGroupWindowIDs: [UUID] = [] {
        didSet {
            save()
            onDetachedGroupWindowsChanged?(detachedGroupWindowIDs)
        }
    }

    /// 是否独立弹出「今日待办」桌面小组件窗口
    @Published var detachTodoWindow: Bool = false {
        didSet {
            save()
            onDetachedTodoWindowChanged?(detachTodoWindow)
        }
    }

    /// 独立弹出到桌面的单个待办任务 ID 列表（每张任务卡片均可独立成窗 / 小胶囊）
    @Published var detachedTodoIDs: [UUID] = [] {
        didSet {
            save()
            onDetachedTodoItemWindowsChanged?(detachedTodoIDs)
        }
    }

    /// 独立弹出到桌面的待办专属分类 ID 列表（例如把「研究生」待办独立成窗/小胶囊）
    @Published var detachedTodoCategoryIDs: [UUID] = [] {
        didSet {
            save()
            onDetachedTodoCategoryWindowsChanged?(detachedTodoCategoryIDs)
        }
    }

    @Published var lastCelebration: CelebrationEvent?

    var onCelebrationTriggered: ((CelebrationEvent) -> Void)?
    var onToastRequested: ((CelebrationEvent) -> Void)?
    var onDesktopWidgetVisibilityChanged: ((Bool) -> Void)?
    var onDesktopWidgetLayoutChanged: (() -> Void)?
    var onWindowLevelChanged: ((WidgetWindowLevelMode) -> Void)?
    var onDetachedGroupWindowsChanged: (([UUID]) -> Void)?
    var onDetachedTodoWindowChanged: ((Bool) -> Void)?
    var onDetachedTodoItemWindowsChanged: (([UUID]) -> Void)?
    var onDetachedTodoCategoryWindowsChanged: (([UUID]) -> Void)?

    private var isLoading = false

    private let storageURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MomentumGlass", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }()

    init() {
        load()
        if goals.isEmpty && groups.isEmpty {
            seedDefaultData()
        }
        if activeGroupID == nil || !groups.contains(where: { $0.id == activeGroupID }) {
            activeGroupID = groups.first?.id
        }
        if activeGoalID == nil || !goals.contains(where: { $0.id == activeGoalID }) {
            activeGoalID = goals.first?.id
        }
        if !UserDefaults.standard.bool(forKey: "didAutoDedupeThemesV1") {
            smartDistributeColors(onlyResolveDuplicates: true)
            UserDefaults.standard.set(true, forKey: "didAutoDedupeThemesV1")
        }
    }

    // MARK: - Queries

    var activeGoal: GoalItem? {
        guard let activeGoalID else { return goals.first }
        return goals.first(where: { $0.id == activeGoalID }) ?? goals.first
    }

    var activeGroup: GoalGroup? {
        guard let activeGroupID else { return groups.first }
        return groups.first(where: { $0.id == activeGroupID }) ?? groups.first
    }

    func childGoals(of groupID: UUID) -> [GoalItem] {
        let base = goals.filter { $0.parentGroupID == groupID }
        return base.filter(\.isPinned) + base.filter { !$0.isPinned }
    }

    var standaloneGoals: [GoalItem] {
        let base = goals.filter { $0.parentGroupID == nil }
        return base.filter(\.isPinned) + base.filter { !$0.isPinned }
    }

    func togglePin(goalID: UUID) {
        guard let idx = goals.firstIndex(where: { $0.id == goalID }) else { return }
        goals[idx].isPinned.toggle()
        if goals[idx].isPinned {
            activeGoalID = goalID
        }
    }

    /// 拖拽重排目标卡片（支持同组内实时换序、越过置顶项自动同步置顶态、以及「全部」模式下跨大目标拖移）
    func moveGoal(fromID: UUID, toID: UUID) {
        guard fromID != toID,
              let fromIdx = goals.firstIndex(where: { $0.id == fromID }),
              let toIdx = goals.firstIndex(where: { $0.id == toID }) else { return }

        let fromGroupID = goals[fromIdx].parentGroupID
        let targetGoal = goals[toIdx]
        let targetGroupID = targetGoal.parentGroupID

        if fromGroupID == targetGroupID {
            // 同组（或同为独立目标）内按当前视觉顺序（置顶在前）精准换序，并回写进原槽位
            var visual = targetGroupID.map { childGoals(of: $0) } ?? standaloneGoals
            guard let vFrom = visual.firstIndex(where: { $0.id == fromID }),
                  let vTo = visual.firstIndex(where: { $0.id == toID }),
                  vFrom != vTo else { return }

            var moved = visual.remove(at: vFrom)
            moved.isPinned = targetGoal.isPinned
            visual.insert(moved, at: vTo)

            let slotIndices = goals.indices.filter { goals[$0].parentGroupID == targetGroupID }
            guard slotIndices.count == visual.count else { return }
            var updated = goals
            for (slot, item) in zip(slotIndices, visual) {
                updated[slot] = item
            }
            goals = updated
        } else {
            // 跨组拖移：移入目标所属大目标（或独立目标）并落在目标卡片位置
            var updated = goals
            var moved = updated.remove(at: fromIdx)
            moved.parentGroupID = targetGroupID
            moved.isPinned = targetGoal.isPinned
            if let insertIdx = updated.firstIndex(where: { $0.id == toID }) {
                updated.insert(moved, at: insertIdx)
            } else {
                updated.append(moved)
            }
            goals = updated
        }
    }

    /// 将目标直接拖入指定大目标（或拖到独立目标区）
    func moveGoalToGroup(goalID: UUID, targetGroupID: UUID?) {
        guard let idx = goals.firstIndex(where: { $0.id == goalID }) else { return }
        guard goals[idx].parentGroupID != targetGroupID else { return }
        goals[idx].parentGroupID = targetGroupID
    }

    /// 拖拽重排上位大目标顺序
    func moveGroup(fromID: UUID, toID: UUID) {
        guard fromID != toID,
              let fromIdx = groups.firstIndex(where: { $0.id == fromID }),
              let toIdx = groups.firstIndex(where: { $0.id == toID }) else { return }
        var updated = groups
        let moved = updated.remove(at: fromIdx)
        updated.insert(moved, at: toIdx)
        groups = updated
    }

    /// 上位大目标综合进度：旗下子目标完成率的算术平均（避免大基数子项稀释小基数子项）
    func groupProgress(for groupID: UUID) -> Double {
        let children = childGoals(of: groupID)
        guard !children.isEmpty else { return 0 }
        let bounded = children.filter { !$0.isUnlimited }
        let targetList = bounded.isEmpty ? children : bounded
        let sum = targetList.reduce(0.0) { $0 + $1.overallProgress }
        return min(1.0, sum / Double(targetList.count))
    }

    func groupPercentageText(for groupID: UUID) -> String {
        let pct = groupProgress(for: groupID) * 100.0
        if pct == 0 || pct >= 100 {
            return String(format: "%.0f%%", pct)
        }
        return String(format: "%.1f%%", pct)
    }

    func rankName(for goal: GoalItem) -> String {
        titleRankPack.rankName(for: goal)
    }

    func rankTierIndex(for goal: GoalItem) -> Int {
        titleRankPack.tierIndex(for: goal)
    }

    func rankName(forGroup groupID: UUID) -> String {
        titleRankPack.rankName(forProgress: groupProgress(for: groupID))
    }

    func rankTierIndex(forGroup groupID: UUID) -> Int {
        titleRankPack.tierIndex(forProgress: groupProgress(for: groupID))
    }

    /// 为新目标智能挑选与同组兄弟不撞色的高区分度主题色
    func recommendedDistinctTheme(forParentGroupID groupID: UUID?) -> GoalTheme {
        let siblings = groupID == nil ? standaloneGoals : childGoals(of: groupID!)
        let used = Set(siblings.map(\.theme))
        let parentTheme = group(for: groupID)?.theme

        // 1. 优先选同组未用过且与父组也不同的颜色
        if let ideal = GoalTheme.smartOrder.first(where: { !used.contains($0) && $0 != parentTheme }) {
            return ideal
        }
        // 2. 其次选同组未用过的颜色
        if let unused = GoalTheme.smartOrder.first(where: { !used.contains($0) }) {
            return unused
        }
        // 3. 全部 6 色都用满时，选使用次数最少且与最后一个兄弟不同的颜色
        let lastTheme = siblings.last?.theme
        let counts = Dictionary(grouping: siblings, by: \.theme).mapValues(\.count)
        return GoalTheme.smartOrder
            .sorted { (counts[$0] ?? 0) < (counts[$1] ?? 0) }
            .first(where: { $0 != lastTheme }) ?? .glacier
    }

    /// 一键智能区分配色：自动将同组内撞色的子目标错开为高辨识度色盘
    func smartDistributeColors(onlyResolveDuplicates: Bool = false) {
        let bucketIDs: [UUID?] = groups.map { Optional($0.id) } + [nil]
        var changed = false

        for gid in bucketIDs {
            let memberIndices = goals.indices.filter { goals[$0].parentGroupID == gid }
            guard memberIndices.count >= 2 else { continue }
            let parentTheme = group(for: gid)?.theme

            if onlyResolveDuplicates {
                var seen = Set<GoalTheme>()
                for idx in memberIndices {
                    let current = goals[idx].theme
                    if seen.contains(current) {
                        if let replacement = GoalTheme.smartOrder.first(where: { !seen.contains($0) && $0 != parentTheme })
                            ?? GoalTheme.smartOrder.first(where: { !seen.contains($0) }) {
                            goals[idx].theme = replacement
                            seen.insert(replacement)
                            changed = true
                        }
                    } else {
                        seen.insert(current)
                    }
                }
            } else {
                let palette = GoalTheme.smartOrder.filter { $0 != parentTheme } + GoalTheme.smartOrder.filter { $0 == parentTheme }
                for (offset, idx) in memberIndices.enumerated() {
                    let nextTheme = palette[offset % palette.count]
                    if goals[idx].theme != nextTheme {
                        goals[idx].theme = nextTheme
                        changed = true
                    }
                }
            }
        }

        if changed {
            save()
        }
    }

    func nextRankHint(for goal: GoalItem) -> String? {
        titleRankPack.nextRankHint(for: goal)
    }

    /// 临门一脚诱惑提示：当再点 1 次就能通关 / 晋升称号 / 今日达标 / 升阶段时返回提示
    struct OneClickTeaser: Equatable {
        let text: String
        let isStageFinale: Bool
        let isMajor: Bool
    }

    func oneClickTeaser(for goal: GoalItem) -> OneClickTeaser? {
        guard goal.isUnlimited || !goal.isCompleted else { return nil }
        let step = max(1, goal.stepSize)
        let nextCount = goal.isUnlimited ? (goal.currentCount + step) : min(goal.targetCount, goal.currentCount + step)

        let remainingInStage = goal.stageSize - goal.stageCount
        let isStageFinale = goal.stageSize >= 2 && goal.stageCount > 0 && remainingInStage <= step

        // 优先级 1：再点 1 次 100% 通关
        if !goal.isUnlimited && nextCount >= goal.targetCount {
            return OneClickTeaser(text: "🔥 差 1 次通关！", isStageFinale: isStageFinale, isMajor: true)
        }

        // 优先级 2：再点 1 次晋升新称号
        var simulated = goal
        simulated.currentCount = nextCount
        let currentRank = titleRankPack.rankName(for: goal)
        let nextRank = titleRankPack.rankName(for: simulated)
        if nextRank != currentRank {
            return OneClickTeaser(text: "👑 差 1 次晋升「\(nextRank)」", isStageFinale: isStageFinale, isMajor: true)
        }

        // 优先级 3：再点 1 次达成今日小目标
        if goal.dailyTarget > 0 && !goal.isDailyTargetMet && (goal.todayCount + step) >= goal.dailyTarget {
            return OneClickTeaser(text: "🎯 差 1 次今日达标", isStageFinale: isStageFinale, isMajor: true)
        }

        // 优先级 4：再点 1 次填满当前阶段升级
        if isStageFinale {
            return OneClickTeaser(text: "✨ 差 1 次升 Lv.\(goal.currentLevel + 1)", isStageFinale: true, isMajor: false)
        }

        return nil
    }

    func groupTodayCount(for groupID: UUID) -> Int {
        childGoals(of: groupID).reduce(0) { $0 + $1.todayCount }
    }

    func groupCompletedSummary(for groupID: UUID) -> (completed: Int, total: Int) {
        let children = childGoals(of: groupID)
        let done = children.filter(\.isCompleted).count
        return (done, children.count)
    }

    func group(for id: UUID?) -> GoalGroup? {
        guard let id else { return nil }
        return groups.first(where: { $0.id == id })
    }

    // MARK: - Selection & Navigation

    func selectGoal(_ id: UUID) {
        activeGoalID = id
        if let goal = goals.first(where: { $0.id == id }), let gid = goal.parentGroupID {
            activeGroupID = gid
        }
    }

    func selectGroup(_ id: UUID) {
        activeGroupID = id
        if let firstChild = childGoals(of: id).first {
            activeGoalID = firstChild.id
        }
    }

    func cycleActiveGroup(forward: Bool) {
        guard groups.count > 1 else { return }
        guard let currentID = activeGroup?.id,
              let idx = groups.firstIndex(where: { $0.id == currentID }) else {
            activeGroupID = groups.first?.id
            return
        }
        let nextIdx = forward
            ? (idx + 1) % groups.count
            : (idx - 1 + groups.count) % groups.count
        selectGroup(groups[nextIdx].id)
    }

    // MARK: - Increment & Decrement

    func incrementActive(by amount: Int? = nil, showToast: Bool = false) {
        guard let goal = activeGoal else { return }
        let delta = amount ?? goal.stepSize
        increment(goalID: goal.id, by: delta, showToast: showToast)
    }

    /// 供全局快捷键 ⌥⇧1 / ⌥⇧2 / ⌥⇧3 调用
    func incrementGoalAtIndex(_ index: Int, showToast: Bool = true) {
        let candidates: [GoalItem]
        if displayMode == .focusGroup, let group = activeGroup {
            let children = childGoals(of: group.id)
            candidates = children.isEmpty ? goals : children
        } else {
            candidates = goals
        }
        guard index >= 0 && index < candidates.count else { return }
        let target = candidates[index]
        increment(goalID: target.id, by: target.stepSize, showToast: showToast)
    }

    func increment(goalID: UUID, by amount: Int? = nil, showToast: Bool = false) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        let oldGoal = goals[index]
        let oldToday = oldGoal.todayCount
        let delta = max(1, amount ?? oldGoal.stepSize)

        let oldCount = oldGoal.currentCount
        let newCount: Int
        if oldGoal.isUnlimited {
            newCount = oldCount + delta
        } else {
            newCount = min(oldGoal.targetCount, oldCount + delta)
        }
        let actualDelta = newCount - oldCount

        if actualDelta <= 0 {
            let event = CelebrationEvent(
                goalID: oldGoal.id,
                parentGroupID: oldGoal.parentGroupID,
                goalTitle: oldGoal.title,
                delta: delta,
                newCount: oldGoal.currentCount,
                targetCount: oldGoal.targetCount,
                isUnlimited: oldGoal.isUnlimited,
                theme: oldGoal.theme,
                kind: .goalCompleted,
                rarity: .legendary,
                visualStyle: .fireworkBloom,
                isFeverActive: isFeverModeActive,
                message: "🎉 已 100% 达成「\(oldGoal.title)」！"
            )
            triggerFeedback(event: event, showToast: showToast)
            return
        }

        goals[index].currentCount = newCount
        goals[index].logs.append(CheckInLog(delta: actualDelta))
        let updated = goals[index]
        activeGoalID = updated.id
        if let gid = updated.parentGroupID {
            activeGroupID = gid
        }

        let fever = isFeverModeActive
        let rarity = rollRarity(feverActive: fever)
        let oldRank = titleRankPack.rankName(for: oldGoal)
        let newRank = titleRankPack.rankName(for: updated)
        let promotedRank: String? = (oldRank != newRank) ? newRank : nil
        let kind = classifyCelebration(oldCount: oldCount, newCount: newCount, oldToday: oldToday, promotedRank: promotedRank, rarity: rarity, goal: updated)
        let style = pickVisualStyle(kind: kind, rarity: rarity)
        let message = makeEncouragement(kind: kind, rarity: rarity, goal: updated, delta: actualDelta, fever: fever)

        let event = CelebrationEvent(
            goalID: updated.id,
            parentGroupID: updated.parentGroupID,
            goalTitle: updated.title,
            delta: actualDelta,
            newCount: updated.currentCount,
            targetCount: updated.targetCount,
            isUnlimited: updated.isUnlimited,
            theme: updated.theme,
            kind: kind,
            rarity: rarity,
            visualStyle: style,
            isFeverActive: fever,
            message: message
        )
        triggerFeedback(event: event, showToast: showToast)
    }

    func decrement(goalID: UUID) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        guard goals[index].currentCount > 0 else { return }

        // 优先撤销上一次正向记录的增量（如果是步长/自由累计输入，撤销更符合直觉）
        let undoAmount: Int
        if let lastPositive = goals[index].logs.last, lastPositive.delta > 0 {
            undoAmount = min(goals[index].currentCount, lastPositive.delta)
        } else {
            undoAmount = min(goals[index].currentCount, goals[index].stepSize)
        }

        goals[index].currentCount -= undoAmount
        goals[index].logs.append(CheckInLog(delta: -undoAmount))

        if soundEnabled {
            SoundEngine.shared.playUndo()
        }
        if hapticsEnabled {
            HapticEngine.triggerUndo()
        }
    }

    // MARK: - CRUD (Groups & Goals)

    @discardableResult
    func addGroup(title: String, icon: String, theme: GoalTheme) -> GoalGroup? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let group = GoalGroup(title: trimmed, icon: icon, theme: theme)
        groups.append(group)
        activeGroupID = group.id
        onDesktopWidgetLayoutChanged?()
        return group
    }

    func updateGroup(_ group: GoalGroup) {
        guard let idx = groups.firstIndex(where: { $0.id == group.id }) else { return }
        groups[idx] = group
    }

    func deleteGroup(_ id: UUID) {
        // 删除上位大目标时，将其子目标转为独立目标，绝不丢失用户已有进度
        for idx in goals.indices where goals[idx].parentGroupID == id {
            goals[idx].parentGroupID = nil
        }
        groups.removeAll { $0.id == id }
        detachedGroupWindowIDs.removeAll { $0 == id }
        if activeGroupID == id {
            activeGroupID = groups.first?.id
        }
        onDesktopWidgetLayoutChanged?()
    }

    func isGroupDetached(_ groupID: UUID) -> Bool {
        detachedGroupWindowIDs.contains(groupID)
    }

    func toggleDetachedGroupWindow(_ groupID: UUID) {
        if let idx = detachedGroupWindowIDs.firstIndex(of: groupID) {
            detachedGroupWindowIDs.remove(at: idx)
        } else {
            detachedGroupWindowIDs.append(groupID)
        }
    }

    func addGoal(
        parentGroupID: UUID?,
        title: String,
        unit: String,
        icon: String,
        targetCount: Int,
        stageSize: Int,
        stepSize: Int,
        dailyTarget: Int = 0,
        inputMode: GoalInputMode,
        isUnlimited: Bool,
        theme: GoalTheme
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newGoal = GoalItem(
            parentGroupID: parentGroupID,
            title: trimmed,
            unit: unit.isEmpty ? "次" : unit,
            icon: icon,
            currentCount: 0,
            targetCount: max(1, targetCount),
            stageSize: max(1, stageSize),
            stepSize: max(1, stepSize),
            dailyTarget: max(0, dailyTarget),
            inputMode: inputMode,
            isUnlimited: isUnlimited,
            theme: theme
        )
        goals.append(newGoal)
        activeGoalID = newGoal.id
        if let parentGroupID {
            activeGroupID = parentGroupID
        }
        onDesktopWidgetLayoutChanged?()
    }

    func updateGoal(_ goal: GoalItem) {
        guard let index = goals.firstIndex(where: { $0.id == goal.id }) else { return }
        goals[index] = goal
        onDesktopWidgetLayoutChanged?()
    }

    func deleteGoal(_ id: UUID) {
        goals.removeAll { $0.id == id }
        if activeGoalID == id {
            activeGoalID = goals.first?.id
        }
        onDesktopWidgetLayoutChanged?()
    }

    // MARK: - Heatmap, Stats & Backup

    /// 过去 N 天所有目标的每日总推进次数（用于 GitHub 风格努力足迹热力图）
    func heatmapDays(count: Int = 28) -> [HeatmapDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var buckets: [Date: Int] = [:]

        for goal in goals {
            for log in goal.logs where log.delta > 0 {
                let day = cal.startOfDay(for: log.timestamp)
                buckets[day, default: 0] += log.delta
            }
        }

        return (0..<count).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return HeatmapDay(id: date, date: date, count: buckets[date] ?? 0)
        }
    }

    var totalTodayAllGoals: Int {
        goals.reduce(0) { $0 + $1.todayCount }
    }

    var yesterdayTotalAllGoals: Int {
        let cal = Calendar.current
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: Date())) else { return 0 }
        return goals.flatMap(\.logs)
            .filter { $0.delta > 0 && cal.isDate($0.timestamp, inSameDayAs: yesterday) }
            .reduce(0) { $0 + $1.delta }
    }

    /// 自动学习过去 14 天推进最活跃的黄金时段（小时）
    var learnedPeakHour: Int? {
        let cal = Calendar.current
        guard let cutoff = cal.date(byAdding: .day, value: -14, to: Date()) else { return nil }
        let recent = goals.flatMap(\.logs).filter { $0.delta > 0 && $0.timestamp >= cutoff }
        guard recent.count >= 6 else { return nil }
        var hourBuckets: [Int: Int] = [:]
        for log in recent {
            let h = cal.component(.hour, from: log.timestamp)
            hourBuckets[h, default: 0] += 1
        }
        return hourBuckets.max(by: { $0.value < $1.value })?.key
    }

    var isMicroSprintActive: Bool {
        microSprintRemainingSeconds > 0 && (microSprintGoalID != nil || microSprintTodoID != nil)
    }

    func startMicroSprint(for goal: GoalItem, seconds: Int = 120) {
        microSprintTimer?.invalidate()
        microSprintGoalID = goal.id
        microSprintTodoID = nil
        microSprintSubtaskID = nil
        microSprintGoalTitle = goal.title
        microSprintTotalSeconds = max(10, seconds)
        microSprintRemainingSeconds = max(10, seconds)
        silentNudgeMessage = nil

        microSprintTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickMicroSprint()
            }
        }
    }

    func startTodoMicroSprint(todo: TodoItem, subtask: TodoSubtask? = nil, seconds: Int = 120) {
        microSprintTimer?.invalidate()
        microSprintGoalID = nil
        microSprintTodoID = todo.id
        microSprintSubtaskID = subtask?.id
        microSprintGoalTitle = subtask?.title ?? todo.title
        microSprintTotalSeconds = max(10, seconds)
        microSprintRemainingSeconds = max(10, seconds)
        silentNudgeMessage = nil

        microSprintTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickMicroSprint()
            }
        }
    }

    func cancelMicroSprint() {
        microSprintTimer?.invalidate()
        microSprintTimer = nil
        microSprintRemainingSeconds = 0
        microSprintGoalID = nil
        microSprintTodoID = nil
        microSprintSubtaskID = nil
        microSprintGoalTitle = nil
    }

    private func tickMicroSprint() {
        if microSprintRemainingSeconds > 1 {
            microSprintRemainingSeconds -= 1
        } else {
            let finishedGoalID = microSprintGoalID
            let finishedTodoID = microSprintTodoID
            let finishedSubtaskID = microSprintSubtaskID
            cancelMicroSprint()
            if soundEnabled {
                SoundEngine.shared.play(for: .stageClear(newLevel: 2), pack: soundPack)
            }
            if hapticsEnabled {
                HapticEngine.trigger(for: .stageClear(newLevel: 2))
            }
            if let fid = finishedGoalID, let goal = goals.first(where: { $0.id == fid }) {
                onMicroSprintFinished?(goal)
            } else if let tid = finishedTodoID, let todo = todos.first(where: { $0.id == tid }) {
                let sub = finishedSubtaskID.flatMap { todo.findSubtask(id: $0) }
                onTodoMicroSprintFinished?(todo, sub)
            }
        }
    }

    // MARK: - Todo 待办模式（支持快捷子任务 + 智能提醒 + 清零庆祝）

    var activeTodos: [TodoItem] {
        activeTodos(matching: .all)
    }

    var completedTodos: [TodoItem] {
        completedTodos(matching: .all)
    }

    func activeTodos(matching filter: TodoCategoryFilter) -> [TodoItem] {
        let base = filteredTodos(matching: filter).filter { !$0.isCompleted }
        let pinned = base.filter(\.isPinned)
        let unpinned = base.filter { !$0.isPinned }
        return pinned + unpinned
    }

    func completedTodos(matching filter: TodoCategoryFilter) -> [TodoItem] {
        filteredTodos(matching: filter)
            .filter(\.isCompleted)
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }

    private func filteredTodos(matching filter: TodoCategoryFilter) -> [TodoItem] {
        switch filter {
        case .all:
            return todos
        case .category(let cid):
            return todos.filter { $0.categoryID == cid }
        case .uncategorized:
            return todos.filter { $0.categoryID == nil }
        }
    }

    /// 统计今日待办完成进度（支持按待办专属分类筛选；有子任务的按子任务步数计）
    var todoProgressSummary: (done: Int, total: Int, progress: Double, remaining: Int) {
        todoProgressSummary(matching: .all)
    }

    func todoProgressSummary(matching filter: TodoCategoryFilter) -> (done: Int, total: Int, progress: Double, remaining: Int) {
        var done = 0
        var total = 0
        for item in filteredTodos(matching: filter) {
            if item.subtasks.isEmpty {
                total += 1
                if item.isCompleted { done += 1 }
            } else {
                total += item.totalSubtaskLeafCount
                done += item.completedSubtaskCount
            }
        }
        let progress = total > 0 ? Double(done) / Double(total) : 0.0
        return (done, total, progress, max(0, total - done))
    }

    func todoCategory(for id: UUID?) -> TodoCategory? {
        guard let id else { return nil }
        return todoCategories.first(where: { $0.id == id })
    }

    @discardableResult
    func addTodoCategory(name: String, theme: GoalTheme? = nil) -> TodoCategory? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = todoCategories.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let used = Set(todoCategories.map(\.theme))
        let picked = theme
            ?? GoalTheme.smartOrder.first(where: { !used.contains($0) })
            ?? GoalTheme.smartOrder[todoCategories.count % GoalTheme.smartOrder.count]
        let cat = TodoCategory(name: trimmed, theme: picked)
        todoCategories.append(cat)
        return cat
    }

    func deleteTodoCategory(id: UUID) {
        todoCategories.removeAll { $0.id == id }
        detachedTodoCategoryIDs.removeAll { $0 == id }
        for idx in todos.indices where todos[idx].categoryID == id {
            todos[idx].categoryID = nil
        }
    }

    func isTodoCategoryWindowDetached(_ id: UUID) -> Bool {
        detachedTodoCategoryIDs.contains(id)
    }

    func toggleDetachedTodoCategoryWindow(_ id: UUID) {
        if let idx = detachedTodoCategoryIDs.firstIndex(of: id) {
            detachedTodoCategoryIDs.remove(at: idx)
        } else if todoCategories.contains(where: { $0.id == id }) {
            detachedTodoCategoryIDs.append(id)
        }
    }

    func setTodoCategory(todoID: UUID, categoryID: UUID?) {
        guard let idx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        todos[idx].categoryID = categoryID
        if let cid = categoryID, let cat = todoCategory(for: cid) {
            todos[idx].theme = cat.theme
        }
    }

    /// 快捷新建待办：支持中文智能日期（如「明天下午3点 交报告」）+ 冒号拆子任务（自动避开 14:30 时间冒号）
    @discardableResult
    func addTodo(rawInput: String, theme: GoalTheme? = nil, categoryID: UUID? = nil, explicitRemindAt: Date? = nil) -> TodoItem? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var mainRaw = trimmed
        var parsedSubtasks: [TodoSubtask] = []

        // 寻找用于拆解子任务的冒号（跳过 14:30 这类前后都是数字的时间冒号）
        if let colonIndex = findSubtaskSeparatorColon(in: trimmed) {
            let prefix = String(trimmed[..<colonIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = String(trimmed[trimmed.index(after: colonIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty && !suffix.isEmpty {
                let parts = suffix
                    .components(separatedBy: CharacterSet(charactersIn: ",，、;；"))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if !parts.isEmpty {
                    mainRaw = prefix
                    parsedSubtasks = parts.map { part in
                        if let parsed = SmartDateParser.parse(part) {
                            return TodoSubtask(title: parsed.cleanedTitle, remindAt: parsed.date)
                        }
                        return TodoSubtask(title: part)
                    }
                }
            }
        }

        var mainTitle = mainRaw
        var resolvedRemindAt = explicitRemindAt
        if resolvedRemindAt == nil, let parsed = SmartDateParser.parse(mainRaw) {
            mainTitle = parsed.cleanedTitle
            resolvedRemindAt = parsed.date
        }

        let usedThemes = Set(activeTodos.map(\.theme))
        let pickedTheme = theme
            ?? todoCategory(for: categoryID)?.theme
            ?? GoalTheme.smartOrder.first(where: { !usedThemes.contains($0) })
            ?? GoalTheme.smartOrder[todos.count % GoalTheme.smartOrder.count]

        let newTodo = TodoItem(
            title: mainTitle,
            theme: pickedTheme,
            categoryID: categoryID,
            subtasks: parsedSubtasks,
            remindAt: resolvedRemindAt
        )
        todos.append(newTodo)
        return newTodo
    }

    private func findSubtaskSeparatorColon(in text: String) -> String.Index? {
        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == ":" || ch == "：" {
                let prevIsDigit: Bool = idx > text.startIndex && text[text.index(before: idx)].isNumber
                let nextIdx = text.index(after: idx)
                let nextIsDigit: Bool = nextIdx < text.endIndex && text[nextIdx].isNumber
                if !(prevIsDigit && nextIsDigit) {
                    return idx
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    /// 快捷添加子任务（支持向主待办添加，也支持向任意层级的子任务继续嵌套添加子任务！）
    @discardableResult
    func addSubtask(
        to todoID: UUID,
        parentSubtaskID: UUID? = nil,
        title: String,
        remindAt: Date? = nil,
        smartRemindIdle: Bool = false
    ) -> TodoSubtask? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = todos.firstIndex(where: { $0.id == todoID }) else { return nil }

        var finalTitle = trimmed
        var finalRemindAt = remindAt
        if finalRemindAt == nil, let parsed = SmartDateParser.parse(trimmed) {
            finalTitle = parsed.cleanedTitle
            finalRemindAt = parsed.date
        }

        let sub = TodoSubtask(title: finalTitle, remindAt: finalRemindAt, smartRemindIdle: smartRemindIdle)
        if let parentSubID = parentSubtaskID {
            guard insertChildSubtask(sub, under: parentSubID, in: &todos[idx].subtasks) else {
                return nil
            }
        } else {
            todos[idx].subtasks.append(sub)
        }

        if todos[idx].isCompleted {
            todos[idx].isCompleted = false
            todos[idx].completedAt = nil
        }
        onDesktopWidgetLayoutChanged?()
        return sub
    }

    func renameTodo(id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[idx].title = trimmed
    }

    func renameSubtask(todoID: UUID, subtaskID: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let tIdx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        _ = mutateSubtask(id: subtaskID, in: &todos[tIdx].subtasks) { node in
            node.title = trimmed
        }
    }

    func toggleTodo(id: UUID) {
        guard let idx = todos.firstIndex(where: { $0.id == id }) else { return }
        let becomingDone = !todos[idx].isCompleted
        todos[idx].isCompleted = becomingDone
        todos[idx].completedAt = becomingDone ? Date() : nil
        if becomingDone {
            todos[idx].remindAt = nil
            todos[idx].smartRemindIdle = false
            setAllSubtasksCompleted(true, in: &todos[idx].subtasks)
            triggerTodoCelebration(
                todo: todos[idx],
                subtask: nil,
                allCleared: activeTodos.isEmpty && !todos.isEmpty
            )
        } else {
            if soundEnabled { SoundEngine.shared.playUndo() }
            if hapticsEnabled { HapticEngine.triggerUndo() }
        }
    }

    func toggleSubtask(todoID: UUID, subtaskID: UUID) {
        guard let tIdx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        var toggledNode: TodoSubtask?
        var becomingDone = false

        let found = toggleSubtaskRecursive(id: subtaskID, in: &todos[tIdx].subtasks, toggled: &toggledNode, becameDone: &becomingDone)
        guard found, let sub = toggledNode else { return }

        if becomingDone {
            let allTopDone = !todos[tIdx].subtasks.isEmpty && todos[tIdx].subtasks.allSatisfy(\.isCompleted)
            if allTopDone {
                todos[tIdx].isCompleted = true
                todos[tIdx].completedAt = Date()
                todos[tIdx].remindAt = nil
                todos[tIdx].smartRemindIdle = false
                triggerTodoCelebration(
                    todo: todos[tIdx],
                    subtask: sub,
                    allCleared: activeTodos.isEmpty && !todos.isEmpty,
                    parentJustCompleted: true
                )
            } else {
                triggerTodoCelebration(
                    todo: todos[tIdx],
                    subtask: sub,
                    allCleared: false,
                    parentJustCompleted: false
                )
            }
        } else {
            if todos[tIdx].isCompleted {
                todos[tIdx].isCompleted = false
                todos[tIdx].completedAt = nil
            }
            if soundEnabled { SoundEngine.shared.playUndo() }
            if hapticsEnabled { HapticEngine.triggerUndo() }
        }
    }

    func toggleTodoPin(id: UUID) {
        guard let idx = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[idx].isPinned.toggle()
    }

    func deleteTodo(id: UUID) {
        todos.removeAll { $0.id == id }
        detachedTodoIDs.removeAll { $0 == id }
    }

    /// 拖拽排序主待办（支持任意分类视图内流畅换序，跨置顶区自动同步置顶状态）
    func moveTodo(fromID: UUID, toID: UUID) {
        guard fromID != toID,
              let fromIdx = todos.firstIndex(where: { $0.id == fromID }),
              let toIdx = todos.firstIndex(where: { $0.id == toID }) else { return }
        var item = todos.remove(at: fromIdx)
        item.isPinned = todos[toIdx > fromIdx ? toIdx - 1 : toIdx].isPinned
        let insertIdx = toIdx > fromIdx ? toIdx : toIdx
        todos.insert(item, at: min(todos.count, max(0, insertIdx)))
    }

    /// 拖拽排序子任务（支持同级换序，也支持跨层级拖拽，自带防循环保护）
    func moveSubtask(in todoID: UUID, fromSubtaskID: UUID, toSubtaskID: UUID) {
        guard fromSubtaskID != toSubtaskID,
              let tIdx = todos.firstIndex(where: { $0.id == todoID }) else { return }

        // 防止把父子任务拖进自己的后代里造成死循环
        if let movingNode = todos[tIdx].findSubtask(id: fromSubtaskID),
           movingNode.findSubtask(id: toSubtaskID) != nil {
            return
        }

        // 先尝试同级数组内直接换序（最顺滑）
        if reorderSiblingSubtask(fromID: fromSubtaskID, toID: toSubtaskID, in: &todos[tIdx].subtasks) {
            return
        }

        // 跨层级移动：先摘出，再插入到目标位置旁
        guard let extracted = extractSubtaskRecursive(id: fromSubtaskID, in: &todos[tIdx].subtasks) else { return }
        if !insertSubtaskNextTo(extracted, targetID: toSubtaskID, in: &todos[tIdx].subtasks) {
            todos[tIdx].subtasks.append(extracted)
        }
    }

    private func reorderSiblingSubtask(fromID: UUID, toID: UUID, in list: inout [TodoSubtask]) -> Bool {
        if let fIdx = list.firstIndex(where: { $0.id == fromID }),
           let tIdx = list.firstIndex(where: { $0.id == toID }) {
            let item = list.remove(at: fIdx)
            list.insert(item, at: tIdx)
            return true
        }
        for idx in list.indices {
            if reorderSiblingSubtask(fromID: fromID, toID: toID, in: &list[idx].subtasks) {
                return true
            }
        }
        return false
    }

    private func extractSubtaskRecursive(id targetID: UUID, in list: inout [TodoSubtask]) -> TodoSubtask? {
        if let idx = list.firstIndex(where: { $0.id == targetID }) {
            return list.remove(at: idx)
        }
        for idx in list.indices {
            if let found = extractSubtaskRecursive(id: targetID, in: &list[idx].subtasks) {
                return found
            }
        }
        return nil
    }

    private func insertSubtaskNextTo(_ node: TodoSubtask, targetID: UUID, in list: inout [TodoSubtask]) -> Bool {
        if let idx = list.firstIndex(where: { $0.id == targetID }) {
            list.insert(node, at: idx)
            return true
        }
        for idx in list.indices {
            if insertSubtaskNextTo(node, targetID: targetID, in: &list[idx].subtasks) {
                return true
            }
        }
        return false
    }

    func isTodoWindowDetached(_ id: UUID) -> Bool {
        detachedTodoIDs.contains(id)
    }

    func toggleDetachedTodoItemWindow(_ id: UUID) {
        if let idx = detachedTodoIDs.firstIndex(of: id) {
            detachedTodoIDs.remove(at: idx)
        } else if todos.contains(where: { $0.id == id }) {
            detachedTodoIDs.append(id)
        }
    }

    func deleteSubtask(todoID: UUID, subtaskID: UUID) {
        guard let tIdx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        if removeSubtaskRecursive(id: subtaskID, in: &todos[tIdx].subtasks) {
            if !todos[tIdx].subtasks.isEmpty && todos[tIdx].subtasks.allSatisfy(\.isCompleted) {
                todos[tIdx].isCompleted = true
                todos[tIdx].completedAt = Date()
            }
            onDesktopWidgetLayoutChanged?()
        }
    }

    func clearCompletedTodos() {
        todos.removeAll { $0.isCompleted }
    }

    func scheduleTodoReminder(todoID: UUID, remindAt: Date?, smartIdle: Bool) {
        guard let idx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        todos[idx].remindAt = remindAt
        todos[idx].smartRemindIdle = smartIdle
    }

    func scheduleSubtaskReminder(todoID: UUID, subtaskID: UUID, remindAt: Date?, smartIdle: Bool) {
        guard let tIdx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        _ = mutateSubtask(id: subtaskID, in: &todos[tIdx].subtasks) { node in
            node.remindAt = remindAt
            node.smartRemindIdle = smartIdle
        }
    }

    func markTodoReminded(todoID: UUID) {
        guard let idx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        todos[idx].remindAt = nil
        todos[idx].smartRemindIdle = false
        todos[idx].lastRemindedAt = Date()
    }

    func markSubtaskReminded(todoID: UUID, subtaskID: UUID) {
        guard let tIdx = todos.firstIndex(where: { $0.id == todoID }) else { return }
        _ = mutateSubtask(id: subtaskID, in: &todos[tIdx].subtasks) { node in
            node.remindAt = nil
            node.smartRemindIdle = false
            node.lastRemindedAt = Date()
        }
    }

    func triggerImmediateTodoReminder(todoID: UUID, subtaskID: UUID? = nil) {
        guard let todo = todos.first(where: { $0.id == todoID }) else { return }
        let sub = subtaskID.flatMap { todo.findSubtask(id: $0) }
        onTodoImmediateReminderRequested?(todo, sub)
    }

    // MARK: - 递归子任务树辅助函数

    private func insertChildSubtask(_ child: TodoSubtask, under parentID: UUID, in list: inout [TodoSubtask]) -> Bool {
        for idx in list.indices {
            if list[idx].id == parentID {
                list[idx].subtasks.append(child)
                if list[idx].isCompleted {
                    list[idx].isCompleted = false
                    list[idx].completedAt = nil
                }
                return true
            }
            if insertChildSubtask(child, under: parentID, in: &list[idx].subtasks) {
                if list[idx].isCompleted {
                    list[idx].isCompleted = false
                    list[idx].completedAt = nil
                }
                return true
            }
        }
        return false
    }

    private func mutateSubtask(id targetID: UUID, in list: inout [TodoSubtask], body: (inout TodoSubtask) -> Void) -> Bool {
        for idx in list.indices {
            if list[idx].id == targetID {
                body(&list[idx])
                return true
            }
            if mutateSubtask(id: targetID, in: &list[idx].subtasks, body: body) {
                return true
            }
        }
        return false
    }

    private func setAllSubtasksCompleted(_ done: Bool, in list: inout [TodoSubtask]) {
        for idx in list.indices {
            list[idx].isCompleted = done
            list[idx].completedAt = done ? Date() : nil
            if done {
                list[idx].remindAt = nil
                list[idx].smartRemindIdle = false
            }
            setAllSubtasksCompleted(done, in: &list[idx].subtasks)
        }
    }

    private func toggleSubtaskRecursive(
        id targetID: UUID,
        in list: inout [TodoSubtask],
        toggled: inout TodoSubtask?,
        becameDone: inout Bool
    ) -> Bool {
        for idx in list.indices {
            if list[idx].id == targetID {
                let nextState = !list[idx].isCompleted
                list[idx].isCompleted = nextState
                list[idx].completedAt = nextState ? Date() : nil
                if nextState {
                    list[idx].remindAt = nil
                    list[idx].smartRemindIdle = false
                    setAllSubtasksCompleted(true, in: &list[idx].subtasks)
                }
                toggled = list[idx]
                becameDone = nextState
                return true
            }
            if toggleSubtaskRecursive(id: targetID, in: &list[idx].subtasks, toggled: &toggled, becameDone: &becameDone) {
                if becameDone {
                    // 子级全部完成后自动勾选父级子任务
                    if !list[idx].subtasks.isEmpty && list[idx].subtasks.allSatisfy(\.isCompleted) {
                        list[idx].isCompleted = true
                        list[idx].completedAt = Date()
                        list[idx].remindAt = nil
                        list[idx].smartRemindIdle = false
                    }
                } else if list[idx].isCompleted {
                    // 子级取消完成后，父级同步取消完成
                    list[idx].isCompleted = false
                    list[idx].completedAt = nil
                }
                return true
            }
        }
        return false
    }

    private func removeSubtaskRecursive(id targetID: UUID, in list: inout [TodoSubtask]) -> Bool {
        if let directIdx = list.firstIndex(where: { $0.id == targetID }) {
            list.remove(at: directIdx)
            return true
        }
        for idx in list.indices {
            if removeSubtaskRecursive(id: targetID, in: &list[idx].subtasks) {
                if !list[idx].subtasks.isEmpty && list[idx].subtasks.allSatisfy(\.isCompleted) {
                    list[idx].isCompleted = true
                    list[idx].completedAt = Date()
                }
                return true
            }
        }
        return false
    }

    private func triggerTodoCelebration(
        todo: TodoItem,
        subtask: TodoSubtask?,
        allCleared: Bool,
        parentJustCompleted: Bool = true
    ) {
        let summary = todoProgressSummary
        let kind: CelebrationKind
        let rarity: DropRarity
        let style: CelebrationVisualStyle
        let message: String

        if allCleared {
            kind = .goalCompleted
            rarity = .legendary
            style = .fireworkBloom
            message = "🏆 今日待办全部清零（\(summary.done)/\(summary.total)），太痛快了！"
        } else if parentJustCompleted {
            kind = .stageClear(newLevel: max(1, summary.done))
            rarity = .epic
            style = Bool.random() ? .fireworkBloom : .auroraSweep
            message = subtask != nil
                ? "✨ 「\(todo.title)」全部子任务达成！"
                : "✓ 已搞定「\(todo.title)」· 今日还剩 \(summary.remaining) 项"
        } else {
            let doneCount = todo.completedSubtaskCount
            let totalCount = max(1, todo.totalSubtaskLeafCount)
            kind = .increment(stepInStage: doneCount, stageSize: totalCount)
            rarity = .common
            style = .confettiBurst
            let left = todo.remainingSubtaskCount
            message = left == 1
                ? "🔥 「\(todo.title)」只差最后 1 个子任务啦！"
                : "✓ 完成子任务「\(subtask?.title ?? "")」（\(doneCount)/\(totalCount)）"
        }

        let event = CelebrationEvent(
            goalID: todo.id,
            parentGroupID: todo.linkedGroupID,
            goalTitle: subtask?.title ?? todo.title,
            delta: 1,
            newCount: summary.done,
            targetCount: max(1, summary.total),
            isUnlimited: false,
            theme: todo.theme,
            kind: kind,
            rarity: rarity,
            visualStyle: style,
            isFeverActive: isFeverModeActive,
            message: message
        )
        triggerFeedback(event: event, showToast: false)
    }

    var lastActivityDate: Date? {
        goals.flatMap(\.logs).map(\.timestamp).max()
    }

    /// 30 分钟内推进次数（>= 4 次进入 🔥 心流狂热 Fever 模式，稀有出率翻倍！）
    var recent30MinCheckIns: Int {
        let cutoff = Date().addingTimeInterval(-30 * 60)
        return goals.flatMap(\.logs).filter { $0.delta > 0 && $0.timestamp >= cutoff }.count
    }

    var isFeverModeActive: Bool {
        recent30MinCheckIns >= 4
    }

    func exportBackupJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "MomentumGlass-Backup.json"
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? Data(contentsOf: storageURL) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func importBackupJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? Data(contentsOf: url),
           (try? JSONDecoder().decode(PersistedState.self, from: data)) != nil {
            try? data.write(to: storageURL, options: .atomic)
            load()
            onDesktopWidgetLayoutChanged?()
        }
    }

    // MARK: - Celebration Helpers

    private func triggerFeedback(event: CelebrationEvent, showToast: Bool) {
        lastCelebration = event
        onCelebrationTriggered?(event)

        if soundEnabled {
            SoundEngine.shared.play(for: event.kind, pack: soundPack)
        }
        if hapticsEnabled {
            HapticEngine.trigger(for: event.kind)
        }
        if showToast {
            onToastRequested?(event)
        }
    }

    private func rollRarity(feverActive: Bool) -> DropRarity {
        let roll = Double.random(in: 0..<100)
        let mult = feverActive ? 2.0 : 1.0
        // 基础概率：神话 0.5%、传说 3.5%、史诗 10%、精良 18%、普通 68%（Fever 模式高稀有度直接翻倍！）
        if roll < 0.5 * mult { return .mythic }
        if roll < (0.5 + 3.5) * mult { return .legendary }
        if roll < (0.5 + 3.5 + 10.0) * mult { return .epic }
        if roll < (0.5 + 3.5 + 10.0 + 18.0) { return .rare }
        return .common
    }

    private func pickVisualStyle(kind: CelebrationKind, rarity: DropRarity) -> CelebrationVisualStyle {
        switch kind {
        case .goalCompleted, .majorMilestone, .dailyGoalAchieved, .rankPromoted:
            return .fireworkBloom
        case .stageClear:
            return Bool.random() ? .fireworkBloom : .auroraSweep
        case .criticalHit, .increment:
            switch rarity {
            case .mythic, .legendary:
                return .fireworkBloom
            case .epic:
                return Bool.random() ? .meteorShower : .auroraSweep
            case .rare:
                return Bool.random() ? .coinFountain : .energyBeam
            case .common:
                let pool: [CelebrationVisualStyle] = [.confettiBurst, .liquidBubbles, .energyBeam, .coinFountain]
                return pool.randomElement() ?? .confettiBurst
            }
        }
    }

    private func classifyCelebration(oldCount: Int, newCount: Int, oldToday: Int, promotedRank: String?, rarity: DropRarity, goal: GoalItem) -> CelebrationKind {
        if !goal.isUnlimited && newCount >= goal.targetCount {
            return .goalCompleted
        }
        if let newRank = promotedRank {
            return .rankPromoted(newRank: newRank)
        }
        let milestoneStep = max(100, goal.stageSize * 10)
        if (newCount / milestoneStep) > (oldCount / milestoneStep) {
            return .majorMilestone(count: (newCount / milestoneStep) * milestoneStep)
        }
        if goal.dailyTarget > 0 && oldToday < goal.dailyTarget && goal.todayCount >= goal.dailyTarget {
            return .dailyGoalAchieved
        }
        let stage = max(1, goal.stageSize)
        if (newCount / stage) > (oldCount / stage) {
            return .stageClear(newLevel: goal.currentLevel)
        }
        let step = max(1, newCount % stage)
        if rarity != .common {
            return .criticalHit(stepInStage: step)
        }
        return .increment(stepInStage: step, stageSize: stage)
    }

    private func makeEncouragement(kind: CelebrationKind, rarity: DropRarity, goal: GoalItem, delta: Int, fever: Bool) -> String {
        switch kind {
        case .goalCompleted:
            let topRank = titleRankPack.tiers.last ?? "大师"
            if let parent = group(for: goal.parentGroupID) {
                return "👑 加冕「\(goal.title)\(topRank)」！\(parent.title)已达 \(groupPercentageText(for: parent.id))"
            }
            return "👑 100% 达成，正式加冕「\(goal.title)\(topRank)」！"
        case .rankPromoted(let newRank):
            return "👑 称号晋升！恭喜达成「\(goal.title) · \(newRank)」"
        case .majorMilestone(let count):
            return "🏆 突破 \(count) \(goal.unit)大里程碑！"
        case .dailyGoalAchieved:
            return "🎯 今日小目标达成（\(goal.todayCount)/\(goal.dailyTarget)），今天已经赢了！"
        case .stageClear(let newLevel):
            return "✨ 晋级 Lv.\(newLevel) · 累计 \(goal.currentCount) \(goal.unit)"
        case .criticalHit:
            switch rarity {
            case .mythic:
                return "🌈 0.5% 极稀有神话触发！今天的你是天选自律之星！"
            case .legendary:
                if let eta = goal.estimatedCompletionText {
                    return "👑 传说出金！照这个节奏 \(eta)"
                }
                return "👑 传说出金！复利正在疯狂为你加速！"
            case .epic:
                return fever ? "💜 史诗暴击 · 心流狂热状态拉满！" : "💜 史诗推进！超越 90% 三分钟热度的人"
            case .rare:
                return "💙 精良连击！手感越来越热了"
            case .common:
                return "+\(delta) \(goal.unit) · 稳步前进"
            }
        case .increment:
            if goal.isUnlimited {
                return "已累计 \(goal.currentCount) \(goal.unit) · 距 Lv.\(goal.currentLevel + 1) 差 \(goal.remainingToNextStage)"
            }
            if goal.dailyTarget > 0 && goal.todayCount < goal.dailyTarget {
                let left = goal.dailyTarget - goal.todayCount
                return "+\(delta) · 距今日小目标还差 \(left) \(goal.unit)"
            }
            if let parent = group(for: goal.parentGroupID) {
                return "+\(delta) \(goal.unit) · \(parent.title)总进度 \(groupPercentageText(for: parent.id))"
            }
            return "+\(delta) \(goal.unit) · 已完成 \(goal.percentageText)"
        }
    }

    // MARK: - Persistence & Seed

    private func seedDefaultData() {
        isLoading = true
        let englishGroup = GoalGroup(
            title: "英语",
            icon: "character.book.closed.fill",
            theme: .glacier
        )
        groups = [englishGroup]
        goals = [
            GoalItem(
                parentGroupID: englishGroup.id,
                title: "回译练习",
                unit: "句",
                icon: "arrow.left.arrow.right",
                currentCount: 0,
                targetCount: 1000,
                stageSize: 10,
                stepSize: 1,
                inputMode: .quickStep,
                isUnlimited: false,
                theme: .glacier
            ),
            GoalItem(
                parentGroupID: englishGroup.id,
                title: "单词积累",
                unit: "词",
                icon: "textformat.abc",
                currentCount: 0,
                targetCount: 4500,
                stageSize: 100,
                stepSize: 20,
                inputMode: .accumulate,
                isUnlimited: false,
                theme: .emerald
            ),
            GoalItem(
                parentGroupID: englishGroup.id,
                title: "英语写作",
                unit: "篇",
                icon: "pencil.line",
                currentCount: 0,
                targetCount: 40,
                stageSize: 5,
                stepSize: 1,
                inputMode: .quickStep,
                isUnlimited: false,
                theme: .amber
            )
        ]
        activeGroupID = englishGroup.id
        activeGoalID = goals.first?.id
        isLoading = false
        save()
    }

    func reloadFromDisk() {
        load()
        if activeGroupID == nil || !groups.contains(where: { $0.id == activeGroupID }) {
            activeGroupID = groups.first?.id
        }
        if activeGoalID == nil || !goals.contains(where: { $0.id == activeGoalID }) {
            activeGoalID = goals.first?.id
        }
        onDesktopWidgetLayoutChanged?()
        onDetachedGroupWindowsChanged?(detachedGroupWindowIDs)
        onDetachedTodoWindowChanged?(detachTodoWindow)
        onDetachedTodoItemWindowsChanged?(detachedTodoIDs)
        onDetachedTodoCategoryWindowsChanged?(detachedTodoCategoryIDs)
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = try? Data(contentsOf: storageURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        self.groups = state.groups ?? []
        self.goals = state.goals
        self.todos = state.todos ?? []
        self.todoCategories = state.todoCategories ?? []
        self.activeGroupID = state.activeGroupID
        self.activeGoalID = state.activeGoalID
        self.soundEnabled = state.soundEnabled ?? true
        self.soundPack = state.soundPack ?? .droplet
        self.titleRankPack = state.titleRankPack ?? .master
        self.hapticsEnabled = state.hapticsEnabled ?? true
        self.showDesktopWidget = state.showDesktopWidget ?? true
        self.displayMode = state.displayMode ?? .focusGroup
        self.windowLevelMode = state.windowLevelMode ?? .floating
        self.isMiniPillMode = state.isMiniPillMode ?? false
        self.reminderEnabled = state.reminderEnabled ?? true
        self.reminderHour = state.reminderHour ?? 20
        self.reminderMinute = state.reminderMinute ?? 30
        self.reminderStyle = state.reminderStyle ?? .dynamicIsland
        self.reminderPersona = state.reminderPersona ?? .gentle
        self.wakeUpReminderEnabled = state.wakeUpReminderEnabled ?? true
        self.smartIdleWaitEnabled = state.smartIdleWaitEnabled ?? true
        self.detachedGroupWindowIDs = (state.detachedGroupWindowIDs ?? []).filter { id in
            self.groups.contains(where: { $0.id == id })
        }
        self.detachTodoWindow = state.detachTodoWindow ?? false
        self.detachedTodoIDs = (state.detachedTodoIDs ?? []).filter { id in
            self.todos.contains(where: { $0.id == id })
        }
        self.detachedTodoCategoryIDs = (state.detachedTodoCategoryIDs ?? []).filter { id in
            self.todoCategories.contains(where: { $0.id == id })
        }
    }

    private func save() {
        guard !isLoading else { return }
        let state = PersistedState(
            groups: groups,
            goals: goals,
            todos: todos,
            todoCategories: todoCategories,
            activeGroupID: activeGroupID,
            activeGoalID: activeGoalID,
            soundEnabled: soundEnabled,
            soundPack: soundPack,
            titleRankPack: titleRankPack,
            hapticsEnabled: hapticsEnabled,
            showDesktopWidget: showDesktopWidget,
            displayMode: displayMode,
            windowLevelMode: windowLevelMode,
            isMiniPillMode: isMiniPillMode,
            reminderEnabled: reminderEnabled,
            reminderHour: reminderHour,
            reminderMinute: reminderMinute,
            reminderStyle: reminderStyle,
            reminderPersona: reminderPersona,
            wakeUpReminderEnabled: wakeUpReminderEnabled,
            smartIdleWaitEnabled: smartIdleWaitEnabled,
            detachedGroupWindowIDs: detachedGroupWindowIDs,
            detachTodoWindow: detachTodoWindow,
            detachedTodoIDs: detachedTodoIDs,
            detachedTodoCategoryIDs: detachedTodoCategoryIDs
        )
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
