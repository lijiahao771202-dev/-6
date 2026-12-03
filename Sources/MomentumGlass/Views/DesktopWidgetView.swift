import SwiftUI
import UniformTypeIdentifiers

struct DesktopWidgetView: View {
    @ObservedObject var store: GoalStore
    @ObservedObject var instance: DesktopWidgetInstanceState
    @Environment(\.colorScheme) private var colorScheme
    @State private var showTopBar = false
    @State private var hideTopBarWorkItem: DispatchWorkItem?
    @State private var isPillQuickCheckHovering = false
    @State private var pillAlmostFullPulse = false
    @State private var draggingGoalID: UUID?
    @State private var draggingGroupID: UUID?

    private var isMini: Bool {
        instance.shouldRenderAsMiniPill
    }

    private var pinnedGroup: GoalGroup? {
        guard let gid = instance.pinnedGroupID else { return nil }
        return store.group(for: gid)
    }

    private var pinnedTodo: TodoItem? {
        guard let tid = instance.pinnedTodoID else { return nil }
        return store.todos.first(where: { $0.id == tid })
    }

    private var pinnedTodoCategory: TodoCategory? {
        guard let cid = instance.pinnedTodoCategoryID else { return nil }
        return store.todoCategory(for: cid)
    }

    private var effectiveTodoFilter: TodoCategoryFilter {
        if let cid = instance.pinnedTodoCategoryID {
            return .category(cid)
        }
        return instance.activeTodoFilter
    }

    private var activeTodoCategoryInFilter: TodoCategory? {
        if let cat = pinnedTodoCategory { return cat }
        if case .category(let cid) = instance.activeTodoFilter {
            return store.todoCategory(for: cid)
        }
        return nil
    }

