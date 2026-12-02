import AppKit
import CoreGraphics
import SwiftUI

enum ReminderTriggerReason {
    case wakeUpOpening      // 每日首次唤醒/解锁开局卡
    case dailyScheduled     // 每日定时提醒
    case learnedPeakTime    // 自动学习到的黄金时段提醒
    case lastMileNudge      // 临门一脚（差 1~2 步升级/达标）
    case snoozeFollowUp     // 稍后提醒到期接力
    case sprintCompleted    // 2 分钟微冲刺完成
    case preview            // 手动试看
}

struct ReminderPrompt {
    let reason: ReminderTriggerReason
    let title: String
    let subtitle: String
    let goal: GoalItem
    let showSprintButton: Bool
}

enum SnoozeChoice {
    case minutes(Int)
    case nextIdle
}

// MARK: - 样式 1：顶部灵动岛液态玻璃横条（默认推荐）

private struct DynamicIslandReminderView: View {
    let prompt: ReminderPrompt
    let onIncrement: () -> Void
    let onStartSprint: () -> Void
    let onSnooze: (SnoozeChoice) -> Void
    let onDismiss: () -> Void

    var body: some View {
        LiquidGlassCard(cornerRadius: 30, tintColor: prompt.goal.theme.primaryColor.opacity(0.14)) {
            HStack(spacing: 11) {
                // 左侧实心发光图标球
                ZStack {
                    Circle()
                        .fill(prompt.goal.theme.gradient)
                        .frame(width: 34, height: 34)
                        .shadow(color: prompt.goal.theme.primaryColor.opacity(0.45), radius: 6, y: 1)
                    Image(systemName: iconForReason(prompt.reason, fallback: prompt.goal.icon))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }

                // 中间标题 + 副标题（宽裕展示，完整呈现个性化激励文案，绝不截断）
                VStack(alignment: .leading, spacing: 3) {
                    Text(prompt.title)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(prompt.subtitle)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(1)

                Spacer(minLength: 4)

                // 右侧动作胶囊组
                HStack(spacing: 6) {
                    if prompt.showSprintButton {
                        Button(action: onStartSprint) {
                            HStack(spacing: 3) {
                                Image(systemName: "timer")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text("2分")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.09), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("先做 2 分钟微启动，降低拖延门槛")
                    }

                    Button(action: onIncrement) {
                        HStack(spacing: 3) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("+\(prompt.goal.stepSize)")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(prompt.goal.theme.gradient, in: Capsule())
                        .shadow(color: prompt.goal.theme.primaryColor.opacity(0.4), radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                    .help("立刻完成并触发庆祝")

                    Menu {
                        Button("10 分钟后再提醒") { onSnooze(.minutes(10)) }
                        Button("30 分钟后再提醒") { onSnooze(.minutes(30)) }
                        Button("下次空闲停手时提醒") { onSnooze(.nextIdle) }
                        Divider()
                        Button("今天先不了", action: onDismiss)
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("稍后提醒")

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .padding(14)
        .frame(width: 588)
    }

    private func iconForReason(_ reason: ReminderTriggerReason, fallback: String) -> String {
        switch reason {
        case .wakeUpOpening: return "sun.max.fill"
        case .sprintCompleted: return "checkmark.seal.fill"
        case .lastMileNudge: return "flame.fill"
        case .snoozeFollowUp: return "clock.badge.checkmark.fill"
        default: return fallback
        }
    }
}

// MARK: - 样式 2：右下角浮光卡片

private struct CornerReminderCardView: View {
    let prompt: ReminderPrompt
    let onIncrement: () -> Void
    let onStartSprint: () -> Void
    let onSnooze: (SnoozeChoice) -> Void
    let onDismiss: () -> Void

    var body: some View {
        LiquidGlassCard(cornerRadius: 22, tintColor: prompt.goal.theme.primaryColor.opacity(0.14)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(prompt.goal.theme.gradient)
                            .frame(width: 28, height: 28)
                        Image(systemName: prompt.goal.icon)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(prompt.title)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(prompt.subtitle)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 4)

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 6) {
                    Menu {
                        Button("10 分钟后") { onSnooze(.minutes(10)) }
                        Button("30 分钟后") { onSnooze(.minutes(30)) }
                        Button("下次空闲时") { onSnooze(.nextIdle) }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: 10))
                            Text("稍后")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer()

                    if prompt.showSprintButton {
                        Button(action: onStartSprint) {
                            Text("⏱ 先做 2 分钟")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.09), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: onIncrement) {
                        HStack(spacing: 3) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("立刻 +\(prompt.goal.stepSize)")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(prompt.goal.theme.gradient, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .padding(14)
        .frame(width: 364)
    }
}

// MARK: - 智能提醒调度引擎

@MainActor
final class ReminderManager {
    private let store: GoalStore
    private var tickTimer: Timer?
    private var panel: NSPanel?

    private var lastDailyDayKey: String = ""
    private var lastWakeUpDayKey: String = ""
    private var lastPeakDayKey: String = ""
    private var lastLastMileDate: Date = .distantPast

    // 聪明稍后 & 停手空档队列
    private var pendingPromptForIdle: ReminderPrompt?
    private var snoozeCountToday: Int = 0
    private var snoozeGoalID: UUID?
    private var snoozeTriggerDate: Date?
    private var snoozeWaitForIdle: Bool = false
    private var snoozeIdleArmedAt: Date?

    init(store: GoalStore) {
        self.store = store
        self.store.onMicroSprintFinished = { [weak self] goal in
            self?.presentSprintCompleted(for: goal)
        }
    }

    func start() {
        tickTimer?.invalidate()
        // 每 10 秒轻量检测一次（兼顾 Snooze 精确度、停手空档检测与极低耗电）
        tickTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateTick()
            }
        }

        // 监听电脑唤醒 & 屏幕解锁，触发「每日首次开局欢迎卡」
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWakeOrUnlock()
            }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWakeOrUnlock()
            }
        }
    }

    // MARK: - 手动预览（普通提醒 / 开局欢迎卡）

    func showPreview(openingCard: Bool = false) {
        let goal = pickBestGoalForReminder() ?? sampleGoal()
        let reason: ReminderTriggerReason = openingCard ? .wakeUpOpening : .preview
        let prompt = buildPrompt(for: goal, reason: reason)
        if store.soundEnabled {
            SoundEngine.shared.preview(pack: store.soundPack)
        }
        deliver(prompt: prompt, forceVisual: true)
    }

    /// 供 Antigravity Agent 通过 momentumglass://remind 直接推送个性化灵动岛提醒
    func showAgentReminder(title: String, subtitle: String, goalIDString: String?) {
        let targetGoal: GoalItem = {
            if let idStr = goalIDString, let uuid = UUID(uuidString: idStr),
               let found = store.goals.first(where: { $0.id == uuid }) {
                return found
            }
            if let name = goalIDString, !name.isEmpty,
               let byTitle = store.goals.first(where: { $0.title.localizedCaseInsensitiveContains(name) }) {
                return byTitle
            }
            return pickBestGoalForReminder() ?? sampleGoal()
        }()

        let prompt = ReminderPrompt(
            reason: .dailyScheduled,
            title: title.isEmpty ? "✨ AI 教练提醒 · \(targetGoal.title)" : title,
            subtitle: subtitle.isEmpty ? "顺手推进一小步，保持节奏！" : subtitle,
            goal: targetGoal,
            showSprintButton: true
        )
        deliver(prompt: prompt, forceVisual: true)
    }

    // MARK: - 每日首次开局欢迎卡

    private func handleSystemWakeOrUnlock() {
        guard store.reminderEnabled, store.wakeUpReminderEnabled else { return }
        let key = todayKey()
        guard lastWakeUpDayKey != key else { return }
        lastWakeUpDayKey = key
        snoozeCountToday = 0

        // 延迟 5 秒等用户坐稳再优雅滑出开局卡
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            guard let self, self.store.reminderEnabled, self.store.wakeUpReminderEnabled else { return }
            guard let goal = self.pickBestGoalForReminder() else { return }
            let prompt = self.buildPrompt(for: goal, reason: .wakeUpOpening)
            self.deliver(prompt: prompt, forceVisual: false)
        }
    }

    private func presentSprintCompleted(for goal: GoalItem) {
        let prompt = ReminderPrompt(
            reason: .sprintCompleted,
            title: "🎉 2 分钟微启动完成！",
            subtitle: "「\(goal.title)」已经成功起步，顺手点一次 +\(goal.stepSize) 拿下奖励？",
            goal: goal,
            showSprintButton: false
        )
        deliver(prompt: prompt, forceVisual: true)
    }

    // MARK: - 核心智能调度心跳

    private func evaluateTick() {
        guard store.reminderEnabled else { return }
        let now = Date()
        let idleSeconds = currentInputIdleSeconds()

        // 1. 检查是否在等待「停手空档」弹出之前排队的提醒
        if let queued = pendingPromptForIdle, idleSeconds >= 6.0 {
            pendingPromptForIdle = nil
            deliver(prompt: queued, forceVisual: false)
            return
        }

        // 2. 检查「稍后提醒（Snooze）」是否到期
        if let targetDate = snoozeTriggerDate, now >= targetDate {
            let targetGoal = store.goals.first(where: { $0.id == snoozeGoalID }) ?? pickBestGoalForReminder()
            clearSnoozeState()
            if let g = targetGoal {
                enqueueOrDeliver(buildPrompt(for: g, reason: .snoozeFollowUp))
            }
            return
        }

        if snoozeWaitForIdle, let armedAt = snoozeIdleArmedAt, now.timeIntervalSince(armedAt) >= 45, idleSeconds >= 10.0 {
            let targetGoal = store.goals.first(where: { $0.id == snoozeGoalID }) ?? pickBestGoalForReminder()
            clearSnoozeState()
            if let g = targetGoal {
                deliver(prompt: buildPrompt(for: g, reason: .snoozeFollowUp), forceVisual: false)
            }
            return
        }

        // 如果今天所有设置了每日小目标的任务都已达标，晚上自动静默免打扰
        let dailyGoals = store.goals.filter { $0.dailyTarget > 0 }
        if !dailyGoals.isEmpty && dailyGoals.allSatisfy(\.isDailyTargetMet) {
            return
        }

        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        let key = todayKey()

        // 3. 每日定时提醒
        if hour == store.reminderHour && minute == store.reminderMinute && lastDailyDayKey != key {
            lastDailyDayKey = key
            if let goal = pickBestGoalForReminder() {
                enqueueOrDeliver(buildPrompt(for: goal, reason: .dailyScheduled))
                return
            }
        }

        // 4. 自动学习「黄金习惯时段」提醒（过了习惯时段 15 分钟还没开张）
        if let peakHour = store.learnedPeakHour,
           hour == peakHour && minute >= 15 && lastPeakDayKey != key && store.totalTodayAllGoals == 0 {
            lastPeakDayKey = key
            if let goal = pickBestGoalForReminder() {
                enqueueOrDeliver(buildPrompt(for: goal, reason: .learnedPeakTime))
                return
            }
        }

        // 5. 「临门一脚」智能推一把（停顿超过 45 分钟，且只差 1~2 步就能达标或升级）
        if now.timeIntervalSince(lastLastMileDate) > 3 * 3600,
           let lastAct = store.lastActivityDate,
           now.timeIntervalSince(lastAct) > 45 * 60,
           let closeGoal = findCloseToMilestoneGoal() {
            lastLastMileDate = now
            enqueueOrDeliver(buildPrompt(for: closeGoal, reason: .lastMileNudge))
        }
    }

    /// 停手空档防打扰判断：如果用户正在高频敲键盘，先静静排队，等停手 6 秒后再滑出
    private func enqueueOrDeliver(_ prompt: ReminderPrompt) {
        if store.smartIdleWaitEnabled && currentInputIdleSeconds() < 5.0 {
            pendingPromptForIdle = prompt
        } else {
            deliver(prompt: prompt, forceVisual: false)
        }
    }

    private func currentInputIdleSeconds() -> Double {
        let keyIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let mouseMoveIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)
        let clickIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return min(keyIdle, min(mouseMoveIdle, clickIdle))
    }

    // MARK: - Snooze 处理

    private func handleSnooze(_ choice: SnoozeChoice, for goal: GoalItem) {
        dismiss()
        snoozeCountToday += 1
        snoozeGoalID = goal.id
        store.snoozeGoalTitle = goal.title

        switch choice {
        case .minutes(let mins):
            let target = Date().addingTimeInterval(TimeInterval(mins * 60))
            snoozeTriggerDate = target
            snoozeWaitForIdle = false
            store.snoozeTargetDate = target
            store.snoozeWaitingForIdle = false
        case .nextIdle:
            snoozeTriggerDate = nil
            snoozeWaitForIdle = true
            snoozeIdleArmedAt = Date()
            store.snoozeTargetDate = nil
            store.snoozeWaitingForIdle = true
        }
    }

    private func clearSnoozeState() {
        snoozeTriggerDate = nil
        snoozeWaitForIdle = false
        snoozeIdleArmedAt = nil
        store.snoozeTargetDate = nil
        store.snoozeWaitingForIdle = false
        store.snoozeGoalTitle = nil
    }

    // MARK: - 智能文案生成（结合触发原因 × 语气人格 × 连续推迟降门槛）

    private func buildPrompt(for goal: GoalItem, reason: ReminderTriggerReason) -> ReminderPrompt {
        let persona = store.reminderPersona

        // 连续推迟 >= 2 次：自动降门槛暖心模式！
        if reason == .snoozeFollowUp && snoozeCountToday >= 2 {
            return ReminderPrompt(
                reason: reason,
                title: "🫧 降门槛模式 · 只做 2 分钟就好",
                subtitle: "看来今天挺累的，别管「\(goal.title)」总量了，花 2 分钟动一下就放你走",
                goal: goal,
                showSprintButton: true
            )
        }

        switch reason {
        case .wakeUpOpening:
            let yest = store.yesterdayTotalAllGoals
            let yestStr = yest > 0 ? "昨日累计 +\(yest)，" : ""
            switch persona {
            case .gentle:
                return ReminderPrompt(reason: reason, title: "☀️ 早安开局 · \(goal.title)", subtitle: "\(yestStr)趁精力最满，先拿一个今日开门红？", goal: goal, showSprintButton: true)
            case .rpg:
                return ReminderPrompt(reason: reason, title: "⚔️ 今日副本已刷新 · \(goal.title)", subtitle: "\(yestStr)首杀奖励就绪，立刻拿下第 1 步！", goal: goal, showSprintButton: true)
            case .roast:
                return ReminderPrompt(reason: reason, title: "☀️ 电脑都开了 · \(goal.title)", subtitle: "\(yestStr)趁还没开始摸鱼，先把今天第 1 次刷了？", goal: goal, showSprintButton: true)
            }

        case .snoozeFollowUp:
            switch persona {
            case .gentle:
                return ReminderPrompt(reason: reason, title: "⏳ 约定时间到 · \(goal.title)", subtitle: "刚才说好的小约定还算数吗？先试 2 分钟也行 😉", goal: goal, showSprintButton: true)
            case .rpg:
                return ReminderPrompt(reason: reason, title: "⏳ 冷却结束 · \(goal.title)", subtitle: "暂停时间已到，继续推进任务拿经验值！", goal: goal, showSprintButton: true)
            case .roast:
                return ReminderPrompt(reason: reason, title: "⏳ 捉到你啦 · \(goal.title)", subtitle: "说好的稍后就是现在，这次别再点稍后咯", goal: goal, showSprintButton: true)
            }

        case .learnedPeakTime:
            return ReminderPrompt(
                reason: reason,
                title: "🧠 你的黄金习惯时段到了",
                subtitle: "平时这时候你最常推进「\(goal.title)」，今天也顺手开一局？",
                goal: goal,
                showSprintButton: true
            )

        case .lastMileNudge:
            if goal.dailyTarget > 0 && goal.todayCount < goal.dailyTarget {
                let left = goal.dailyTarget - goal.todayCount
                return ReminderPrompt(reason: reason, title: "🎯 临门一脚！今日只差 \(left) \(goal.unit)", subtitle: "「\(goal.title)」马上达成今日胜利，花 2 分钟收尾？", goal: goal, showSprintButton: true)
            }
            return ReminderPrompt(reason: reason, title: "✨ 差 \(goal.remainingToNextStage) \(goal.unit) 晋级 Lv.\(goal.currentLevel + 1)", subtitle: "「\(goal.title)」马上就要升级炸烟花啦！", goal: goal, showSprintButton: true)

        case .dailyScheduled, .preview, .sprintCompleted:
            switch persona {
            case .gentle:
                return ReminderPrompt(reason: reason, title: "🫧 今日轻提醒 · \(goal.title)", subtitle: goal.todayCount == 0 ? "今天还没点亮进度条呢，先做 2 分钟感受一下正反馈？" : "今日已推进 +\(goal.todayCount)，状态很棒，再攒一格？", goal: goal, showSprintButton: true)
            case .rpg:
                return ReminderPrompt(reason: reason, title: "🎮 每日悬赏 · \(goal.title)", subtitle: goal.dailyTarget > 0 ? "进度 \(goal.todayCount)/\(goal.dailyTarget)，完成即领今日胜利礼花！" : "当前 Lv.\(goal.currentLevel)，点击推进积累经验值！", goal: goal, showSprintButton: true)
            case .roast:
                return ReminderPrompt(reason: reason, title: "🔥 进度条盯着你呢 · \(goal.title)", subtitle: goal.todayCount == 0 ? "今天进度还是 0%，这波打算明天再怪自己吗？" : "才推进 +\(goal.todayCount) 就停了？再冲一下触发暴击！", goal: goal, showSprintButton: true)
            }
        }
    }

    // MARK: - 渲染分发（灵动岛横条 / 右下角卡片 / 极静微光）

    private func deliver(prompt: ReminderPrompt, forceVisual: Bool) {
        if store.reminderStyle == .silentGlow && !forceVisual {
            store.silentNudgeMessage = prompt.title
            DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
                if self?.store.silentNudgeMessage == prompt.title {
                    self?.store.silentNudgeMessage = nil
                }
            }
            return
        }

        if store.soundEnabled {
            SoundEngine.shared.preview(pack: store.soundPack)
        }

        let style: ReminderVisualStyle = (store.reminderStyle == .silentGlow) ? .dynamicIsland : store.reminderStyle
        presentPanel(prompt: prompt, style: style)
    }

    private func presentPanel(prompt: ReminderPrompt, style: ReminderVisualStyle) {
        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
        guard let screen else { return }
        let visible = screen.visibleFrame

        let size: NSSize
        let finalOrigin: NSPoint
        let startOrigin: NSPoint

        switch style {
        case .dynamicIsland, .silentGlow:
            size = NSSize(width: 616, height: 112)
            finalOrigin = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 6)
            startOrigin = NSPoint(x: finalOrigin.x, y: visible.maxY + 12)
        case .cornerCard:
            size = NSSize(width: 392, height: 146)
            finalOrigin = NSPoint(x: visible.maxX - size.width - 18, y: visible.minY + 20)
            startOrigin = NSPoint(x: finalOrigin.x + 28, y: finalOrigin.y)
        }

        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(origin: startOrigin, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .popUpMenu
            p.isFloatingPanel = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.panel = p
        }

        guard let panel else { return }
        panel.level = .popUpMenu

        let onInc: () -> Void = { [weak self] in
            self?.clearSnoozeState()
            self?.dismiss()
            if let store = self?.store, store.goals.contains(where: { $0.id == prompt.goal.id }) {
                store.increment(goalID: prompt.goal.id, by: prompt.goal.stepSize, showToast: false)
            }
        }
        let onSprint: () -> Void = { [weak self] in
            self?.clearSnoozeState()
            self?.dismiss()
            self?.store.startMicroSprint(for: prompt.goal, seconds: 120)
        }
        let onSnooze: (SnoozeChoice) -> Void = { [weak self] choice in
            self?.handleSnooze(choice, for: prompt.goal)
        }
        let onDismiss: () -> Void = { [weak self] in
            self?.dismiss()
        }

        let rootView: AnyView = (style == .cornerCard)
            ? AnyView(CornerReminderCardView(prompt: prompt, onIncrement: onInc, onStartSprint: onSprint, onSnooze: onSnooze, onDismiss: onDismiss))
            : AnyView(DynamicIslandReminderView(prompt: prompt, onIncrement: onInc, onStartSprint: onSprint, onSnooze: onSnooze, onDismiss: onDismiss))

        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        panel.setFrame(NSRect(origin: startOrigin, size: size), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.32
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(NSRect(origin: finalOrigin, size: size), display: true)
        }
    }