    var body: some View {
        GeometryReader { geo in
            let fullWidth = max(246, geo.size.width - 40)
            let fullHeight = max(106, geo.size.height - 40)
            let cardWidth: CGFloat = isMini ? 216 : fullWidth
            let cardHeight: CGFloat = isMini ? 50 : fullHeight

            // 同一块 LiquidGlassCard 在可自由拉伸的画布内以 120Hz 原生弹簧丝滑变形
            ZStack(alignment: instance.widgetAlignRight ? .topTrailing : .topLeading) {
                Color.clear

                LiquidGlassCard(
                    cornerRadius: isMini ? 25 : 28,
                    tintColor: store.isFeverModeActive ? Color.orange.opacity(0.11) : nil,
                    draggable: true
                ) {
                    ZStack(alignment: .topLeading) {
                        miniPillInnerContent
                            .opacity(isMini ? 1 : 0)
                            .scaleEffect(isMini ? 1 : 0.88, anchor: .leading)
                            .allowsHitTesting(isMini)

                        fullDashboardInnerContent
                            .frame(width: fullWidth, height: fullHeight, alignment: .topLeading)
                            .opacity(isMini ? 0 : 1)
                            .scaleEffect(isMini ? 0.94 : 1, anchor: instance.widgetAlignRight ? .topTrailing : .topLeading)
                            .allowsHitTesting(!isMini)

                        // 右下角真正可拖拽的缩放把手（按住向右下自由拉大/缩小，随时多显示目标）
                        if !isMini {
                            VStack {
                                Spacer()
                                HStack {
                                    Spacer()
                                    ZStack {
                                        WindowResizeHandle()
                                        // 极精致的三条斜纹缩放把手
                                        Image(systemName: "line.3.horizontal")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.secondary.opacity(isTopBarVisible ? 0.72 : 0.25))
                                            .rotationEffect(.degrees(-45))
                                            .allowsHitTesting(false)
                                    }
                                    .frame(width: 24, height: 24)
                                    .padding(4)
                                    .help("按住拖动调整卡片大小")
                                }
                            }
                        }
                    }
                    .frame(width: cardWidth, height: cardHeight, alignment: .topLeading)
                    .clipped()
                }
                .frame(width: cardWidth, height: cardHeight)
                .animation(.spring(response: 0.38, dampingFraction: 0.82), value: isMini)
                .onHover { hovering in
                    hideTopBarWorkItem?.cancel()
                    if hovering {
                        withAnimation(.easeOut(duration: 0.28)) {
                            showTopBar = true
                        }
                    } else {
                        let work = DispatchWorkItem {
                            withAnimation(.easeInOut(duration: 0.42)) {
                                showTopBar = false
                            }
                        }
                        hideTopBarWorkItem = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
                    }
                }
            }
            .padding(20)
        }
    }

    private var isTodoSurface: Bool {
        instance.isPinnedTodoWindow
            || instance.pinnedTodoID != nil
            || instance.pinnedTodoCategoryID != nil
            || (pinnedGroup == nil && store.displayMode == .todos)
    }

    /// 计算当前 Todo 灵动胶囊的焦点可执行任务（支持无限嵌套子任务：自动钻取最深层下一步及其直接上级名称）
    private func currentTodoFocusTarget() -> (todo: TodoItem, subtask: TodoSubtask?, parentTitle: String?, reminderDate: Date?)? {
        let candidates: [TodoItem]
        if let todo = pinnedTodo {
            candidates = todo.isCompleted ? [] : [todo]
        } else {
            candidates = store.activeTodos(matching: effectiveTodoFilter)
        }
        guard !candidates.isEmpty else { return nil }

        // 1. 优先展示设有定时提醒且最早到点的任意层级子任务/待办
        var earliestReminder: (todo: TodoItem, sub: TodoSubtask?, parentTitle: String?, date: Date)?
        for t in candidates {
            for entry in t.allUnfinishedSubtasks() {
                if let at = entry.subtask.remindAt {
                    if earliestReminder == nil || at < earliestReminder!.date {
                        earliestReminder = (t, entry.subtask, entry.parentTitle, at)
                    }
                }
            }
            if let at = t.remindAt {
                if earliestReminder == nil || at < earliestReminder!.date {
                    let deep = t.nextActionableSubtaskWithParent
                    earliestReminder = (t, deep?.subtask, deep?.parentTitle, at)
                }
            }
        }
        if let rem = earliestReminder {
            return (rem.todo, rem.sub, rem.parentTitle, rem.date)
        }

        // 2. 否则聚焦当前分类下第一条待办（有嵌套子任务则直指最深层下一步及其直接上级）
        let first = candidates[0]
        if let deep = first.nextActionableSubtaskWithParent {
            return (first, deep.subtask, deep.parentTitle, nil)
        }
        return (first, nil, nil, nil)
    }

    private var todoPillProgressInfo: (done: Int, total: Int, progress: Double, remaining: Int) {
        if let todo = pinnedTodo {
            if todo.hasSubtasks {
                return (todo.completedSubtaskCount, todo.totalSubtaskLeafCount, todo.subtaskProgress, todo.remainingSubtaskCount)
            }
            return (todo.isCompleted ? 1 : 0, 1, todo.isCompleted ? 1.0 : 0.0, todo.isCompleted ? 0 : 1)
        }
        return store.todoProgressSummary(matching: effectiveTodoFilter)
    }

    /// 智能灵动胶囊（Todo 专属适配：分类同步 + 左侧圆球一键直勾 + 焦点子任务/提醒倒计时 + 底部迷你分段条）
    private var miniPillInnerContent: some View {
        let targetGroup: GoalGroup? = isTodoSurface ? nil : (pinnedGroup ?? (store.displayMode == .focusGroup ? store.activeGroup : nil))
        let todoStats = todoPillProgressInfo
        let todoAllCleared = isTodoSurface && todoStats.total > 0 && todoStats.remaining == 0
        let todoAlmostFull = isTodoSurface && todoStats.total >= 2 && todoStats.remaining == 1
        let focusTarget = isTodoSurface ? currentTodoFocusTarget() : nil

        let theme: GoalTheme = {
            if todoAllCleared { return .emerald }
            if let todo = pinnedTodo { return todo.theme }
            if let cat = activeTodoCategoryInFilter { return cat.theme }
            if isTodoSurface { return .glacier }
            return targetGroup?.theme ?? store.activeGoal?.theme ?? .glacier
        }()
        let progress: Double = {
            if store.isMicroSprintActive {
                let done = Double(store.microSprintTotalSeconds - store.microSprintRemainingSeconds)
                return max(0.05, min(1.0, done / Double(max(1, store.microSprintTotalSeconds))))
            }
            if isTodoSurface {
                return todoStats.progress
            }
            if let g = targetGroup { return store.groupProgress(for: g.id) }
            return store.activeGoal?.overallProgress ?? 0
        }()
        let iconName: String = {
            if todoAllCleared { return "checkmark.seal.fill" }
            if isTodoSurface { return "checklist" }
            if let g = targetGroup { return g.icon }
            return store.activeGoal?.icon ?? "sparkles"
        }()
        let mainTitle: String = {
            if let todo = pinnedTodo {
                if let focus = focusTarget, let directParent = focus.parentTitle, focus.subtask != nil {
                    return directParent
                }
                return todo.title
            }
            if isTodoSurface {
                // 若焦点是子任务（或嵌套子任务），顶部主标题直接显示它的直接上级任务名！
                if let focus = focusTarget, focus.subtask != nil {
                    return focus.parentTitle ?? focus.todo.title
                }
                if let cat = activeTodoCategoryInFilter { return cat.name }
                if effectiveTodoFilter == .uncategorized { return "未分类" }
                return "今日待办"
            }
            if let g = targetGroup { return g.title }
            return store.activeGoal?.title ?? "Momentum"
        }()
        // 当主标题显示上级任务时，旁边用极简小胶囊保留分类归属（如：开题报告 [研究生]）
        let pillCategoryBadge: String? = {
            guard isTodoSurface, pinnedTodo == nil, let focus = focusTarget, focus.subtask != nil else { return nil }
            if let cat = activeTodoCategoryInFilter { return cat.name }
            if let todoCat = store.todoCategory(for: focus.todo.categoryID) { return todoCat.name }
            return nil
        }()
        let metricText: String = {
            if isTodoSurface {
                if todoAllCleared { return "✓" }
                return "\(todoStats.done)/\(todoStats.total)"
            }
            if let g = targetGroup { return store.groupPercentageText(for: g.id) }
            if let goal = store.activeGoal {
                return goal.isUnlimited ? "\(goal.currentCount)" : goal.percentageText
            }
            return "0%"
        }()
        let smartSubtitle: String = smartPillSubtitle(targetGroup: targetGroup, focusTarget: focusTarget, todoStats: todoStats)
        let almostFullTextColor = colorScheme == .dark ? Color.orange : Color(red: 0.78, green: 0.34, blue: 0.02)
        let metricAccentColor = todoAlmostFull ? almostFullTextColor : theme.readableAccent(for: colorScheme)

        return ZStack(alignment: .bottom) {
            HStack(spacing: 10) {
                // 左侧：Todo 胶囊支持悬停变 ✓ 一键直接打钩，不用展开窗口！
                if isTodoSurface, let focus = focusTarget {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                            if let sub = focus.subtask {
                                store.toggleSubtask(todoID: focus.todo.id, subtaskID: sub.id)
                            } else {
                                store.toggleTodo(id: focus.todo.id)
                            }
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(isPillQuickCheckHovering ? GoalTheme.emerald.gradient : theme.gradient)
                                .frame(width: 30, height: 30)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(isPillQuickCheckHovering ? 0.85 : 0.25), lineWidth: isPillQuickCheckHovering ? 1.8 : 0.8)
                                )
                                .shadow(color: (isPillQuickCheckHovering ? GoalTheme.emerald.primaryColor : theme.primaryColor).opacity(0.48), radius: isPillQuickCheckHovering ? 7 : 5, y: 1)

                            Image(systemName: isPillQuickCheckHovering ? "checkmark" : iconName)
                                .font(.system(size: isPillQuickCheckHovering ? 13.5 : 12.5, weight: .heavy))
                                .foregroundStyle(.white)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .scaleEffect(isPillQuickCheckHovering ? 1.09 : 1.0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: isPillQuickCheckHovering)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        isPillQuickCheckHovering = hovering
                    }
                    .help("点击直接完成「\(focus.subtask?.title ?? focus.todo.title)」")
                } else {
                    ZStack {
                        Circle()
                            .fill(theme.gradient)
                            .frame(width: 30, height: 30)
                            .shadow(color: theme.primaryColor.opacity(0.45), radius: 5, y: 1)
                        Image(systemName: iconName)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }

                // 中间：标题 (+ 分类小标签) + 智能动态副标题
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 4) {
                        Text(mainTitle)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let catName = pillCategoryBadge {
                            Text(catName)
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(theme.readableAccent(for: colorScheme))
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(theme.primaryColor.opacity(colorScheme == .dark ? 0.24 : 0.16), in: Capsule())
                                .lineLimit(1)
                        } else if !isTodoSurface && store.isFeverModeActive {
                            Text("🔥")
                                .font(.system(size: 10.5))
                        }

                        Spacer(minLength: 3)

                        Text(metricText)
                            .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(metricAccentColor)
                            .layoutPriority(1)
                    }

                    Text(smartSubtitle)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(todoAlmostFull ? almostFullTextColor : .secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .frame(width: 216, height: 50)

            // 底部进度线：Todo 胶囊在 2~10 项时自动升级为「迷你分段发光条」（剩 1 格呼吸召唤！）
            if isTodoSurface && todoStats.total >= 2 && todoStats.total <= 10 {
                HStack(spacing: 3) {
                    ForEach(0..<todoStats.total, id: \.self) { idx in
                        let filled = idx < todoStats.done
                        let isFinalEmpty = todoAlmostFull && !filled
                        Capsule(style: .continuous)
                            .fill(
                                filled
                                    ? AnyShapeStyle(theme.gradient)
                                    : AnyShapeStyle(isFinalEmpty
                                        ? Color.orange.opacity(pillAlmostFullPulse ? 0.65 : 0.22)
                                        : Color.primary.opacity(0.10))
                            )
                            .frame(height: 3)
                            .shadow(
                                color: filled
                                    ? theme.primaryColor.opacity(0.55)
                                    : (isFinalEmpty ? Color.orange.opacity(pillAlmostFullPulse ? 0.65 : 0.15) : .clear),
                                radius: 2.5
                            )
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 3.5)
                .task(id: todoAlmostFull) {
                    if !todoAlmostFull {
                        pillAlmostFullPulse = false
                        return
                    }
                    withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                        pillAlmostFullPulse = true
                    }
                }
            } else {
                GeometryReader { barGeo in
                    let w = barGeo.size.width
                    let clamped = max(0, min(1, progress))
                    let fillW = clamped > 0 ? max(16, w * clamped) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        if fillW > 0 {
                            Capsule()
                                .fill(theme.gradient)
                                .frame(width: fillW)
                                .shadow(color: theme.primaryColor.opacity(0.6), radius: 3)
                        }
                    }
                }
                .frame(height: 3)
                .padding(.horizontal, 22)
                .padding(.bottom, 3.5)
            }
        }
        .frame(width: 216, height: 50)
    }

    /// 智能计算胶囊最有激励感的一句实时副标题（支持 2 分钟冲刺、Snooze 约定、Todo 焦点子任务/提醒倒计时、临门一脚）
    private func smartPillSubtitle(
        targetGroup: GoalGroup?,
        focusTarget: (todo: TodoItem, subtask: TodoSubtask?, parentTitle: String?, reminderDate: Date?)?,
        todoStats: (done: Int, total: Int, progress: Double, remaining: Int)
    ) -> String {
        if store.isMicroSprintActive {
            let m = store.microSprintRemainingSeconds / 60
            let s = store.microSprintRemainingSeconds % 60
            let name = store.microSprintGoalTitle ?? "专注"
            return String(format: "⏱ %@ · %02d:%02d", name, m, s)
        }
        if let silent = store.silentNudgeMessage {
            return silent
        }
        if store.snoozeWaitingForIdle {
            return "⏳ 下次空闲时提醒 \(store.snoozeGoalTitle ?? "")"
        }
        if let target = store.snoozeTargetDate {
            let mins = max(1, Int(ceil(target.timeIntervalSinceNow / 60.0)))
            return "⏳ \(mins)m 后提醒 \(store.snoozeGoalTitle ?? "")"
        }

        if isTodoSurface {
            if todoStats.total == 0 {
                return "右侧悬停展开 · 记下第 1 件"
            }
            if todoStats.remaining == 0 {
                return "🏆 已全部清零！"
            }
            if let focus = focusTarget {
                let focusName = focus.subtask?.title ?? focus.todo.title
                if let date = focus.reminderDate {
                    let smartDate = SmartDateParser.formatSmartTag(for: date, compact: true)
                    return "🔔 \(smartDate) · \(focusName)"
                }
                if todoStats.remaining == 1 {
                    return focus.subtask != nil ? "🔥 ↳ \(focusName)" : "🔥 差1项 · \(focusName)"
                }
                if focus.subtask != nil {
                    return "↳ \(focusName)"
                }
                return "📌 \(focusName)"
            }
        }

        let candidates: [GoalItem] = targetGroup.map { store.childGoals(of: $0.id) } ?? store.goals

        // 1. 优先提示距离今日小目标只差一点的
        if let urgent = candidates.first(where: { !$0.isCompleted && $0.dailyTarget > 0 && $0.todayCount < $0.dailyTarget }) {
            let left = urgent.dailyTarget - urgent.todayCount
            return "🎯 \(urgent.title) 今日差 \(left) \(urgent.unit)"
        }
        // 2. 其次提示距离下一级 Lv.X 临门一脚的
        if let closeLv = candidates.first(where: { !$0.isCompleted && $0.remainingToNextStage <= $0.stepSize * 3 && $0.remainingToNextStage > 0 }) {
            return "⚡ \(closeLv.title) 差 \(closeLv.remainingToNextStage) 升 Lv.\(closeLv.currentLevel + 1)"
        }
        // 3. 心流狂热状态
        if store.isFeverModeActive {
            return "心流狂热 · 出金率 ×2"
        }
        // 4. 今日已推进统计
        let today = targetGroup.map { store.groupTodayCount(for: $0.id) } ?? store.totalTodayAllGoals
        if today > 0 {
            return "✓ 今日已推进 +\(today)"
        }
        return "悬停展开 · 开启今日第 1 步"
    }

    private var isTopBarVisible: Bool {
        showTopBar || instance.isPillHoverExpanded || (store.goals.isEmpty && store.groups.isEmpty)
    }

    private var fullDashboardInnerContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .leading) {
                topBar
                    .opacity(isTopBarVisible ? 1.0 : 0.0)
                    .allowsHitTesting(isTopBarVisible)

                // 鼠标移走时原地柔和淡入极简状态栏，绝不空出一块白边，也不引起高度跳动
                idleStatusBar
                    .opacity(isTopBarVisible ? 0.0 : 1.0)
                    .allowsHitTesting(false)
            }
            .frame(height: 26)

            if let todo = pinnedTodo {
                // 单条待办任务独立桌面小组件视图
                SingleTodoWindowView(todo: todo, store: store)
            } else if let cat = pinnedTodoCategory {
                // 单个待办分类专属独立桌面小组件视图（如独立弹出的「研究生」待办窗）
                DesktopTodoView(
                    store: store,
                    selectedFilter: $instance.activeTodoFilter,
                    isDetachedWindow: true,
                    pinnedCategoryID: cat.id
                )
            } else if instance.isPinnedTodoWindow {
                // 「今日待办」独立桌面小组件视图
                DesktopTodoView(
                    store: store,
                    selectedFilter: $instance.activeTodoFilter,
                    isDetachedWindow: true
                )
            } else if let group = pinnedGroup {
                // 专属大目标独立小组件视图
                pinnedGroupContent(group: group)
            } else if store.goals.isEmpty && store.groups.isEmpty && store.displayMode != .todos {
                Text("请在顶部菜单栏添加上位大目标或独立目标")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                switch store.displayMode {
                case .focusGroup:
                    focusGroupContent
                case .todos:
                    DesktopTodoView(
                        store: store,
                        selectedFilter: $instance.activeTodoFilter,
                        isDetachedWindow: false
                    )
                case .overview:
                    overviewContent
                case .allExpanded:
                    allExpandedContent
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var idleStatusBar: some View {
        HStack(spacing: 6) {
            if store.isMicroSprintActive {
                let m = store.microSprintRemainingSeconds / 60
                let s = store.microSprintRemainingSeconds % 60
                Text(String(format: "⏱ 微启动冲刺 %02d:%02d · %@", m, s, store.microSprintGoalTitle ?? ""))
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.blue)
            } else if let silent = store.silentNudgeMessage {
                Text(silent)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            } else if store.isFeverModeActive {
                Text("🔥 FEVER 心流狂热 · 出金率 ×2")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.orange)
            } else {
                let statusColor = pinnedTodo?.theme.primaryColor
                    ?? activeTodoCategoryInFilter?.theme.primaryColor
                    ?? (isTodoSurface ? GoalTheme.glacier.primaryColor : (pinnedGroup?.theme.primaryColor ?? store.activeGroup?.theme.primaryColor ?? GoalTheme.glacier.primaryColor))
                Image(systemName: isTodoSurface ? "checklist" : "drop.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(statusColor.opacity(0.85))
                Text(
                    pinnedTodo != nil ? "Momentum · 任务"
                        : (activeTodoCategoryInFilter.map { "Momentum · \($0.name)" }
                            ?? (instance.isPinnedTodoWindow ? "Momentum · 待办"
                                : (pinnedGroup != nil ? "Momentum · 专注" : "Momentum")))
                )
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary.opacity(0.62))
            }

            Spacer()

            if isTodoSurface {
                let s = todoPillProgressInfo
                Text(s.total > 0 ? "待办 \(s.done)/\(s.total)" : "记下第 1 件待办")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else if store.totalTodayAllGoals > 0 {
                Text("今日 +\(store.totalTodayAllGoals)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Text("开启今日第 1 步")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 顶部视图切换与独立窗口控制栏

    private var topBar: some View {
        HStack(spacing: 6) {
            if let todo = pinnedTodo {
                HStack(spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(todo.theme.primaryColor)
                    Text("独立任务 · \(todo.title)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(0.06), in: Capsule())
            } else if let cat = pinnedTodoCategory {
                HStack(spacing: 5) {
                    Circle()
                        .fill(cat.theme.primaryColor)
                        .frame(width: 6.5, height: 6.5)
                    Text("独立待办 · \(cat.name)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(0.06), in: Capsule())
            } else if instance.isPinnedTodoWindow {
                HStack(spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(activeTodoCategoryInFilter?.theme.primaryColor ?? GoalTheme.glacier.primaryColor)
                    Text(activeTodoCategoryInFilter.map { "独立待办 · \($0.name)" } ?? "独立待办 · 全部")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(0.06), in: Capsule())
            } else if let group = pinnedGroup {
                HStack(spacing: 5) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(group.theme.primaryColor)
                    Text("独立组件 · \(group.title)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(0.06), in: Capsule())
            } else {
                HStack(spacing: 2) {
                    ForEach(DesktopDisplayMode.allCases) { mode in
                        let isSelected = store.displayMode == mode
                        Button {
                            store.displayMode = mode
                        } label: {
                            Text(mode.displayName)
                                .font(.system(size: 10.5, weight: isSelected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? Color.primary.opacity(0.13) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.05), in: Capsule())
            }

            Spacer()

            HStack(spacing: 5) {
                if !instance.isPinnedTodoWindow && instance.pinnedTodoID == nil && instance.pinnedTodoCategoryID == nil {
                    LiquidIconButton(
                        systemName: "plus",
                        tint: (store.displayMode == .todos && store.showTodoQuickAdd) ? GoalTheme.glacier.primaryColor : nil,
                        help: store.displayMode == .todos ? "展开 / 收起添加待办输入框" : "快速新建目标"
                    ) {
                        if store.displayMode == .todos {
                            NSApp.activate(ignoringOtherApps: true)
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                store.showTodoQuickAdd.toggle()
                            }
                        } else {
                            let parentID = pinnedGroup?.id ?? (store.displayMode == .focusGroup ? store.activeGroup?.id : nil)
                            GoalEditorWindowController.shared.openEditor(
                                store: store,
                                existingGoal: nil,
                                defaultParentGroupID: parentID
                            )
                        }
                    }
                }

                LiquidIconButton(
                    systemName: instance.isMiniPillMode ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                    tint: instance.isMiniPillMode ? (pinnedTodo?.theme.primaryColor ?? activeTodoCategoryInFilter?.theme.primaryColor ?? pinnedGroup?.theme.primaryColor ?? store.activeGroup?.theme.primaryColor ?? .accentColor) : nil,
                    help: instance.isMiniPillMode ? "当前：灵动胶囊（悬停展开，点击锁定常驻展开）" : "切换为灵动小胶囊模式"
                ) {
                    instance.isMiniPillMode.toggle()
                }

                LiquidIconButton(
                    systemName: instance.windowLevelMode == .floating ? "pin.fill" : "pin",
                    tint: instance.windowLevelMode == .floating ? (pinnedTodo?.theme.primaryColor ?? activeTodoCategoryInFilter?.theme.primaryColor ?? pinnedGroup?.theme.primaryColor ?? store.activeGroup?.theme.primaryColor ?? .accentColor) : nil,
                    help: instance.windowLevelMode == .floating ? "当前：悬浮置顶（点击贴合桌面）" : "当前：贴合桌面（点击悬浮置顶）"
                ) {
                    let next: WidgetWindowLevelMode = (instance.windowLevelMode == .desktop) ? .floating : .desktop
                    instance.windowLevelMode = next
                    if !instance.isDetachedWindow {
                        store.windowLevelMode = next
                    }
                }

                if instance.isDetachedWindow {
                    LiquidIconButton(
                        systemName: "xmark",
                        help: instance.pinnedTodoID != nil ? "关闭此任务独立窗口" : (instance.pinnedTodoCategoryID != nil ? "关闭此分类独立窗口" : (instance.isPinnedTodoWindow ? "关闭独立待办窗口" : "关闭此大目标独立窗口"))
                    ) {
                        instance.onCloseRequested?()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func pinnedGroupContent(group: GoalGroup) -> some View {
        let children = store.childGoals(of: group.id)
        VStack(alignment: .leading, spacing: 10) {
            GroupHeaderBanner(group: group, store: store, showSwitcher: false)

            if children.isEmpty {
                Text("该大目标下还没有子项，点右上角 + 即可添加")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                CleanGoalScrollList(goals: children, store: store)
            }
        }
    }

    // MARK: - 视图 1：聚焦单个上位大目标及其全部子项

    @ViewBuilder
    private var focusGroupContent: some View {
        if let group = store.activeGroup {
            let children = store.childGoals(of: group.id)
            VStack(alignment: .leading, spacing: 10) {
                GroupHeaderBanner(
                    group: group,
                    store: store,
                    showSwitcher: store.groups.count > 1
                )

                if children.isEmpty {
                    Text("该大目标下还没有子项，点右上角 + 即可添加")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    CleanGoalScrollList(goals: children, store: store)
                }
            }
        } else {
            CleanGoalScrollList(goals: store.standaloneGoals, store: store)
        }
    }

    // MARK: - 视图 2：全部上位大目标 + 独立目标总览

    @ViewBuilder
    private var overviewContent: some View {
        NoBarScrollView {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(store.groups) { group in
                    GroupOverviewRow(group: group, store: store) {
                        store.selectGroup(group.id)
                        store.displayMode = .focusGroup
                    }
                    .opacity(draggingGroupID == group.id ? 0.50 : 1.0)
                    .onDrag {
                        draggingGoalID = nil
                        draggingGroupID = group.id
                        return NSItemProvider(object: group.id.uuidString as NSString)
                    }
                    .onDrop(
                        of: [UTType.plainText],
                        delegate: GroupSectionDropDelegate(
                            targetGroupID: group.id,
                            draggingGroupID: $draggingGroupID,
                            draggingGoalID: $draggingGoalID,
                            onMoveGroup: { fromID, toID in
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                    store.moveGroup(fromID: fromID, toID: toID)
                                }
                            },
                            onDropGoalIntoGroup: { goalID, groupID in
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                    store.moveGoalToGroup(goalID: goalID, targetGroupID: groupID)
                                }
                            }
                        )
                    )
                    .onHover { _ in
                        if NSEvent.pressedMouseButtons == 0 && (draggingGroupID != nil || draggingGoalID != nil) {
                            draggingGroupID = nil
                            draggingGoalID = nil
                        }
                    }
                }

                if !store.standaloneGoals.isEmpty {
                    if !store.groups.isEmpty {
                        Text("独立目标")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                            .padding(.leading, 2)
                    }
                    ForEach(store.standaloneGoals) { goal in
                        GoalRowCard(goal: goal, store: store)
                            .opacity(draggingGoalID == goal.id ? 0.50 : 1.0)
                            .onDrag {
                                draggingGroupID = nil
                                draggingGoalID = goal.id
                                return NSItemProvider(object: goal.id.uuidString as NSString)
                            }
                            .onDrop(
                                of: [UTType.plainText],
                                delegate: GoalReorderDropDelegate(
                                    targetID: goal.id,
                                    draggingID: $draggingGoalID,
                                    onMove: { fromID, toID in
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                            store.moveGoal(fromID: fromID, toID: toID)
                                        }
                                    }
                                )
                            )
                            .onHover { _ in
                                if NSEvent.pressedMouseButtons == 0 && draggingGoalID != nil {
                                    draggingGoalID = nil
                                }
                            }
                    }
                }
            }
        }
    }

    // MARK: - 视图 3：全部展开（所有大目标 + 子项 + 独立目标）

    @ViewBuilder
    private var allExpandedContent: some View {
        NoBarScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(store.groups) { group in
                    VStack(alignment: .leading, spacing: 7) {
                        GroupMiniSectionHeader(group: group, store: store)
                            .opacity(draggingGroupID == group.id ? 0.50 : 1.0)
                            .onDrag {
                                draggingGoalID = nil
                                draggingGroupID = group.id
                                return NSItemProvider(object: group.id.uuidString as NSString)
                            }
                            .onDrop(
                                of: [UTType.plainText],
                                delegate: GroupSectionDropDelegate(
                                    targetGroupID: group.id,
                                    draggingGroupID: $draggingGroupID,
                                    draggingGoalID: $draggingGoalID,
                                    onMoveGroup: { fromID, toID in
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                            store.moveGroup(fromID: fromID, toID: toID)
                                        }
                                    },
                                    onDropGoalIntoGroup: { goalID, groupID in
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                            store.moveGoalToGroup(goalID: goalID, targetGroupID: groupID)
                                        }
                                    }
                                )
                            )
                            .onHover { _ in
                                if NSEvent.pressedMouseButtons == 0 && (draggingGroupID != nil || draggingGoalID != nil) {
                                    draggingGroupID = nil
                                    draggingGoalID = nil
                                }
                            }

                        let children = store.childGoals(of: group.id)
                        if children.isEmpty {
                            Text("暂无子目标（可拖入目标卡片）")
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(.tertiary)
                                .padding(.leading, 4)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onDrop(
                                    of: [UTType.plainText],
                                    delegate: GroupSectionDropDelegate(
                                        targetGroupID: group.id,
                                        draggingGroupID: $draggingGroupID,
                                        draggingGoalID: $draggingGoalID,
                                        onMoveGroup: { fromID, toID in
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                                store.moveGroup(fromID: fromID, toID: toID)
                                            }
                                        },
                                        onDropGoalIntoGroup: { goalID, groupID in
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                                store.moveGoalToGroup(goalID: goalID, targetGroupID: groupID)
                                            }
                                        }
                                    )
                                )
                        } else {
                            ForEach(children) { goal in
                                GoalRowCard(goal: goal, store: store)
                                    .opacity(draggingGoalID == goal.id ? 0.50 : 1.0)
                                    .onDrag {
                                        draggingGroupID = nil
                                        draggingGoalID = goal.id
                                        return NSItemProvider(object: goal.id.uuidString as NSString)
                                    }
                                    .onDrop(
                                        of: [UTType.plainText],
                                        delegate: GoalReorderDropDelegate(
                                            targetID: goal.id,
                                            draggingID: $draggingGoalID,
                                            onMove: { fromID, toID in
                                                withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                                    store.moveGoal(fromID: fromID, toID: toID)
                                                }
                                            }
                                        )
                                    )
                                    .onHover { _ in
                                        if NSEvent.pressedMouseButtons == 0 && draggingGoalID != nil {
                                            draggingGoalID = nil
                                        }
                                    }
                            }
                        }
                    }
                }

                if !store.standaloneGoals.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        if !store.groups.isEmpty {
                            Text("独立目标")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 2)
                        }
                        ForEach(store.standaloneGoals) { goal in
                            GoalRowCard(goal: goal, store: store)
                                .opacity(draggingGoalID == goal.id ? 0.50 : 1.0)
                                .onDrag {
                                    draggingGroupID = nil
                                    draggingGoalID = goal.id
                                    return NSItemProvider(object: goal.id.uuidString as NSString)
                                }
                                .onDrop(
                                    of: [UTType.plainText],
                                    delegate: GoalReorderDropDelegate(
                                        targetID: goal.id,
                                        draggingID: $draggingGoalID,
                                        onMove: { fromID, toID in
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                                store.moveGoal(fromID: fromID, toID: toID)
                                            }
                                        }
                                    )
                                )
                                .onHover { _ in
                                    if NSEvent.pressedMouseButtons == 0 && draggingGoalID != nil {
                                        draggingGoalID = nil
                                    }
                                }
                        }
                    }
                }
            }
        }
    }
}

/// 100% 无滚动条的目标列表：支持拖拽换序，仅在溢出时轻柔提示 2.4 秒后自动淡出消失
private struct CleanGoalScrollList: View {
    let goals: [GoalItem]
    @ObservedObject var store: GoalStore

    @State private var showHint = false
    @State private var hideHintWorkItem: DispatchWorkItem?
    @State private var lastHiddenCount = 0
    @State private var draggingGoalID: UUID?

    var body: some View {
        GeometryReader { geo in
            let rowUnitHeight: CGFloat = 114
            let visibleCapacity = max(1, Int(floor((geo.size.height + 12) / rowUnitHeight)))
            let hiddenCount = max(0, goals.count - visibleCapacity)

            ZStack(alignment: .bottom) {
                NoBarScrollView {
                    VStack(spacing: 8) {
                        ForEach(goals) { goal in
                            GoalRowCard(goal: goal, store: store)
                                .opacity(draggingGoalID == goal.id ? 0.50 : 1.0)
                                .onDrag {
                                    draggingGoalID = goal.id
                                    return NSItemProvider(object: goal.id.uuidString as NSString)
                                }
                                .onDrop(
                                    of: [UTType.plainText],
                                    delegate: GoalReorderDropDelegate(
                                        targetID: goal.id,
                                        draggingID: $draggingGoalID,
                                        onMove: { fromID, toID in
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                                store.moveGoal(fromID: fromID, toID: toID)
                                            }
                                        }
                                    )
                                )
                                .onHover { _ in
                                    if NSEvent.pressedMouseButtons == 0 && draggingGoalID != nil {
                                        draggingGoalID = nil
                                    }
                                }
                        }
                    }
                    .padding(.bottom, 4)
                }

                if hiddenCount > 0 && showHint {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                        Text("下方还有 \(hiddenCount) 项")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.primary.opacity(0.82))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                    )
                    .padding(.bottom, 3)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .onAppear {
                triggerBriefHintIfNeeded(hiddenCount: hiddenCount)
            }
            .onChange(of: hiddenCount) { _, newCount in
                if newCount > lastHiddenCount {
                    triggerBriefHintIfNeeded(hiddenCount: newCount)
                } else if newCount == 0 {
                    dismissHintNow()
                }
                lastHiddenCount = newCount
            }
        }
    }

    private func triggerBriefHintIfNeeded(hiddenCount: Int) {
        lastHiddenCount = hiddenCount
        guard hiddenCount > 0 else {
            dismissHintNow()
            return
        }
        hideHintWorkItem?.cancel()
        withAnimation(.easeOut(duration: 0.25)) {
            showHint = true
        }
        let work = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.45)) {
                showHint = false
            }
        }
        hideHintWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }

    private func dismissHintNow() {
        hideHintWorkItem?.cancel()
        if showHint {
            withAnimation(.easeOut(duration: 0.2)) {
                showHint = false
            }
        }
    }
}

// MARK: - 上位大目标聚焦头（极简紧凑单行：图标 + 标题 + 内联液态进度条 + 百分比 + 切换）

private struct GroupHeaderBanner: View {
    let group: GoalGroup
    @ObservedObject var store: GoalStore
    let showSwitcher: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var shimmerID: UUID?
    @State private var pctPop = false

    var body: some View {
        let progress = store.groupProgress(for: group.id)
        let pctText = store.groupPercentageText(for: group.id)
        let rankTier = store.rankTierIndex(forGroup: group.id)
        let accent = group.theme.readableAccent(for: colorScheme)

        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: group.icon)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(accent)
                Text(group.title)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(store.rankName(forGroup: group.id))
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(rankTier == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RankTierPalette.background(for: rankTier))
                    .shadow(color: RankTierPalette.glowColor(for: rankTier).opacity(0.32), radius: 3)
            }
            .layoutPriority(1)

            LiquidProgressBar(
                progress: progress,
                theme: group.theme,
                height: 7.5,
                shimmerTrigger: shimmerID
            )

            Text(pctText)
                .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent)
                .scaleEffect(pctPop ? 1.18 : 1.0)
                .animation(.spring(response: 0.24, dampingFraction: 0.56), value: pctPop)
                .layoutPriority(1)

            if showSwitcher {
                HStack(spacing: 3) {
                    Button {
                        store.cycleActiveGroup(forward: false)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.cycleActiveGroup(forward: true)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .onChange(of: store.lastCelebration) { _, event in
            guard let event, event.parentGroupID == group.id else { return }
            shimmerID = event.id
            pctPop = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { pctPop = false }
        }
    }
}

// MARK: - 总览模式下的上位大目标紧凑卡片行

private struct GroupOverviewRow: View {
    let group: GoalGroup
    @ObservedObject var store: GoalStore
    let onDrillIn: () -> Void

    var body: some View {
        let progress = store.groupProgress(for: group.id)
        let pctText = store.groupPercentageText(for: group.id)
        let summary = store.groupCompletedSummary(for: group.id)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: group.icon)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(group.theme.primaryColor)

                Text(group.title)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("\(summary.completed)/\(summary.total) 项")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)

                Spacer()

                Text(pctText)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(group.theme.primaryColor)

                Button(action: onDrillIn) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("展开「\(group.title)」子目标")
            }

            LiquidProgressBar(
                progress: progress,
                theme: group.theme,
                height: 7,
                shimmerTrigger: nil
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }
}