    func dismiss() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
            }
        })
    }

    // MARK: - Helpers

    private func todayKey() -> String {
        let cal = Calendar.current
        let now = Date()
        return "\(cal.component(.year, from: now))-\(cal.component(.month, from: now))-\(cal.component(.day, from: now))"
    }

    private func findCloseToMilestoneGoal() -> GoalItem? {
        if let g = store.goals.first(where: { !$0.isCompleted && $0.dailyTarget > 0 && $0.todayCount > 0 && $0.todayCount < $0.dailyTarget && ($0.dailyTarget - $0.todayCount) <= $0.stepSize * 2 }) {
            return g
        }
        if let g = store.goals.first(where: { !$0.isCompleted && $0.todayCount > 0 && $0.remainingToNextStage > 0 && $0.remainingToNextStage <= $0.stepSize * 2 }) {
            return g
        }
        return nil
    }

    private func pickBestGoalForReminder() -> GoalItem? {
        if let close = findCloseToMilestoneGoal() { return close }
        if let active = store.activeGoal, !active.isCompleted { return active }
        return store.goals.first(where: { !$0.isCompleted }) ?? store.goals.first
    }

    private func sampleGoal() -> GoalItem {
        GoalItem(
            title: "回译练习",
            unit: "次",
            icon: "sparkles",
            currentCount: 5,
            targetCount: 400,
            stageSize: 10,
            stepSize: 1,
            dailyTarget: 5,
            theme: .glacier
        )
    }
}