// MARK: - 全部展开模式下的上位大目标轻量分组头

private struct GroupMiniSectionHeader: View {
    let group: GoalGroup
    @ObservedObject var store: GoalStore

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: group.icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(group.theme.primaryColor)
            Text(group.title)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Text(store.groupPercentageText(for: group.id))
                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(group.theme.primaryColor)
            LiquidProgressBar(
                progress: store.groupProgress(for: group.id),
                theme: group.theme,
                height: 5.5,
                shimmerTrigger: nil
            )
        }
        .padding(.horizontal, 2)
    }
}

// MARK: - 通用目标行（支持快捷步长 +step 和自由累计输入 +累计，以及无限累计模式）

private struct GoalRowCard: View {
    let goal: GoalItem
    @ObservedObject var store: GoalStore

    @Environment(\.colorScheme) private var colorScheme
    @State private var isRowHovering = false
    @State private var isPlusHovering = false
    @State private var shimmerID: UUID?
    @State private var rowBounce = false
    @State private var numberPop = false
    @State private var badgePop = false
    @State private var feedbackText: String?
    @State private var dismissWorkItem: DispatchWorkItem?

    var body: some View {
        let teaser = store.oneClickTeaser(for: goal)
        let isAlmostFull = teaser?.isStageFinale ?? false
        let isPreviewingFinale = isPlusHovering && (teaser != nil)
        let accent = goal.theme.readableAccent(for: colorScheme)
        let rankTier = store.rankTierIndex(for: goal)

        VStack(alignment: .leading, spacing: 8) {
            // 第一行：图标 + 标题 + 撤销 + 等级
            HStack(spacing: 6) {
                Image(systemName: goal.icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 20, height: 20)
                    .background(goal.theme.primaryColor.opacity(colorScheme == .dark ? 0.22 : 0.16), in: Circle())

                Text(goal.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if goal.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(goal.theme.primaryColor)
                        .help("已置顶")
                }

                if goal.isUnlimited {
                    Text("累计")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }

                Spacer(minLength: 4)

                if isRowHovering {
                    Button {
                        CompoundEffectWindowController.shared.open(
                            store: store,
                            goalID: goal.id
                        )
                    } label: {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(accent)
                            .frame(width: 19, height: 19)
                            .background(goal.theme.primaryColor.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("查看积累效应与质变曲线")

                    Button {
                        GoalEditorWindowController.shared.openEditor(
                            store: store,
                            existingGoal: goal,
                            defaultParentGroupID: goal.parentGroupID
                        )
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 19, height: 19)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("编辑目标设置")

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            store.togglePin(goalID: goal.id)
                        }
                    } label: {
                        Image(systemName: goal.isPinned ? "pin.slash.fill" : "pin")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(goal.isPinned ? goal.theme.primaryColor : .secondary)
                            .frame(width: 19, height: 19)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(goal.isPinned ? "取消置顶" : "置顶该目标")

                    if goal.currentCount > 0 {
                        Button {
                            store.decrement(goalID: goal.id)
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 19, height: 19)
                                .background(Color.primary.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("撤销上一次")
                    }
                }

                StageRankBadge(
                    rankTitle: store.rankName(for: goal),
                    rankTier: rankTier,
                    nextRankHint: store.nextRankHint(for: goal),
                    level: goal.currentLevel,
                    completedStages: goal.completedStages,
                    trophies: goal.stageTrophyBadges,
                    popping: badgePop,
                    previewLift: isPreviewingFinale
                )
            }

            // 第二行：数字进度 + 操作控件（快捷步长 或 自由累计输入框）
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(alignment: .firstTextBaseline, spacing: 3.5) {
                        Text("\(goal.currentCount)")
                            .font(.system(size: 23, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(numberPop ? accent : .primary)
                            .scaleEffect(numberPop ? 1.16 : 1.0, anchor: .leading)
                            .contentTransition(.numericText(value: Double(goal.currentCount)))
                            .animation(.spring(response: 0.24, dampingFraction: 0.56), value: numberPop)
                            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: goal.currentCount)

                        if goal.isUnlimited {
                            Text("\(goal.unit) (持续累计)")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("/ \(goal.targetCount) \(goal.unit)")
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 5) {
                        if !goal.isUnlimited {
                            Text(goal.percentageText)
                                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(accent)
                        }

                        if let feedback = feedbackText {
                            Text(feedback)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary.opacity(0.86))
                                .lineLimit(1)
                        } else if let teaser {
                            Text(teaser.text)
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(teaser.isMajor ? (colorScheme == .dark ? Color.orange : Color(red: 0.80, green: 0.36, blue: 0.02)) : accent)
                                .lineLimit(1)
                        } else if goal.dailyTarget > 0 {
                            Text(goal.isDailyTargetMet ? "✓ 今日达成(\(goal.todayCount)/\(goal.dailyTarget))" : "🎯 今日 \(goal.todayCount)/\(goal.dailyTarget)")
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(goal.isDailyTargetMet ? Color.green : .secondary)
                        } else if let eta = goal.estimatedCompletionText, isRowHovering {
                            Text("⏱ \(eta)")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                        } else if goal.todayCount > 0 {
                            Text("🔥 今日 +\(goal.todayCount)")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text("阶段 \(goal.stageCount)/\(goal.stageSize)")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 6)

                if goal.inputMode == .accumulate {
                    LiquidAccumulateControl(theme: goal.theme, defaultStep: goal.stepSize) { delta in
                        store.increment(goalID: goal.id, by: delta, showToast: false)
                    }
                } else {
                    LiquidPlusButton(
                        theme: goal.theme,
                        step: goal.stepSize,
                        compact: true,
                        isBeckoning: teaser != nil,
                        onHoverChange: { hovering in
                            isPlusHovering = hovering
                        }
                    ) {
                        store.increment(goalID: goal.id, by: goal.stepSize, showToast: false)
                    }
                }
            }

            // 第三行：进度条
            VStack(spacing: 4.5) {
                LiquidProgressBar(
                    progress: goal.overallProgress,
                    theme: goal.theme,
                    height: 8,
                    shimmerTrigger: shimmerID
                )
                if !goal.isUnlimited {
                    StageSegmentBar(
                        stageCount: goal.stageCount,
                        stageSize: goal.stageSize,
                        stepSize: goal.stepSize,
                        theme: goal.theme,
                        isAlmostFull: isAlmostFull,
                        isPreviewingFill: isPlusHovering
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03))
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(goal.theme.primaryColor.opacity(colorScheme == .dark ? 0.085 : 0.06))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(goal.theme.primaryColor.opacity(colorScheme == .dark ? 0.22 : 0.16), lineWidth: 0.65)
                .allowsHitTesting(false)
        )
        .scaleEffect(rowBounce ? 1.028 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.54), value: rowBounce)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isRowHovering = hovering
            }
        }
        .onChange(of: store.lastCelebration) { _, event in
            guard let event, event.goalID == goal.id else { return }
            shimmerID = event.id
            rowBounce = true
            numberPop = true
            switch event.kind {
            case .stageClear, .rankPromoted, .goalCompleted:
                badgePop = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { badgePop = false }
            default:
                break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { rowBounce = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { numberPop = false }

            withAnimation(.easeOut(duration: 0.2)) {
                feedbackText = event.message
            }
            dismissWorkItem?.cancel()
            let work = DispatchWorkItem {
                withAnimation(.easeOut(duration: 0.35)) {
                    feedbackText = nil
                }
            }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
        }
    }
}

/// 7 阶称号专属色谱（启程→学徒→进阶→熟手→专家→准大师→大师，逐阶拉开视觉区分度）
private enum RankTierPalette {
    @ViewBuilder
    static func background(for tier: Int) -> some View {
        switch tier {
        case 0: // 启程 / 凡人 / 黑铁：静谧雾灰
            Capsule().fill(Color.primary.opacity(0.09))
        case 1: // 学徒 / 炼气 / 青铜：清透翡翠青
            Capsule().fill(LinearGradient(
                colors: [Color(red: 0.06, green: 0.72, blue: 0.50), Color(red: 0.04, green: 0.70, blue: 0.78)],
                startPoint: .leading, endPoint: .trailing
            ))
        case 2: // 进阶 / 筑基 / 白银：冰川蔚蓝
            Capsule().fill(LinearGradient(
                colors: [Color(red: 0.15, green: 0.45, blue: 0.94), Color(red: 0.22, green: 0.74, blue: 0.98)],
                startPoint: .leading, endPoint: .trailing
            ))
        case 3: // 熟手 / 金丹 / 黄金：星云紫罗兰
            Capsule().fill(LinearGradient(
                colors: [Color(red: 0.48, green: 0.24, blue: 0.92), Color(red: 0.72, green: 0.34, blue: 0.96)],
                startPoint: .leading, endPoint: .trailing
            ))
        case 4: // 专家 / 元婴 / 铂金：琥珀流金
            Capsule().fill(LinearGradient(
                colors: [Color(red: 0.96, green: 0.64, blue: 0.08), Color(red: 0.92, green: 0.38, blue: 0.08)],
                startPoint: .leading, endPoint: .trailing
            ))
        case 5: // 准大师 / 化神 / 钻石：烈焰玫瑰金
            Capsule().fill(LinearGradient(
                colors: [Color(red: 0.88, green: 0.14, blue: 0.42), Color(red: 0.98, green: 0.44, blue: 0.20)],
                startPoint: .leading, endPoint: .trailing
            ))
        default: // 大师 / 飞升 / 王者：炫彩极光流光
            Capsule().fill(LinearGradient(
                colors: [Color(red: 0.94, green: 0.26, blue: 0.62), Color(red: 0.54, green: 0.32, blue: 0.98), Color(red: 0.08, green: 0.78, blue: 0.94)],
                startPoint: .leading, endPoint: .trailing
            ))
        }
    }

    static func glowColor(for tier: Int) -> Color {
        switch tier {
        case 0: return .clear
        case 1: return Color(red: 0.06, green: 0.72, blue: 0.55)
        case 2: return Color(red: 0.18, green: 0.58, blue: 0.98)
        case 3: return Color(red: 0.58, green: 0.30, blue: 0.95)
        case 4: return Color(red: 0.96, green: 0.54, blue: 0.10)
        case 5: return Color(red: 0.92, green: 0.22, blue: 0.38)
        default: return Color(red: 0.76, green: 0.30, blue: 0.98)
        }
    }
}

/// 段位进化徽章：融合「7 阶专属称号色 + 阶段勋章 (⭐→💎→👑) + Lv.X」，悬停显示距下一称号差多少次
private struct StageRankBadge: View {
    let rankTitle: String
    let rankTier: Int
    let nextRankHint: String?
    let level: Int
    let completedStages: Int
    let trophies: [String]
    let popping: Bool
    var previewLift: Bool = false

    private var hasRankColor: Bool { rankTier > 0 }

    var body: some View {
        let glow = RankTierPalette.glowColor(for: rankTier)

        HStack(spacing: 3.5) {
            if !trophies.isEmpty {
                HStack(spacing: 1.5) {
                    ForEach(Array(trophies.enumerated()), id: \.offset) { _, symbol in
                        Image(systemName: symbol)
                            .font(.system(size: symbol == "crown.fill" ? 8.5 : 8, weight: .bold))
                            .foregroundStyle(trophyColor(for: symbol))
                    }
                }
            }

            Text("\(rankTitle) · Lv.\(level)")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(hasRankColor ? .white : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(RankTierPalette.background(for: rankTier))
        .overlay(
            Capsule()
                .strokeBorder(
                    hasRankColor ? Color.white.opacity(0.42) : Color.primary.opacity(0.14),
                    lineWidth: 0.8
                )
        )
        .shadow(
            color: (hasRankColor || previewLift) ? glow.opacity(previewLift ? 0.72 : 0.42) : .clear,
            radius: popping ? 10 : (previewLift ? 7 : 4)
        )
        .scaleEffect(popping ? 1.32 : (previewLift ? 1.09 : 1.0))
        .animation(.spring(response: 0.30, dampingFraction: 0.48), value: popping)
        .animation(.spring(response: 0.22, dampingFraction: 0.62), value: previewLift)
        .help(tooltipText)
    }

    private var tooltipText: String {
        let stageInfo = completedStages > 0 ? "已打通 \(completedStages) 个阶段" : "刚启程"
        if let hint = nextRankHint {
            return "\(stageInfo) · \(hint)"
        }
        return stageInfo
    }

    private func trophyColor(for symbol: String) -> Color {
        if hasRankColor { return .white }
        switch symbol {
        case "crown.fill": return Color(red: 1.0, green: 0.78, blue: 0.14)
        case "diamond.fill": return Color(red: 0.42, green: 0.78, blue: 1.0)
        default: return Color(red: 1.0, green: 0.76, blue: 0.12)
        }
    }
}

// MARK: - 目标模式拖拽换序 DropDelegate（支持目标卡片 & 上位大目标实时重排）

private struct GoalReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    let onMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        draggingID != nil
    }

    func dropEntered(info: DropInfo) {
        guard let fromID = draggingID, fromID != targetID else { return }
        onMove(fromID, targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard draggingID != nil else { return DropProposal(operation: .forbidden) }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}

private struct GroupSectionDropDelegate: DropDelegate {
    let targetGroupID: UUID
    @Binding var draggingGroupID: UUID?
    @Binding var draggingGoalID: UUID?
    let onMoveGroup: (UUID, UUID) -> Void
    let onDropGoalIntoGroup: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        draggingGroupID != nil || draggingGoalID != nil
    }

    func dropEntered(info: DropInfo) {
        if let fromGroupID = draggingGroupID, fromGroupID != targetGroupID {
            onMoveGroup(fromGroupID, targetGroupID)
        } else if let goalID = draggingGoalID {
            onDropGoalIntoGroup(goalID, targetGroupID)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard draggingGroupID != nil || draggingGoalID != nil else {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingGroupID = nil
        draggingGoalID = nil
        return true
    }
}
